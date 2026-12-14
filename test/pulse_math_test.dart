import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:resonance/core/services/pulse_math.dart';

void main() {
  group('wavePoints', () {
    test('128 is the centre line, 255 the top, 0 the bottom', () {
      expect(wavePoints(Uint8List.fromList(List.filled(256, 128)), 64),
          everyElement(0.0));
      expect(wavePoints(Uint8List.fromList(List.filled(256, 255)), 64).first,
          closeTo(1.0, 0.01));
      expect(wavePoints(Uint8List.fromList(List.filled(256, 0)), 64).first, -1.0);
    });
    test('resamples to the asked number of points', () {
      expect(wavePoints(Uint8List(1024), 64).length, 64);
      expect(wavePoints(Uint8List(0), 64), everyElement(0.0));
    });
  });

  group('fftBands', () {
    Uint8List fft(Map<int, int> realAt) {
      final b = Uint8List(1024);
      realAt.forEach((k, v) => b[2 * k] = v);
      return b;
    }

    test('silence gives all zeros', () {
      expect(fftBands(Uint8List(1024), 24), everyElement(0.0));
    });
    test('a strong bass bin lights the first band most', () {
      final bands = fftBands(fft({1: 120}), 24);
      expect(bands.length, 24);
      expect(bands.first, greaterThan(0.5));
      expect(bands.first, greaterThan(bands.last));
    });
    test('a treble bin lights a high band', () {
      final bands = fftBands(fft({500: 120}), 24);
      expect(bands.last, greaterThan(bands.first));
    });
    test('one bass note lights one bar, not several', () {
      expect(fftBands(fft({1: 120}), 24).where((b) => b > 0.5).length, 1);
      expect(fftBands(fft({2: 120}), 24).where((b) => b > 0.5).length, 1);
    });
    test('quiet sound stays low, loud sound reaches the top', () {
      expect(fftBands(fft({1: 3}), 24).first, lessThan(0.1));
      expect(fftBands(fft({1: 10}), 24).first, lessThan(0.45));
      expect(fftBands(fft({1: 127}), 24).first, greaterThan(0.9));
    });
    test('values stay within 0..1', () {
      final loud = Uint8List.fromList(List.generate(1024, (i) => i.isEven ? 127 : 128));
      expect(fftBands(loud, 24), everyElement(inInclusiveRange(0.0, 1.0)));
    });
  });

  group('smooth', () {
    test('rises fast and falls slowly', () {
      final up = smooth([0.0], [1.0]);
      expect(up.first, greaterThan(0.5));
      final down = smooth([1.0], [0.0]);
      expect(down.first, greaterThan(0.8));
    });
    test('reaches silence after a while', () {
      var v = [1.0, 1.0];
      for (var i = 0; i < 60; i++) {
        v = smooth(v, [0.0, 0.0]);
      }
      expect(v, everyElement(lessThan(0.01)));
    });
  });

  group('envelopeFrame', () {
    test('level follows the envelope at the playing position', () {
      final env = List.generate(100, (i) => i == 10 ? 80 : 10);
      final f = envelopeFrame(env, const Duration(seconds: 1), 0);
      expect(f.level, closeTo(0.8, 0.001));
      expect(f.wave.length, 64);
      expect(f.bands.length, 24);
      expect(f.bands, everyElement(inInclusiveRange(0.0, 1.0)));
    });
    test('no envelope is silence', () {
      final f = envelopeFrame(const [], const Duration(seconds: 3), 1);
      expect(f.level, 0);
      expect(f.bands, everyElement(0.0));
    });
    test('past the end holds the last value', () {
      final f = envelopeFrame(const [50, 60], const Duration(minutes: 9), 0);
      expect(f.level, closeTo(0.6, 0.001));
    });
  });

  group('bounce', () {
    final loud = List.filled(24, 1.0);
    test('bars near the playhead grow with the music', () {
      expect(bounce(50, 50, loud), greaterThan(1.4));
      expect(bounce(55, 50, loud), greaterThan(1.0));
      expect(bounce(50, 50, loud), greaterThan(bounce(60, 50, loud)));
    });
    test('far bars and silence stay still', () {
      expect(bounce(80, 50, loud), 1.0);
      expect(bounce(50, 50, List.filled(24, 0.0)), 1.0);
      expect(bounce(50, 50, const []), 1.0);
    });
  });

  group('BandMeter', () {
    List<double> run(BandMeter m, List<double> raw, int frames) {
      var out = <double>[];
      for (var i = 0; i < frames; i++) {
        out = m.update(raw);
      }
      return out;
    }

    test('a steady sound settles low instead of staying big', () {
      final m = BandMeter(4);
      expect(run(m, [0.9, 0.9, 0.9, 0.9], 90), everyElement(lessThan(0.35)));
    });

    test('a hit over a steady sound jumps high', () {
      final m = BandMeter(4);
      run(m, [0.5, 0.5, 0.5, 0.5], 90);
      final hit = m.update([0.95, 0.5, 0.5, 0.5]);
      expect(hit[0], greaterThan(0.8));
      expect(hit[1], lessThan(0.4));
    });

    test('bars fall smoothly after a hit, not at once', () {
      final m = BandMeter(1);
      run(m, [0.5], 90);
      m.update([0.95]);
      final next = m.update([0.5]);
      expect(next[0], greaterThan(0.6));
      expect(run(m, [0.5], 30)[0], lessThan(0.4));
    });

    test('peak caps hold, then drift down, never below the bar', () {
      final m = BandMeter(1);
      run(m, [0.5], 90);
      m.update([0.95]);
      final peak = m.caps[0];
      m.update([0.5]);
      expect(m.caps[0], peak, reason: 'holds');
      run(m, [0.5], 60);
      expect(m.caps[0], lessThan(peak));
      expect(m.caps[0], greaterThanOrEqualTo(m.levels[0]));
    });

    test('silence stays at the bottom', () {
      final m = BandMeter(3);
      expect(run(m, [0.0, 0.0, 0.0], 30), everyElement(lessThan(0.05)));
    });
  });
}
