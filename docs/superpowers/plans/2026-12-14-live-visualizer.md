# Live Visualizer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tap-to-toggle oscilloscope art and a beat-bouncing seek bar on Now Playing.
**Architecture:** Native Visualizer (A) or envelope (B) → Dart `AudioPulse` → `ValueNotifier<PulseFrame>` → painters.
**Tech Stack:** Flutter 3.41.4, Kotlin, GetX, Hive, permission_handler.
**Spec:** `docs/superpowers/specs/2026-12-14-live-visualizer-design.md`

## Global Constraints
- No new packages. RECORD_AUDIO added to the manifest; requested only after the explanation, once.
- PulseFrame: `wave` 64 doubles −1..1, `bands` 24 doubles 0..1, `level` 0..1.
- Envelope: 20 values/s, ints 0..100, cached via `WaveformCache` with buckets 0.

## Review Focus
- Permission denied / "don't ask again": fallback B, no repeated prompts. (Task 3 test: asked flag.)
- Session id changes on new player source: capture restarts on the new id. (Task 3 test with fake channel.)
- Silence / paused: bands decay to 0, no stuck bars. (Task 1 smoothing test.)
- Envelope missing (decode failed): frame is flat, nothing crashes. (Task 1 test.)
- Low-end: painting allocates nothing per frame beyond Paths. (Review.)

---

### Task 1: Pure pulse maths — `lib/core/services/pulse_math.dart`, test `test/pulse_math_test.dart`
Produces: `class PulseFrame {wave, bands, level; static const silent}`; `List<double> wavePoints(Uint8List bytes, int n)` (unsigned 8-bit, 128 = 0); `List<double> fftBands(Uint8List fft, int n)` (Android format r0,rN/2,r1,i1,…; log-spaced bands, log magnitude normalised); `List<double> smooth(List<double> prev, List<double> next, {attack 0.6, decay 0.15})`; `PulseFrame envelopeFrame(List<int> env, Duration pos, double phase)` (env empty → silent).
- [ ] Tests: 128s → zeros, 255 → ~+1, 0 → −1, resampled to n; silent FFT → zeros, a strong low bin lights band 0 most; smoothing rises fast, falls slowly, reaches ~0 after silence; envelope frame level follows env at pos (pos 1.0 s → env[20]), empty env → silent.
- [ ] RED → implement → GREEN → commit.

### Task 2: Native — `VisualizerPlugin.kt`, `LibraryPlugin.envelope`, manifest, MainActivity registration
- [ ] Visualizer: captureSize = range max capped 1024, rate = min(maxCaptureRate, 20000), waveform+fft, release on stop/detach/error; `start` returns false on failure (no permission, exception).
- [ ] `envelope(path, perSecond)`: sequential full decode, RMS per window, normalised 0..100; runs on `waveIo`.
- [ ] `flutter build apk --release` succeeds. Commit.

### Task 3: `AudioPulse` service — `lib/core/services/audio_pulse.dart`, test `test/audio_pulse_test.dart`
Consumes Task 1. Produces `AudioPulse extends GetxService`: `ValueNotifier<PulseFrame> frame`, `RxBool live`, `Future<void> attach({required bool visible})`, `void setSession(int id)`, `void setPlaying(bool)`, `Future<bool> ensurePermission(Future<bool> Function() explain)`, injectable channel functions + envelope loader + permission functions.
- [ ] Tests (fakes): granted + start ok → live true, frames from native bytes; start fails → fallback frames from envelope; denied → fallback and never asked again; session change while live → stop + start(newId); not playing → frames decay to silent, capture stopped.
- [ ] RED → implement → GREEN → commit. Register in main; PlayerController feeds session id and playing state.

### Task 4: UI — `now_playing_screen.dart`
- [ ] Art tap toggles visualizer (persisted), first tap runs permission flow; `_OscilloscopePainter(repaint: frame)` over 0.25-opacity art; `_WavePainter` takes the notifier as `repaint` and bounces bars near the playhead; pulse attached while the screen is mounted.
- [ ] `flutter analyze` clean, tests pass, APK builds; CLAUDE.md updated. Commit.
