import 'dart:math';
import 'dart:typed_data';

/// One animation frame: an oscilloscope line, frequency bands and loudness.
class PulseFrame {
  /// 64 points, −1..1.
  final List<double> wave;

  /// 24 bands from bass to treble, 0..1.
  final List<double> bands;

  /// Overall loudness, 0..1.
  final double level;

  /// Peak caps above [bands] (same length, or empty).
  final List<double> caps;

  const PulseFrame(this.wave, this.bands, this.level, {this.caps = const []});

  static const wavePointCount = 64;
  static const bandCount = 24;
  static final silent = PulseFrame(
      List.filled(wavePointCount, 0.0), List.filled(bandCount, 0.0), 0);
}

/// Android Visualizer waveform bytes (unsigned 8-bit, 128 = silence) as [n]
/// points in −1..1.
List<double> wavePoints(Uint8List bytes, int n) {
  if (bytes.isEmpty) return List.filled(n, 0.0);
  return List.generate(n, (i) {
    final b = bytes[(i * bytes.length) ~/ n];
    return ((b - 128) / 127).clamp(-1.0, 1.0);
  });
}

int _signed(int b) => b > 127 ? b - 256 : b;

/// Android Visualizer FFT bytes (r0, rN/2, r1, i1, r2, i2, …; signed) as [n]
/// bands in 0..1. The lowest bands are one bin (about 43 Hz) each so bass
/// notes stay apart, the rest spread logarithmically; loudness is on a
/// decibel scale so quiet parts look quiet and hits stand out.
List<double> fftBands(Uint8List fft, int n) {
  final bins = fft.length ~/ 2;
  if (bins < 2 || n < 1) return List.filled(n, 0.0);
  final top = bins - 1;
  final edges = List<int>.filled(n + 1, 0);
  edges[0] = 1;
  for (var b = 1; b <= n; b++) {
    edges[b] = max(edges[b - 1] + 1, pow(top, b / n).floor());
  }
  edges[n] = max(edges[n], top + 1);
  const floorDb = 10.0, topDb = 42.1; // magnitude ~3 .. 128
  return List.generate(n, (b) {
    final lo = min(edges[b], top);
    final hi = min(max(lo, edges[b + 1] - 1), top);
    var peak = 0.0;
    for (var k = lo; k <= hi; k++) {
      final re = _signed(fft[2 * k]).toDouble();
      final im = _signed(fft[2 * k + 1]).toDouble();
      peak = max(peak, sqrt(re * re + im * im));
    }
    if (peak <= 0) return 0.0;
    final db = 20 * log(peak) / ln10;
    return ((db - floorDb) / (topDb - floorDb)).clamp(0.0, 1.0);
  });
}

/// Eases [prev] toward [next]: quick to rise, slow to fall, like a VU meter.
List<double> smooth(List<double> prev, List<double> next,
    {double attack = 0.6, double decay = 0.15}) {
  return List.generate(next.length, (i) {
    final p = i < prev.length ? prev[i] : 0.0;
    final t = next[i] > p ? attack : decay;
    return p + (next[i] - p) * t;
  });
}

/// Without live audio: a frame drawn from the song's loudness envelope
/// ([env], [envelopeRate] values a second, 0..100) at [pos]. [phase] advances each frame
/// so the line keeps moving.
const envelopeRate = 10;

PulseFrame envelopeFrame(List<int> env, Duration pos, double phase) {
  if (env.isEmpty) return PulseFrame.silent;
  int at(int i) => env[i.clamp(0, env.length - 1)];
  final idx = pos.inMilliseconds * envelopeRate ~/ 1000;
  final level = at(idx) / 100;
  final hit = max(0, at(idx) - at(idx - 1)) / 100;
  final bands = List.generate(PulseFrame.bandCount, (b) {
    final local = at(idx - b ~/ 6) / 100;
    final wobble = 0.55 + 0.45 * sin(phase * (1.3 + b * 0.37) + b * 1.7).abs();
    final bass = b < 6 ? hit * (1 - b / 6) * 1.5 : 0;
    return (local * wobble + bass).clamp(0.0, 1.0);
  });
  final wave = List.generate(PulseFrame.wavePointCount, (i) {
    final x = i / (PulseFrame.wavePointCount - 1);
    final v = 0.65 * sin(2 * pi * x * 3 + phase * 4) +
        0.35 * sin(2 * pi * x * 7.3 - phase * 6.1);
    return (v * level).clamp(-1.0, 1.0);
  });
  return PulseFrame(wave, bands, level);
}

/// How much seek-bar bar [i] grows (≥ 1) when the playhead is at bar [head]:
/// bars within [reach] of it bounce with [bands], strongest at the playhead
/// (bass) fading out to the sides (treble).
double bounce(int i, int head, List<double> bands, {int reach = 16}) {
  final d = (i - head).abs();
  if (d > reach || bands.isEmpty) return 1;
  final band = bands[(d * bands.length ~/ (reach + 1)).clamp(0, bands.length - 1)];
  return 1 + 0.7 * band * (1 - d / (reach + 1));
}

/// Turns raw band levels into meter bars that move with the music: each
/// band is compared with its own recent level (so steady sounds settle and
/// beats, hits and new notes jump), bars rise at once and fall with gravity,
/// and a peak cap holds briefly at each bar's high point before drifting down.
class BandMeter {
  /// How fast a band's "recent level" follows it (per frame).
  static const _follow = 0.06;
  static const _fall = 0.06;
  static const _capFall = 0.015;
  static const _capHold = 8;

  final List<double> _avg, _dev;
  final List<double> levels, caps;
  final List<int> _hold;
  bool _started = false;

  BandMeter(int n)
      : _avg = List.filled(n, 0.0),
        _dev = List.filled(n, 0.0),
        levels = List.filled(n, 0.0),
        caps = List.filled(n, 0.0),
        _hold = List.filled(n, 0);

  List<double> update(List<double> raw) {
    final n = min(raw.length, levels.length);
    if (!_started) {
      for (var i = 0; i < n; i++) {
        _avg[i] = raw[i];
      }
      _started = true;
    }
    for (var i = 0; i < n; i++) {
      final v = raw[i];
      final diff = v - _avg[i];
      // Above its recent level → tall; at it → low; silence → nothing.
      final contrast = (0.2 + diff / (3 * max(_dev[i], 0.04))).clamp(0.0, 1.0);
      final target = contrast * min(1.0, v / 0.15);
      _avg[i] += diff * _follow;
      _dev[i] += (diff.abs() - _dev[i]) * _follow;

      levels[i] = target >= levels[i] ? target : max(target, levels[i] - _fall);
      if (levels[i] >= caps[i]) {
        caps[i] = levels[i];
        _hold[i] = _capHold;
      } else if (_hold[i] > 0) {
        _hold[i]--;
      } else {
        caps[i] = max(levels[i], caps[i] - _capFall);
      }
    }
    return List.of(levels);
  }

  /// Bars and caps drop to the floor (paused, new song).
  void reset() {
    _started = false;
    levels.fillRange(0, levels.length, 0);
    caps.fillRange(0, caps.length, 0);
    _hold.fillRange(0, _hold.length, 0);
  }
}
