import 'dart:convert';

import 'package:http/http.dart' as http;
import '../utils/song_names.dart';

/// A song's info as found online.
class InfoMatch {
  final String title;
  final String artist;
  final String? album;
  final String? genre;
  final String? artUrl;
  const InfoMatch({
    required this.title,
    required this.artist,
    this.album,
    this.genre,
    this.artUrl,
  });
}

/// The lookup failed (offline, rate limited, server error): try again later.
class LookupError implements Exception {
  final String message;
  const LookupError(this.message);
  @override
  String toString() => message;
}

/// Searches the free iTunes catalogue (no key). Throws [LookupError] when the
/// service can't answer; an empty list means it answered "nothing found".
Future<List<InfoMatch>> searchItunes(String term, {http.Client? client}) async {
  final url = Uri.https('itunes.apple.com', '/search',
      {'term': term, 'entity': 'song', 'limit': '5'});
  final c = client ?? http.Client();
  try {
    final res = await c.get(url).timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      throw LookupError(res.statusCode == 403 || res.statusCode == 429
          ? 'Too many lookups, try again in a few minutes'
          : 'Lookup failed (${res.statusCode})');
    }
    final json = jsonDecode(utf8.decode(res.bodyBytes));
    final results = json is Map ? json['results'] : null;
    if (results is! List) return const [];
    return [
      for (final r in results)
        if (r is Map && r['trackName'] is String && r['artistName'] is String)
          InfoMatch(
            title: r['trackName'] as String,
            artist: r['artistName'] as String,
            album: r['collectionName'] as String?,
            genre: r['primaryGenreName'] as String?,
            artUrl: (r['artworkUrl100'] as String?)
                ?.replaceAll('100x100', '600x600'),
          ),
    ];
  } on LookupError {
    rethrow;
  } catch (e) {
    throw const LookupError('No connection');
  } finally {
    if (client == null) c.close();
  }
}

double _titleScore(InfoMatch m, TidyName want) =>
    similarity(want.title, m.title, keepJunkInB: true);

double _score(InfoMatch m, TidyName want) =>
    _titleScore(m, want) +
    (want.artist == null ? 0 : similarity(m.artist, want.artist!));

/// Title and artist both clearly agree, safe to apply without asking.
bool isConfident(InfoMatch m, TidyName want) =>
    want.artist != null &&
    _titleScore(m, want) >= 0.85 &&
    similarity(m.artist, want.artist!) >= 0.8;

/// The closest result, or null when even the closest title is far off
/// (so the review list isn't filled with unrelated songs).
InfoMatch? bestMatch(List<InfoMatch> results, TidyName want) {
  InfoMatch? best;
  var bestScore = -1.0;
  for (final m in results) {
    final s = _score(m, want);
    if (s > bestScore) {
      best = m;
      bestScore = s;
    }
  }
  if (best == null || _titleScore(best, want) < 0.5) return null;
  return best;
}
