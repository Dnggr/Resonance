# Interactivity and listening memory — design

Approved 2026-12-14.

## Why

Resonance plays well but feels flat in the hand and forgets everything about
how it's used. Goal: make it feel physical and quick to drive with one thumb,
and let it learn what the listener likes.

## Goals

1. **Feel** — haptic ticks on transport keys, seek scrubbing, swipes and
   favoriting. Album art flies from the mini player into Now Playing.
2. **Gestures**
   - Song rows: swipe right = Play next, swipe left = Add to queue. The row
     springs back (nothing is removed) and a short toast confirms.
   - Now Playing art: double-tap left third = back 10 s, right third =
     forward 10 s, middle = toggle favorite (heart burst). Swipe down = close.
     Existing horizontal swipe to skip and long-press to edit stay.
   - Mini player: already swipes (skip / open); add haptics only.
3. **Listening memory**
   - Favorites: heart toggle in Now Playing, in the song options sheet, and by
     double-tap on the art. A small heart marks favorite rows.
   - Play history: a play counts once the song has played for
     min(30 s, half its length). Stores count + last-played time per path.
   - New first library tab **For You**: Favorites, Recently played, Most
     played, Rediscover (not played in 30+ days or never). Each section opens a
     full list with Play and Shuffle.
4. Keep the current cyberpunk/Swiss look. No new packages.

## Non-goals

- Smart lists don't appear in the Playlists screen (they live in For You).
- No listening-stats dashboard, no settings toggle for haptics.
- No cloud sync of favorites/history.

## Anti-goals

- Gestures must not fire by accident while scrolling (swipe thresholds).
- Must not touch gapless/crossfade behaviour or slow the low-end-device path.

## Approach (decided)

One approach was sensible: a small `ListeningService` (GetX service, Hive)
owns favorites and plays; pure functions do the ranking so they're unit
tested; `PlayerController` reports play progress to it from its existing
position listener. UI changes stay inside the existing screens/widgets plus
one new For You tab and one smart-list screen. Alternatives (storing plays in
`SongMetadata` Hive objects, or a separate database package) were dropped:
the first changes a generated adapter and mixes user edits with stats, the
second adds a dependency for a few hundred rows.

## Storage

- Hive box `plays`: key = song path, value = `{'c': count, 'l': lastPlayedMs}`.
- Favorites: `settings` box key `library.favorites` (list of paths), like the
  existing `library.hidden`.

## Left to the builder

Exact haptic strengths, animation timings, section sizes (default 20 for
recent/most, 25 random picks for Rediscover), and the toast wording.
