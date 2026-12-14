# Interactivity and Listening Memory Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Haptics, swipe/double-tap gestures, favorites, play history and a For You tab.

**Architecture:** Pure ranking/threshold functions in `lib/core/services/listening.dart` (unit tested) plus a `ListeningService` GetxService holding favorites and plays in Hive. `PlayerController._onPosition` reports progress to it. UI changes in existing widgets plus a For You tab and a smart-list screen.

**Tech Stack:** Flutter 3.41.4, GetX, Hive, `HapticFeedback` from `flutter/services`.

**Spec:** `docs/superpowers/specs/2026-12-14-interactivity-design.md`

## Global Constraints

- No new packages in `pubspec.yaml`.
- Play counts once at `min(30 s, duration / 2)` of listening.
- Storage: Hive box `plays` (path → `{'c': int, 'l': int ms}`); favorites in `settings` key `library.favorites` (List<String>).
- Rediscover = never played or last played ≥ 30 days ago; 25 random picks. Recent / Most = 20.
- Keep theme: `AppTheme`, `SectionLabel`, `SheetAction`, `CyberKey`, `ArtThumb`.
- Don't change gapless / crossfade logic.

## Review Focus

- Repeat-one (song loops): each loop must count as a new play — position jumping back resets the counted flag. Test in Task 1 (`shouldResetCount`).
- Seeking forward past the threshold counts (it's how users skip intros); acceptable, documented.
- Songs whose path no longer exists in the library (deleted files) must not appear in For You lists — ranking takes the current library. Test in Task 1.
- Duration unknown (0) → threshold falls back to 30 s. Test in Task 1.
- Vertical scroll in lists must not trigger row swipes: use `Dismissible` with `direction: horizontal` and `dismissThresholds` 0.3.

---

### Task 1: Listening logic + service

**Files:**
- Create: `lib/core/services/listening.dart`
- Modify: `lib/main.dart` (open box `plays`, `Get.put(ListeningService(), permanent: true)` after `MetadataService`)
- Test: `test/listening_test.dart`

**Interfaces — Produces:**
- `class PlayStat { final int count; final int lastMs; }`
- `Duration playThreshold(Duration total)` → `min(30s, total/2)`; `30s` when total ≤ 0.
- `bool shouldResetCount(Duration previous, Duration now)` → true when `now < previous - 5s`.
- `List<String> recentPaths(Map<String, PlayStat> stats, Set<String> library, {int limit = 20})` — by lastMs desc.
- `List<String> mostPlayedPaths(Map<String, PlayStat> stats, Set<String> library, {int limit = 20})` — by count desc, tie lastMs desc.
- `List<String> rediscoverPaths(Map<String, PlayStat> stats, Iterable<String> library, DateTime now, Random rng, {int limit = 25})`.
- `class ListeningService extends GetxService` with `RxSet<String> favorites`, `RxInt revision` (bumped on each recorded play), `bool isFavorite(String path)`, `bool toggleFavorite(String path)` (returns new state), `void recordPlay(String path)`, `Map<String, PlayStat> get stats`.

- [ ] Step 1: Write tests: `playThreshold(Duration(minutes:4)) == 30s`; `playThreshold(Duration(seconds:40)) == 20s`; `playThreshold(Duration.zero) == 30s`; `shouldResetCount(90s, 1s)` true, `(90s, 88s)` false; `recentPaths` orders by lastMs and drops paths not in library; `mostPlayedPaths` ties broken by lastMs; `rediscoverPaths` includes never-played and 31-day-old, excludes 2-day-old, respects limit.
- [ ] Step 2: `flutter test test/listening_test.dart` → FAIL (missing file).
- [ ] Step 3: Implement functions and service. Service reads/writes box `plays` and `settings`, guards when boxes aren't open (tests don't open Hive).
- [ ] Step 4: `flutter test` → all pass.
- [ ] Step 5: Commit.

### Task 2: Count plays from the player

**Files:** Modify `lib/features/player/controllers/player_controller.dart`

**Consumes:** `playThreshold`, `shouldResetCount`, `ListeningService.recordPlay`.

- [ ] Step 1: Add `String? _countedPath; Duration _lastCountPos`. In `_onPosition(p)` (before the 200 ms throttle): if `shouldResetCount(_lastCountPos, p)` clear `_countedPath`; if current song path != `_countedPath` and `p >= playThreshold(player.duration ?? Duration.zero)` → `recordPlay`, set `_countedPath`. Clear `_countedPath` in `_playCurrentQueueItem` and in `_onSourceIndex` after advancing.
- [ ] Step 2: `flutter analyze` → no new issues; `flutter test` → pass.
- [ ] Step 3: Commit.

