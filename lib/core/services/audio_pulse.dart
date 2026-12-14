import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:permission_handler/permission_handler.dart';
import 'library_service.dart';
import 'pulse_math.dart';

typedef StartCapture = Future<bool> Function(int session);
typedef StopCapture = Future<void> Function();
typedef EnvelopeLoader = Future<List<int>?> Function(String path);
typedef PermissionCall = Future<bool> Function();

const _channel = MethodChannel('com.resonance/visualizer');
const _frames = EventChannel('com.resonance/visualizer/frames');

/// Feeds the Now Playing visualizer. Live audio of our own playback when the
/// microphone permission is granted (Android's only way to read it), else a
/// loudness envelope of the song. Runs only while Now Playing is open and
/// music is playing.
class AudioPulse extends GetxService {
  final StartCapture _start;
  final StopCapture _stop;
  final Stream<Object?> _native;
  final EnvelopeLoader _envelope;
  final PermissionCall _hasPermission;
  final PermissionCall _requestPermission;
  final Object? Function(String key) _read;
  final void Function(String key, Object? value) _write;
  final bool autoTick;
  final DateTime Function() _now;

  AudioPulse({
    StartCapture? startCapture,
    StopCapture? stopCapture,
    Stream<Object?>? nativeFrames,
    EnvelopeLoader? loadEnvelope,
    PermissionCall? hasPermission,
    PermissionCall? requestPermission,
    Object? Function(String key)? readSetting,
    void Function(String key, Object? value)? writeSetting,
    this.autoTick = true,
    DateTime Function()? now,
  })  : _now = now ?? DateTime.now,
        _start = startCapture ??
            ((id) async =>
                await _channel.invokeMethod<bool>('start', {'session': id}) ?? false),
        _stop = stopCapture ?? (() => _channel.invokeMethod<void>('stop')),
        _native = nativeFrames ?? _frames.receiveBroadcastStream(),
        _envelope = loadEnvelope ?? _libraryEnvelope,
        _hasPermission = hasPermission ?? (() => Permission.microphone.isGranted),
        _requestPermission = requestPermission ??
            (() async => (await Permission.microphone.request()).isGranted),
        _read = readSetting ?? _settingsRead,
        _write = writeSetting ?? _settingsWrite;

  /// The latest frame; painters repaint from it without widget rebuilds.
  final ValueNotifier<PulseFrame> frame = ValueNotifier(PulseFrame.silent);

  /// True while drawing real captured audio (false = envelope fallback,
  /// including while capture runs but sends only silence).
  final RxBool live = false.obs;

  /// Where playback is, for the envelope fallback.
  Duration Function() position = () => Duration.zero;

  int _session = 0;
  int _liveSession = 0;
  bool _capturing = false;
  DateTime _lastSound = DateTime(0);
  Timer? _watch;
  bool _playing = false;
  bool _foreground = true;
  AppLifecycleListener? _lifecycle;
  int _attached = 0;
  List<int> _env = const [];
  String? _song;
  String? _envSong;
  double _phase = 0;
  final BandMeter _meter = BandMeter(PulseFrame.bandCount);
  Timer? _ticker;
  StreamSubscription<Object?>? _sub;
  Future<void> _pending = Future.value();

  /// Runs [_apply] one at a time so quick changes can't interleave.
  /// A failure (say a platform error) never blocks later updates.
  Future<void> _update() =>
      _pending = _pending.then((_) => _apply()).catchError((Object _) {});

  void setSession(int id) {
    if (id == _session) return;
    _session = id;
    unawaited(_update());
  }

  Future<void> setPlaying(bool playing) {
    _playing = playing;
    return _update();
  }

  Future<void> setSong(String path) {
    if (path == _song) return _pending;
    _song = path;
    _env = const [];
    _envSong = null;
    return _update();
  }

  /// Decodes the song's loudness, only when the fallback is drawing.
  Future<void> _loadEnvelope() async {
    final path = _song;
    if (path == null || path == _envSong) return;
    _envSong = path;
    final env = await _envelope(path);
    if (_song == path) _env = env ?? const [];
  }

  /// App shown / hidden (screen off, another app on top).
  Future<void> setForeground(bool shown) {
    _foreground = shown;
    return _update();
  }

  @override
  void onInit() {
    super.onInit();
    _lifecycle = AppLifecycleListener(
      onShow: () => setForeground(true),
      onHide: () => setForeground(false),
    );
  }

