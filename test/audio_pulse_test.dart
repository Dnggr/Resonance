import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:resonance/core/services/audio_pulse.dart';

void main() {
  late List<String> calls;
  late StreamController<Object?> native;
  late bool granted, startWorks, explainAnswer;
  late int asks;
  late List<String> loaded;
  late DateTime clock;
  late bool permissionThrows;
  final store = <String, Object?>{};

  AudioPulse pulse() {
    final p = AudioPulse(
      startCapture: (id) async {
        calls.add('start $id');
        return startWorks;
      },
      stopCapture: () async => calls.add('stop'),
      nativeFrames: native.stream,
      loadEnvelope: (path) async {
        loaded.add(path);
        return List.filled(200, 70);
      },
      hasPermission: () async {
        if (permissionThrows) {
          permissionThrows = false;
          throw Exception('platform');
        }
        return granted;
      },
      now: () => clock,
      requestPermission: () async {
        asks++;
        return granted;
      },
      readSetting: (k) => store[k],
      writeSetting: (k, v) => store[k] = v,
      autoTick: false,
    );
    p.position = () => const Duration(seconds: 2);
    return p;
  }

  setUp(() {
    calls = [];
    native = StreamController<Object?>.broadcast();
    granted = true;
    startWorks = true;
    explainAnswer = true;
    asks = 0;
    loaded = [];
    clock = DateTime(2026);
    permissionThrows = false;
    store.clear();
  });

  Future<void> playOn(AudioPulse p) async {
    p.setSession(7);
    await p.setSong('/a.mp3');
    await p.setPlaying(true);
    await p.attach();
  }

  test('with permission it captures live audio and draws it', () async {
    final p = pulse();
    await playOn(p);
    expect(p.live.value, isTrue);
    expect(calls, contains('start 7'));
    native.add({
      'w': Uint8List.fromList(List.generate(256, (i) => i.isEven ? 230 : 30)),
      'f': Uint8List(1024)..[2] = 120,
    });
    await Future<void>.delayed(Duration.zero);
    expect(p.frame.value.level, greaterThan(0.5));
    expect(p.frame.value.bands.first, greaterThan(0));
  });

  test('if live capture fails it falls back to the envelope', () async {
    startWorks = false;
    final p = pulse();
    await playOn(p);
    expect(p.live.value, isFalse);
    await Future<void>.delayed(Duration.zero);
    p.tick();
    expect(p.frame.value.level, greaterThan(0.3));
  });

  test('without permission it uses the envelope and never captures', () async {
    granted = false;
    final p = pulse();
    await playOn(p);
    expect(calls.where((c) => c.startsWith('start')), isEmpty);
    await Future<void>.delayed(Duration.zero);
    p.tick();
    expect(p.frame.value.level, greaterThan(0.3));
  });

  test('the permission is asked once, after the explanation', () async {
    granted = false;
    final p = pulse();
    var explained = 0;
    Future<bool> explain() async {
      explained++;
      return explainAnswer;
    }

    expect(await p.ensurePermission(explain), isFalse);
    expect(await p.ensurePermission(explain), isFalse);
    expect(explained, 1);
    expect(asks, 1);
  });

  test('declining the explanation skips the Android prompt', () async {
    granted = false;
    explainAnswer = false;
    final p = pulse();
    expect(await p.ensurePermission(() async => explainAnswer), isFalse);
    expect(asks, 0);
  });

  test('a new audio session restarts capture on it', () async {
    final p = pulse();
    await playOn(p);
    calls.clear();
    p.setSession(9);
    await Future<void>.delayed(Duration.zero);
    expect(calls, ['stop', 'start 9']);
  });

  test('pausing stops capture and goes quiet', () async {
    final p = pulse();
    await playOn(p);
    calls.clear();
    await p.setPlaying(false);
    expect(calls, contains('stop'));
    expect(p.frame.value.level, 0);
  });

  test('going to the background stops capture, coming back resumes', () async {
    final p = pulse();
    await playOn(p);
    calls.clear();
    await p.setForeground(false);
    expect(calls, ['stop']);
    expect(p.live.value, isFalse);
    await p.setForeground(true);
    expect(calls, ['stop', 'start 7']);
    expect(p.live.value, isTrue);
  });

  test('the song is only decoded when the fallback is used', () async {
    final p = pulse();
    await p.setSong('/a.mp3');
    await p.setPlaying(true);
    expect(loaded, isEmpty, reason: 'Now Playing closed');
    p.setSession(7);
    await p.attach();
    expect(loaded, isEmpty, reason: 'live audio works');
    startWorks = false;
    p.setSession(8);
    await p.setSong('/b.mp3');
    await Future<void>.delayed(Duration.zero);
    expect(loaded, ['/b.mp3']);
  });

  test('coming back to a song draws its loudness again', () async {
    granted = false;
    final p = pulse();
    await playOn(p); // A loaded
    await Future<void>.delayed(Duration.zero);
    await p.detach();
    await p.setSong('/b.mp3'); // not loaded: Now Playing closed
    await p.setSong('/a.mp3');
    await p.attach();
    await Future<void>.delayed(Duration.zero);
    p.tick();
    expect(p.frame.value.level, greaterThan(0.3));
  });

  Map<String, Uint8List> nativeFrame({required bool loud}) => {
        'w': Uint8List.fromList(
            List.generate(256, (i) => loud ? (i.isEven ? 230 : 30) : 128)),
        'f': Uint8List(1024),
      };

  test('live capture that only sends silence falls back until sound comes', () async {
    final p = pulse();
    await playOn(p);
    native.add(nativeFrame(loud: false));
    await Future<void>.delayed(Duration.zero);
    clock = clock.add(const Duration(seconds: 3));
    native.add(nativeFrame(loud: false));
    await Future<void>.delayed(Duration.zero);
    p.checkLive();
    expect(p.live.value, isFalse);
    expect(calls.where((c) => c == 'stop'), isEmpty, reason: 'keeps listening');
    await Future<void>.delayed(Duration.zero);
    p.tick();
    expect(p.frame.value.level, greaterThan(0.3), reason: 'loudness fallback');
    native.add(nativeFrame(loud: true));
    await Future<void>.delayed(Duration.zero);
    expect(p.live.value, isTrue);
  });

  test('one platform error does not stop later updates', () async {
    final p = pulse();
    p.setSession(7);
    await p.setSong('/a.mp3');
    await p.setPlaying(true);
    permissionThrows = true;
    await p.attach().catchError((_) {});
    await p.setPlaying(false);
    await p.setPlaying(true);
    expect(calls, contains('start 7'));
  });

  test('an explanation that could not be shown does not count as asked', () async {
    granted = false;
    final p = pulse();
    expect(await p.ensurePermission(() async => null), isFalse);
    expect(await p.ensurePermission(() async => true), isFalse);
    expect(asks, 1);
  });

  test('nothing runs while Now Playing is closed', () async {
    final p = pulse();
    p.setSession(7);
    await p.setPlaying(true);
    expect(calls, isEmpty);
    await p.attach();
    await p.detach();
    expect(calls.last, 'stop');
  });
}
