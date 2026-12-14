import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';

const _channel = MethodChannel('com.resonance/equalizer');

const eqFrequencies = <double>[31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000];
const eqMinDb = -12.0;
const eqMaxDb = 12.0;

const _bassWeights = [1.0, 1.0, 0.8, 0.45, 0.15, 0, 0, 0, 0, 0];
const _trebleWeights = [0, 0, 0, 0, 0, 0, 0.15, 0.45, 0.85, 1.0];

class EqualizerPreset {
  final String name;
  final List<double> gains;
  final bool custom;
  const EqualizerPreset(this.name, this.gains, {this.custom = false});
}

const builtInPresets = <EqualizerPreset>[
  EqualizerPreset('Flat', [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
  EqualizerPreset('Bass Boost', [7, 6, 4.5, 2.5, 0.5, 0, 0, 0, 0, 0]),
  EqualizerPreset('Bass Cut', [-6, -5, -3, -1, 0, 0, 0, 0, 0, 0]),
  EqualizerPreset('Treble Boost', [0, 0, 0, 0, 0, 0.5, 2, 4, 5.5, 6.5]),
  EqualizerPreset('V-Shape', [6, 5, 3, 0, -2, -2.5, -1, 2, 4.5, 5.5]),
  EqualizerPreset('Rock', [5, 4, 2.5, -1, -2, -1, 1.5, 3, 4, 4.5]),
  EqualizerPreset('Pop', [-1, 0, 1.5, 3, 4, 3.5, 2, 0.5, -0.5, -1]),
  EqualizerPreset('Hip-Hop', [6, 5.5, 3, 1.5, -1, -1, 1, 0, 1.5, 2.5]),
  EqualizerPreset('Electronic', [5.5, 4.5, 1.5, 0, -1.5, 1.5, 0.5, 1.5, 4.5, 5]),
  EqualizerPreset('Jazz', [3.5, 2.5, 1, 2, -1.5, -1.5, 0, 1.5, 2.5, 3.5]),
  EqualizerPreset('Classical', [4.5, 3.5, 2.5, 1.5, -1, -1, 0, 2, 3, 4]),
  EqualizerPreset('Acoustic', [4, 3.5, 2.5, 1, 1.5, 1.5, 3, 3.5, 3, 2]),
  EqualizerPreset('Vocal', [-2, -2.5, -1, 1.5, 3.5, 4, 3.5, 2, 0.5, -1]),
  EqualizerPreset('Loudness', [6, 4, 0, 0, -1.5, 0, -1, -4, 5, 1]),
  EqualizerPreset('Small Speaker', [-4, -2, 2, 4, 3, 1.5, 1, 2, 3, 2]),
];

const routeLabels = {
  'speaker': 'Speaker',
  'wired': 'Wired',
  'bluetooth': 'Bluetooth',
  'usb': 'USB',
};

class EqualizerController extends GetxController {
  final RxBool enabled = true.obs;
  final RxList<double> gains = List<double>.filled(10, 0).obs;
  final RxDouble bass = 0.0.obs;
  final RxDouble treble = 0.0.obs;
  final RxDouble preamp = 0.0.obs;
  final RxBool leveler = false.obs;
  final RxInt amp = 0.obs;
  final RxInt virtualizer = 0.obs;
  final RxString preset = 'Flat'.obs;
  final RxList<EqualizerPreset> customPresets = <EqualizerPreset>[].obs;

  final RxString engine = 'none'.obs;
  final RxBool ready = false.obs;
  final RxString route = 'speaker'.obs;
  final RxBool perDevice = false.obs;

  int? _sessionId;
  Timer? _saveDebounce;
  Timer? _pushTimer;

  Box<dynamic>? get _settings =>
      Hive.isBoxOpen('settings') ? Hive.box<dynamic>('settings') : null;

  bool get isInitialized => _sessionId != null;
  List<EqualizerPreset> get presets => [...builtInPresets, ...customPresets];

  /// Final per-band dB: band gains + tone shelves.
  List<double> get curve => List.generate(
      10,
      (i) => (gains[i] + bass.value * _bassWeights[i] + treble.value * _trebleWeights[i])
          .clamp(-15.0, 15.0));

  String freqLabel(double hz) =>
      hz >= 1000 ? '${(hz / 1000).toStringAsFixed(hz % 1000 == 0 ? 0 : 1)}K' : hz.toStringAsFixed(0);

  @override
  void onInit() {
    super.onInit();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'routeChanged' && call.arguments is String) {
        _onRoute(call.arguments as String);
      }
    });
    _loadCustomPresets();
    perDevice.value = _settings?.get('eq.perDevice') == true;
    _applyState(_settings?.get('equalizer'));
  }

  // ───────── persistence ─────────

  Map<String, dynamic> _state() => {
        'gains': gains.toList(),
        'bass': bass.value,
        'treble': treble.value,
        'preamp': preamp.value,
        'leveler': leveler.value,
        'amp': amp.value,
        'virtualizer': virtualizer.value,
        'preset': preset.value,
        'enabled': enabled.value,
      };

  void _applyState(Object? saved) {
    if (saved is! Map) return;
    double d(String k, double lo, double hi) {
      final v = saved[k];
      return v is num ? v.toDouble().clamp(lo, hi) : 0.0;
    }

    final g = saved['gains'];
    if (g is List && g.length == 10) {
      gains.assignAll(g.map((e) => e is num ? e.toDouble().clamp(eqMinDb, eqMaxDb) : 0.0));
    }
    bass.value = d('bass', -12, 12);
    treble.value = d('treble', -12, 12);
    preamp.value = d('preamp', -12, 6);
    leveler.value = saved['leveler'] == true;
    final a = saved['amp'];
    amp.value = a is int ? a.clamp(0, 1500) : 0;
    final v = saved['virtualizer'];
    virtualizer.value = v is int ? v.clamp(0, 1000) : 0;
    final p = saved['preset'];
    preset.value = p is String ? p : '';
    enabled.value = saved['enabled'] != false;
  }

  void _markChanged() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 400), _save);
  }

  Future<void> _save() async {
    _saveDebounce?.cancel();
    _saveDebounce = null;
    final state = _state();
    await _settings?.put('equalizer', state);
    if (perDevice.value) {
      final profiles = Map<String, dynamic>.from(
          (_settings?.get('eq.profiles') as Map?) ?? const {});
      profiles[route.value] = state;
      await _settings?.put('eq.profiles', profiles);
    }
  }

  void _loadCustomPresets() {
    final raw = _settings?.get('eq.custom');
    if (raw is! List) return;
    customPresets.assignAll(raw.whereType<Map>().map((m) {
      final g = m['gains'];
      return EqualizerPreset(
        m['name']?.toString() ?? 'Custom',
        g is List ? g.map((e) => e is num ? e.toDouble() : 0.0).toList() : List.filled(10, 0),
        custom: true,
      );
    }).where((p) => p.gains.length == 10));
  }

  Future<void> _saveCustomPresets() => _settings?.put(
          'eq.custom',
          customPresets.map((p) => {'name': p.name, 'gains': p.gains}).toList()) ??
      Future.value();

  // ───────── engine ─────────

  Future<void> init(int audioSessionId) async {
    if (_sessionId == audioSessionId) return;
    try {
      final info = await _channel.invokeMapMethod<String, dynamic>('init', {
        'sessionId': audioSessionId,
        'freqs': eqFrequencies,
      });
      _sessionId = audioSessionId;
      engine.value = info?['engine']?.toString() ?? 'none';
      final r = info?['route'];
      if (r is String) {
        if (perDevice.value && r != route.value) _loadProfile(r);
        route.value = r;
      }
      await _pushAll();
      ready.value = engine.value != 'none';
    } catch (e) {
      _sessionId = null;
      ready.value = false;
      debugPrint('EQ init failed (non-fatal): $e');
    }
  }

  Future<void> _pushAll() async {
    await _pushCurve();
    await _invoke('setLeveler', {'enabled': leveler.value});
    await _invoke('setAmp', {'gain': amp.value});
    await _invoke('setVirtualizer', {'strength': virtualizer.value});
    await _invoke('setEnabled', {'enabled': enabled.value});
  }

  Future<void> _pushCurve() =>
      _invoke('setCurve', {'gains': curve, 'preamp': preamp.value});

  void _schedulePush() {
    if (_pushTimer?.isActive == true) return;
    _pushTimer = Timer(const Duration(milliseconds: 24), _pushCurve);
  }

  Future<void> _invoke(String method, Map<String, dynamic> args) async {
    if (!isInitialized) return;
    try {
      await _channel.invokeMethod(method, args);
    } catch (e) {
      debugPrint('$method error: $e');
    }
  }

  // ───────── per-device ─────────

  void _onRoute(String newRoute) {
    if (newRoute == route.value) return;
    if (perDevice.value) {
      _save();
      _loadProfile(newRoute);
      route.value = newRoute;
      _pushAll();
      if (Get.context != null) {
        Get.snackbar('EQ PROFILE', routeLabels[newRoute] ?? newRoute,
            duration: const Duration(seconds: 2),
            snackPosition: SnackPosition.BOTTOM);
      }
    } else {
      route.value = newRoute;
    }
  }

  void _loadProfile(String r) {
    final profiles = _settings?.get('eq.profiles');
    if (profiles is Map && profiles[r] is Map) _applyState(profiles[r]);
  }

  Future<void> setPerDevice(bool on) async {
    perDevice.value = on;
    await _settings?.put('eq.perDevice', on);
    if (on) await _save();
  }

  // ───────── controls ─────────

  void setBand(int band, double db) {
    if (band < 0 || band >= 10) return;
    gains[band] = (db * 2).round() / 2;
    preset.value = '';
    _markChanged();
    _schedulePush();
  }

  void setBass(double db) {
    bass.value = (db * 2).round() / 2;
    _markChanged();
    _schedulePush();
  }

  void setTreble(double db) {
    treble.value = (db * 2).round() / 2;
    _markChanged();
    _schedulePush();
  }

  void setPreamp(double db) {
    preamp.value = (db * 2).round() / 2;
    _markChanged();
    _schedulePush();
  }

  Future<void> setEnabled(bool value) async {
    enabled.value = value;
    _markChanged();
    await _invoke('setEnabled', {'enabled': value});
  }

  Future<void> setLeveler(bool value) async {
    leveler.value = value;
    _markChanged();
    await _invoke('setLeveler', {'enabled': value});
  }

  Future<void> setAmp(int mb) async {
    amp.value = mb.clamp(0, 1500);
    _markChanged();
    await _invoke('setAmp', {'gain': amp.value});
  }

  Future<void> setVirtualizer(int strength) async {
    virtualizer.value = strength.clamp(0, 1000);
    _markChanged();
    await _invoke('setVirtualizer', {'strength': virtualizer.value});
  }

  void applyPreset(EqualizerPreset p) {
    gains.assignAll(p.gains.map((g) => g.clamp(eqMinDb, eqMaxDb)));
    preset.value = p.name;
    _markChanged();
    _pushCurve();
  }

  void reset() {
    applyPreset(builtInPresets.first);
    bass.value = 0;
    treble.value = 0;
    preamp.value = 0;
    _markChanged();
    _pushCurve();
  }

  Future<void> saveCustomPreset(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    customPresets.removeWhere((p) => p.name == clean);
    customPresets.add(EqualizerPreset(clean, gains.toList(), custom: true));
    preset.value = clean;
    await _saveCustomPresets();
    _markChanged();
  }

  Future<void> deleteCustomPreset(EqualizerPreset p) async {
    customPresets.removeWhere((c) => c.name == p.name);
    if (preset.value == p.name) preset.value = '';
    await _saveCustomPresets();
  }

  Future<void> release() async {
    await _invoke('release', {});
    _sessionId = null;
    ready.value = false;
  }

  @override
  void onClose() {
    if (_saveDebounce != null) _save();
    _pushTimer?.cancel();
    release();
    super.onClose();
  }
}