  /// Now Playing opened / closed.
  Future<void> attach() {
    _attached++;
    return _update();
  }

  Future<void> detach() {
    _attached = max(0, _attached - 1);
    return _update();
  }

  /// Asks for the microphone permission at most once, after [explain] says
  /// yes ([explain] gives null when it couldn't be shown; that doesn't
  /// count). Returns whether live capture is allowed now.
  Future<bool> ensurePermission(Future<bool?> Function() explain) async {
    if (await _hasPermission()) return true;
    if (_read('pulse.asked') == true) return false;
    final answer = await explain();
    if (answer == null) return false;
    _write('pulse.asked', true);
    if (!answer) return false;
    final ok = await _requestPermission();
    if (ok) await _update();
    return ok;
  }

  Future<void> _apply() async {
    if (_attached == 0 || !_playing || !_foreground) {
      await _stopCapture();
      _stopTicker();
      _meter.reset();
      frame.value = PulseFrame.silent;
      return;
    }
    if (_session > 0 &&
        (!_capturing || _liveSession != _session) &&
        await _hasPermission()) {
      await _stopCapture();
      var ok = false;
      try {
        ok = await _start(_session);
      } catch (_) {}
      if (ok) {
        _capturing = true;
        _liveSession = _session;
        _lastSound = _now();
        live.value = true;
        _sub = _native.listen(_onNative);
        if (autoTick) {
          _watch = Timer.periodic(const Duration(seconds: 1), (_) => checkLive());
        }
      }
    }
    if (live.value) {
      _stopTicker();
    } else {
      _startFallback();
    }
  }

  void _startFallback() {
    unawaited(_loadEnvelope());
    if (autoTick) {
      _ticker ??= Timer.periodic(const Duration(milliseconds: 33), (_) => tick());
    }
  }

  /// Some phones hand the visualizer nothing but silence. After 2 s of it
  /// while playing, draw the loudness instead; real sound switches back.
  void checkLive() {
    if (!_capturing || !live.value) return;
    if (_now().difference(_lastSound) < const Duration(seconds: 2)) return;
    live.value = false;
    _startFallback();
  }

  Future<void> _stopCapture() async {
    if (!_capturing) return;
    _capturing = false;
    live.value = false;
    _liveSession = 0;
    _watch?.cancel();
    _watch = null;
    await _sub?.cancel();
    _sub = null;
    try {
      await _stop();
    } catch (_) {}
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
  }

  void _onNative(Object? event) {
    if (event is! Map) return;
    final w = event['w'], f = event['f'];
    if (w is! Uint8List || f is! Uint8List) return;
    final wave = wavePoints(w, PulseFrame.wavePointCount);
    var sum = 0.0;
    for (final v in wave) {
      sum += v * v;
    }
    final level = sqrt(sum / wave.length).clamp(0.0, 1.0);
    if (level > 0.02) {
      _lastSound = _now();
      if (!live.value) {
        live.value = true;
        _stopTicker();
      }
    }
    if (!live.value) return;
    final bands = _meter.update(fftBands(f, PulseFrame.bandCount));
    frame.value = PulseFrame(wave, bands, level, caps: List.of(_meter.caps));
  }

  /// One fallback frame from the envelope (called ~30 times a second).
  void tick() {
    // Nothing loaded and already still: don't repaint a flat line 30x a second.
    if (_env.isEmpty &&
        frame.value.level == 0 &&
        frame.value.bands.every((b) => b < 0.001)) {
      return;
    }
    _phase += 0.08;
    final next = envelopeFrame(_env, position(), _phase);
    final bands = _meter.update(next.bands);
    frame.value =
        PulseFrame(next.wave, bands, next.level, caps: List.of(_meter.caps));
  }

  @override
  void onClose() {
    _lifecycle?.dispose();
    _stopTicker();
    unawaited(_stopCapture());
    frame.dispose();
    super.onClose();
  }
}

Future<List<int>?> _libraryEnvelope(String path) async {
  if (!Get.isRegistered<LibraryService>()) return null;
  return Get.find<LibraryService>().envelope(path);
}

Box<dynamic>? get _settings =>
    Hive.isBoxOpen('settings') ? Hive.box<dynamic>('settings') : null;
Object? _settingsRead(String key) => _settings?.get(key);
void _settingsWrite(String key, Object? value) => _settings?.put(key, value);
