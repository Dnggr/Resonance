# Automatic Song Info Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Tidy messy titles/artists offline and fill artwork, album and genre from iTunes, with a review list and undo.

**Architecture:** Pure name parsing and match scoring in `lib/core/utils/song_names.dart`; iTunes client + `AutoInfoService` (Hive box `auto_info`, background job) in `lib/core/services/auto_info.dart`; `MetadataService` display chain gains auto-fix and tidied-name layers; UI: Fix screen, per-song action, genre in the edit sheet.

**Tech Stack:** Flutter 3.41.4, GetX, Hive, `http` (already a dependency).

**Spec:** `docs/superpowers/specs/2026-12-14-auto-song-info-design.md`

## Global Constraints

- No new packages. No writes to music files.
- Precedence: your edits > auto-fix > file tags > tidied file name.
- iTunes: `https://itunes.apple.com/search?term=…&entity=song&limit=5`, one request per 3 s, artwork `100x100` → `600x600`.
- Confident = title similarity ≥ 0.85 and artist similarity ≥ 0.8.
- Box `auto_info` keyed by `safeKey(path)`; value `{p, title, artist, album, genre, art, state}` with state `applied | review | none`.
- Artwork files: `<app docs>/auto_art/<safeKey>.jpg`.
- `SongMetadata` gets `genre` as HiveField 5; old records (5 fields) must still read.

## Review Focus

- Titles with " - " inside the song name and no artist ("Re-Up - Remix"): split on " - " with spaces only, never on a bare hyphen ("Cotton-Eye Stan" stays whole). Test in Task 1.
- Songs with real tags must not change display. Test in Task 3.
- Network down / HTTP 403/429: job stops, keeps progress, shows a message; no song marked `none` because of an error. Test in Task 2 (client returns error vs empty).
- A user edit made after an auto-fix still wins. Test in Task 3.
- Old `SongMetadata` records without field 5 read with `genre == null`. Test in Task 3.

---

### Task 1: Name tidying and match scoring

**Files:** Create `lib/core/utils/song_names.dart`; Test `test/song_names_test.dart`.

**Produces:**
- `class TidyName { final String title; final String? artist; }`
- `TidyName tidyName(String raw)`
- `bool looksMessy(String raw)` — true if raw contains " - "/" – "/" — " or bracketed junk.
- `double similarity(String a, String b)` — 0..1 over normalised word tokens (lowercase, strip accents-insensitive punctuation, drop junk and "feat" credits), Jaccard-style.

- [ ] Tests: `tidyName('Creed - One Last Breath (Official HD Music Video)')` → title `One Last Breath`, artist `Creed`; `'DJ Nestor - Sleepwalker (Slowed)'` keeps `(Slowed)` in title; `'Cowbell Cult - Smoke (feat. JOEHDAH)'` → title `Smoke (feat. JOEHDAH)`; `'Cotton-Eye Stan'` → title unchanged, artist null; `'Artist – Song [HD] (Lyrics)'` → `Song`; `'Song | Official Audio'` → `Song`; `'Artist - Song ft. Other'` → title `Song (feat. Other)`; `similarity('One Last Breath','one last breath')` = 1; `similarity('Smoke (feat. X)','Smoke')` ≥ 0.85; `similarity('Creed','Creed Bratton')` < 0.8.
- [ ] Run → FAIL (missing file). Implement. Run `flutter test` → pass. Commit.

### Task 2: iTunes client

**Files:** Create `lib/core/services/itunes.dart`; Test `test/itunes_test.dart`.

**Produces:**
- `class InfoMatch { title, artist, album, genre, artUrl (600x600) }`
- `class LookupError implements Exception`
- `Future<List<InfoMatch>> searchItunes(String term, {http.Client? client})` — throws `LookupError` on network error / non-200; returns `[]` for no results.
- `InfoMatch? bestMatch(List<InfoMatch> results, TidyName want)` + `bool isConfident(InfoMatch m, TidyName want)`.

- [ ] Tests with `MockClient` (package:http/testing.dart): parses sample JSON into InfoMatch with `600x600` art URL; 429 → throws LookupError; empty results → `[]`; `isConfident` true for exact title+artist, false when artist missing in want; `bestMatch` prefers higher title+artist similarity.
- [ ] RED, implement, GREEN, commit.

### Task 3: Display chain + genre field

**Files:** Modify `lib/core/models/song_metadata.dart`, `song_metadata.g.dart`, `lib/core/services/metadata_service.dart`; Test `test/display_chain_test.dart`.

**Consumes:** `tidyName`. **Produces:** `AutoInfo` read via `MetadataService.auto(path) -> Map?` (reads box `auto_info` if open, state `applied` only); `displayGenre` uses user genre > auto > tags.

- [ ] Tests (Hive temp dir): old 5-field record reads with genre null; no tags + messy name → displayTitle/Artist from tidyName; tagged song unchanged; applied auto info beats tags; user customTitle beats auto; `artImagePath` returns user art, else auto art.
- [ ] RED, implement, GREEN, commit.

### Task 4: AutoInfoService (job, review, undo)

**Files:** Create `lib/core/services/auto_info.dart`; Modify `lib/main.dart` (open `auto_info`, register service); Test `test/auto_info_test.dart`.

**Produces:** `class AutoInfoService extends GetxService` with `RxBool running`, `RxInt done`, `RxInt total`, `RxString message`, `RxList<String> reviewPaths`; `List<String> candidates(Iterable<SongFile-like paths>, ...)`; `Future<void> fixAll(List<({String path, String raw})> songs)`; `Future<InfoMatch?> lookupOne(String path, String raw)`; `Future<void> accept(String path, InfoMatch m)`; `Future<void> skip(String path)`; `Future<void> undo(String path)`; `Future<void> undoAll()`; `Future<void> retryUnmatched()`. Injectable `searcher` and `artSaver` and `delay` for tests.

- [ ] Tests (fake searcher): confident → state applied with fields; unsure → review + in reviewPaths; no results → none, not retried by fixAll, retried by retryUnmatched; LookupError → stops, message set, remaining songs untouched; undo removes entry and art file; songs already with user edits for all fields skipped.
- [ ] RED, implement, GREEN, commit.

### Task 5: UI

**Files:** Create `lib/features/library/screens/fix_info_screen.dart`; Modify `player_screen.dart` (⋮ "Fix song info"), `song_widgets.dart` (song menu "Find info online", "Undo auto-fix"), `now_playing_screen.dart` (EditMetadataSheet genre field), `player_controller.dart` (expose candidate list).

- [ ] Fix screen: progress bar + "34 / 97", Start / Stop, Retry unmatched, Undo all; review list rows: suggested 600px cover, title/artist/album/genre, Accept / Skip.
- [ ] Per-song: "Find info online" shows a sheet with the suggestion (Accept / Skip) or "No match".
- [ ] `flutter analyze` clean, `flutter test` pass, `flutter build apk --release` ok. Update CLAUDE.md. Commit.
