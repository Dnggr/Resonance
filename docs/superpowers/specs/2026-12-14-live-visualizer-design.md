# Live visualizer — design

Approved 2026-12-14 (user picked A with B as fallback).

## Why

Now Playing should feel alive: the art can turn into a wave that dances to
the music, and the waveform seek bar bounces with the beat (user's sketch).

## Goals

1. **Tap the art** (Now Playing) to swap it for a live oscilloscope line in
   the same cut-corner frame, neon red with glow, faint album art behind.
   Tap again for the picture. Choice remembered (`settings` key
   `np.visualizer`). Double-tap gestures, swipes and long-press keep working.
2. **Seek bar bounces**: bars within ±16 of the playhead scale with the
   current frequency bands; played/unplayed colours and seeking unchanged.
3. **Source A (live)**: Android `android.media.audiofx.Visualizer` on the
   player's audio session (same id the EQ uses): waveform + FFT, ~20 fps.
   Needs RECORD_AUDIO. First time the art is tapped: a short in-app note
   ("Resonance listens to its own playback to draw the wave — nothing is
   recorded") then the Android prompt. Asked once (`settings` key
   `pulse.asked`).
4. **Source B (fallback)**: no permission, or Visualizer fails: a loudness
   envelope (20 values per second, full decode, computed natively off the
   main thread, cached in `waveforms` box as resolution 0) drives a
   synthesised wave and bands at the current position.
5. Animation runs only while Now Playing is open, the song is playing and
   the app is in the foreground. Repaint via `CustomPainter(repaint:)`, no
   widget rebuilds per frame.

## Non-goals

- No visualizer in the mini player, library or notification.
- No visualizer settings screen beyond the art toggle.

## Anti-goals

- No permission prompt without the explanation first, and never more than once.
- No dropped audio or jank on low-end phones: capture off, painting cheap.

## Approach

New `VisualizerPlugin.kt` (MethodChannel `com.resonance/visualizer`:
`start(sessionId)`, `stop()`; EventChannel `com.resonance/visualizer/frames`
sending `{w: bytes, f: bytes}`), new `envelope(path, perSecond)` in
`LibraryPlugin.kt`. Dart `AudioPulse` service turns either source into a
`ValueNotifier<PulseFrame>` (`wave` 64 points −1..1, `bands` 24 values 0..1).
Pure conversions (bytes → points/bands, envelope → frame, smoothing) are
unit tested.

Alternatives dropped: global output-mix session 0 (deprecated, catches other
apps' audio); fake random animation (doesn't follow the song).