### Task 3: Haptics

**Files:** Modify `lib/core/widgets/cyber.dart`, `lib/features/player/screens/player_screen.dart` (MiniPlayer), `now_playing_screen.dart` (`_WaveSeekBar`, `_PlayerPage._onDragEnd`).

**Produces:** `abstract final class Haptics { static void tap(); static void tick(); static void thud(); }` in `cyber.dart` → `lightImpact`, `selectionClick`, `mediumImpact`.

- [ ] Step 1: `CyberKey.onTap` → `Haptics.tap()` then callback. MiniPlayer swipe skip/open → `Haptics.tick()`. Seek drag start and end → `tick`; tap seek → `tick`. Art swipe skip → `tick`.
- [ ] Step 2: `flutter analyze` clean. Commit.

### Task 4: Favorites UI + song row swipes

**Files:** Modify `lib/features/library/song_widgets.dart`, `now_playing_screen.dart`.

**Consumes:** `ListeningService`.

- [ ] Step 1: `SongTile`: wrap in `Dismissible(key: ValueKey('swipe-${song.path}-$number'), direction: horizontal, confirmDismiss: … returns false)`. startToEnd → `addToPlayNext` (cyan background, "PLAY NEXT"); endToStart → `addToQueueEnd` (yellow background, "QUEUE"). `Haptics.thud()` on trigger. Show a filled heart (`Icons.favorite_sharp`, primary, size 12) before the duration when favorite.
- [ ] Step 2: Options sheet: first action "Add to favorites"/"Remove from favorites".
- [ ] Step 3: Now Playing title row: heart `IconButton` before the add-to-playlist button, reactive to `favorites`.
- [ ] Step 4: Check that `addToPlayNext`/`addToQueueEnd` already toast; if not, toast "PLAY NEXT"/"QUEUED" + title via existing `_toast`.
- [ ] Step 5: `flutter analyze` clean. Commit.

### Task 5: Now Playing gestures + hero art

**Files:** Modify `now_playing_screen.dart`, `player_screen.dart`, `song_widgets.dart` (`openNowPlaying`).

- [ ] Step 1: Art `GestureDetector`: `onDoubleTapDown` stores local x; `onDoubleTap`: left third → `seekTo(position - 10s)` clamped ≥ 0, right third → `+10s` clamped ≤ duration, middle → `toggleFavorite` + heart burst overlay (scale 0.6→1.2, fade, 600 ms). Seek shows "−10" / "+10" flash label on that side. `Haptics.tap()`.
- [ ] Step 2: Swipe down to close: `onVerticalDragEnd` velocity > 500 → `Get.back()`.
- [ ] Step 3: Hero tag `'now-playing-art'` on mini player `ArtThumb` and on the Now Playing art (wrap the `AnimatedSwitcher`). Use `Transition.fadeIn`-compatible route: keep `Transition.downToUp`.
- [ ] Step 4: `flutter analyze` clean. Commit.

### Task 6: For You tab + smart list screen

**Files:**
- Create: `lib/features/library/screens/for_you_screen.dart` (`ForYouTab`, `SmartListScreen`, `enum SmartList { favorites, recent, mostPlayed, rediscover }`)
- Modify: `player_screen.dart` (tabs: `For You` first; TabController length +1)

**Consumes:** ranking functions, `ListeningService.favorites/revision/stats`, `ctrl.songs`, `ctrl.playList(list, i, source)`, `ctrl.shuffleAll(list, source)`, `SongTile`.

- [ ] Step 1: `SmartList.songs(ctrl, svc)` resolves paths → `SongFile`s from `ctrl.songs`. Rediscover uses a `Random` seeded once per day (`DateTime.now()` day number) so the list is stable while browsing.
- [ ] Step 2: `ForYouTab`: per section `SectionLabel` header with count + PLAY / SHUFFLE keys; Recent and Rediscover show a horizontal strip of `ArtThumb` (size 96) + title; Favorites and Most played show up to 5 `SongTile`s; header tap → `SmartListScreen`. Empty history → hint text "Play some music — this fills up as you listen."
- [ ] Step 3: `SmartListScreen`: back bar, title, count, Play/Shuffle, list of `SongTile` (Most played detail = "N PLAYS").
- [ ] Step 4: `flutter analyze` clean; `flutter test` pass; `flutter build apk --release` succeeds. Commit.
