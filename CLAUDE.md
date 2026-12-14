# Resonance

Offline Android music player in Flutter. Plays local files only; there is no downloader (a YouTube ripper was removed on purpose and must not come back). It goes online only for lyrics (lrclib, lyrics.ovh) and song info (iTunes Search).

## Layout

- `lib/main.dart`: boot, Hive boxes (`playlists`, `song_metadata`, `settings`, `waveforms`, `plays`, `auto_info`), GetX controllers, audio_service init.
- `lib/core/theme/app_theme.dart`: cyberpunk x Swiss theme. Near-black background, neon red `primary`, `cyan`, `yellow`; hairline borders, cut-corner panels, numbered section labels. `ink` is the light foreground colour; use `onPrimary` for text on neon fills.
- `lib/core/widgets/cyber.dart`: shared UI (`SectionLabel`, `SheetHeader`, `SheetAction`, `ArtThumb`, `CyberKey`, `AlphaScroller`, `fmtDuration`).
- `lib/core/services/library_service.dart`: Dart side of the `com.resonance/library` channel (MediaStore tags, embedded artwork, waveform peaks).
- `lib/core/services/listening.dart`: favorites (`settings` key `library.favorites`), play history (`plays` box), forgetting of deleted files (only with storage permission, and only after a file is missing in 3 scans over 7+ days), `PlayCounter` (a play = 30 s or half the song), and the For You list logic.
- `lib/core/utils/hive_keys.dart`: `safeKey` (FNV-1a hash). Hive keys max out at 255 bytes, which long non-ASCII paths exceed and corrupt the box, so every path-keyed box (`plays`, `song_metadata`, `waveforms`) uses `safeKey(path)` and keeps the path in the value. Old raw-path `song_metadata` keys are migrated at startup. `waveforms` (`lib/core/services/waveform_cache.dart`) holds one entry per song and resolution (`b`), values as bytes, tagged with the file's modified time; entries for songs gone from the library, and old-format ones, are dropped after each scan.
- `lib/core/services/metadata_service.dart`: display info, priority user edits > auto-fix (`auto_info`, state `applied` only) > file tags > tidied file name (`lib/core/utils/song_names.dart`: splits "Artist - Title", strips video junk like "(Official Video)"). `SongMetadata` field 5 is genre.
- `lib/core/services/auto_info.dart` + `itunes.dart`: "Fix song info" (library ⋮) and "Find info online" (song menu). iTunes lookups one per 3 s; confident matches (title ≥ 0.85, artist ≥ 0.8 similarity) applied, others go to a review list; states `applied`/`review`/`none`/`skipped`; artwork saved to `<docs>/auto_art/`, never replacing a file's embedded art; undo per song or all.
- `lib/features/player/controllers/player_controller.dart`: library scan, sort/grouping, queue, shuffle, gapless engine (ConcatenatingAudioSource holding current + next), fade-through crossfade, speed/pitch, sleep timer, session restore, home widget updates.
- `lib/features/library/`: song rows (swipe right = play next, left = queue), song options sheet, album/artist/genre/folder screen, For You tab + smart-list screen.
- `lib/features/player/screens/`: library home (tabs + mini player) and now playing (waveform seek, swipe art, lyrics, queue editor, engine sheet).
- `lib/core/services/audio_pulse.dart` + `pulse_math.dart`: Now Playing visualizer (tap the art; `settings` key `np.visualizer`): segmented meter bars with peak caps, driven by `BandMeter` (each band against its own recent level, gravity fall), which also bounces the seek bar. Live = Android `Visualizer` on our own audio session, which needs RECORD_AUDIO (asked once after an explanation, `settings` key `pulse.asked`); otherwise, or while capture sends only silence for 2 s, a loudness envelope (10/s, `waveforms` box under resolution -10, decoded on its own thread, songs over 20 min skipped) drives it. Runs only while Now Playing is open, playing, and the app is in the foreground.
- `lib/features/equalizer/`: 10-band EQ, tone, preamp, leveler, amp, surround, custom presets, per-output profiles.
- `android/app/src/main/kotlin/com/resonance/resonance/`:
  - `EqualizerPlugin.kt`: DynamicsProcessing (Android 9+) 10-band EQ + preamp + leveler + limiter; falls back to the device Equalizer; LoudnessEnhancer, Virtualizer; output-route detection.
  - `LibraryPlugin.kt`: MediaStore query, artwork extraction, sampled waveform.
  - `ResonanceWidget.kt`: home-screen widget + `com.resonance/widget` channel.
  - `VisualizerPlugin.kt`: live waveform + FFT (`com.resonance/visualizer`, frames on `com.resonance/visualizer/frames`).

## Build

- CI: `.github/workflows/build-apk.yml` builds on every push to `main` with Flutter 3.41.4 and commits `apk/resonance.apk` back to `main`. On failure it pushes the build log to the `ci-logs` branch (Actions logs are not readable from cloud sessions).
- Flutter 3.50+ needs Gradle 9.3.1; the project is on Gradle 8.14 / AGP 8.11.1 / Kotlin 2.2.20, so build locally with Flutter 3.41.x unless Gradle is upgraded.
- Release signing: `android/key.properties` + keystore (both gitignored). CI writes them from the secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. Without them release builds use the debug key.
- Tests: `flutter test` (LRC parsing, library filters, listening/play counting, swipe and haptics widgets, art gestures).
- Leave screens with `closeScreen(context)` and close dialogs with `Navigator.of(dialogContext).pop()`, never `Get.back()`: GetX's back closes an open toast instead of the screen or dialog.
- Library tabs switch by tapping only (TabBarView swipe is off) so row swipes never collide with tab swipes.

## State as of 2026-12-14

- Redesign, library browsing, EQ engine, gapless/crossfade/speed/pitch, waveform seek, queue editor and widget are merged to `main`. The APK builds in CI but has not been tested on a device yet.
- Signing secrets are set (2026-12-14); CI APKs use the permanent release key (alias `resonance`, SHA-256 `F3:A6:1D:9C:...:66:47:35`). The keystore and its passwords live outside the repo in `~/.config/resonance-signing/` on the dev machine. Installs signed with the old throwaway key must be uninstalled once.
- Known limits: crossfade is fade-out then fade-in (not overlapping, a second player would detach the EQ); the leveler is a compressor, not ReplayGain; genres need Android 11+; the scan covers Music and Download folders only.
