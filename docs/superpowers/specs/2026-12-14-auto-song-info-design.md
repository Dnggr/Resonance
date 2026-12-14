# Automatic song info — design

Approved 2026-12-14.

## Why

Many songs were downloaded with VidMate: messy file names ("Creed - One Last
Breath (Official HD Music Video)"), no tags, no artwork. The library should
look like an album collection, without hand-editing every song.

## Goals

1. **Offline name tidy (automatic, instant).** For a song whose file has no
   artist tag, or whose title tag/file name carries "Artist - Title" or video
   junk, derive title and artist from the name: split on the first " - " /
   " – " / " — ", strip junk in brackets — (Official …Video/Audio/Lyric…),
   (Lyrics), (Lyric Video), (Audio), [HD], (HD), (HQ), (4K), (Visualizer),
   (Official), "| …" tails — and trailing "ft./feat." credits move into the
   title as "(feat. X)". Computed at display time; nothing stored. Songs with
   proper tags are untouched.
2. **"Fix song info" (library ⋮ menu).** Looks up each song that still lacks
   artwork, or is "messy" (no artist tag), on the iTunes Search API, one
   request every 3 s (Apple rate limit), with progress "34 / 97". Runs in the
   background; a screen shows progress and can be closed. Confident matches
   (title similarity ≥ 0.85 and artist similarity ≥ 0.8 after normalising)
   are applied; others go to a **review list** (suggested cover + title /
   artist / album / genre, Accept / Skip). No match → remembered so it isn't
   asked again unless "Retry unmatched".
3. **"Find info online" in each song's menu**: same lookup for one song;
   always shows the suggestion for Accept / Skip.
4. **Precedence:** your edits > auto-fix > file tags > tidied file name.
   Auto-fix never overwrites your own edits. "Undo auto-fix" on a song
   removes it; "Undo all auto-fixes" in the Fix screen.
5. Genre becomes editable in "Edit song info".

## Non-goals

- No writing into the music files themselves (other apps won't see it).
- No other lookup services; no lyrics changes.

## Anti-goals

- A wrong cover silently applied to many songs: guarded by the confidence
  rule + review list + undo.
- Hammering the API or the phone: sequential, 3 s spacing, stops on errors.

## Approach (decided)

iTunes Search API (`https://itunes.apple.com/search?term=…&entity=song&limit=5`),
no key, artwork via `artworkUrl100` rewritten to 600×600. Results stored in a
new Hive box `auto_info` keyed by `safeKey(path)`:
`{p, title, artist, album, genre, art (local file path), state: applied|review|none}`.
Artwork saved to `<app docs>/auto_art/<safeKey>.jpg`. Genre added to
`SongMetadata` as HiveField 5 (adapter updated by hand, backward compatible).

Alternatives dropped: MusicBrainz (1 req/s, no genres, weak artwork),
Deezer (genre needs a second album call), writing tags into files (needs
native tag writer and per-file write permission under scoped storage).

## Left to the builder

Exact junk word list beyond the above, similarity measure (token-based),
review screen layout in the current cyberpunk style.
