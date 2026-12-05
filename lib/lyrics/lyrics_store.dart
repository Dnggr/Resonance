import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../core/utils/audio_files.dart';

class LrcLine {
  final Duration time;
  final String text;
  const LrcLine({required this.time, required this.text});
}

final _lrcStamp = RegExp(r'\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]');

List<LrcLine> parseLrc(String content) {
  final lines = <LrcLine>[];
  for (final rawLine in const LineSplitter().convert(content)) {
    var rest = rawLine.trim();
    final times = <Duration>[];
    while (true) {
      final match = _lrcStamp.matchAsPrefix(rest);
      if (match == null) break;
      final fraction = (match.group(3) ?? '0').padRight(3, '0');
      times.add(Duration(
        minutes: int.parse(match.group(1)!),
        seconds: int.parse(match.group(2)!),
        milliseconds: int.parse(fraction),
      ));
      rest = rest.substring(match.end).trimLeft();
    }
    for (final time in times) {
      lines.add(LrcLine(time: time, text: rest.trim()));
    }
  }
  lines.sort((a, b) => a.time.compareTo(b.time));
  return lines;
}

String formatLrcTime(Duration d) {
  final m = d.inMinutes.toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  final cs =
      (d.inMilliseconds.remainder(1000) ~/ 10).toString().padLeft(2, '0');
  return '[$m:$s.$cs]';
}

String _stem(String audioPath) => stripAudioExt(audioPath);

String _pathKey(String path) {
  var hash = 0xcbf29ce484222325;
  for (final byte in utf8.encode(path)) {
    hash ^= byte;
    hash *= 0x100000001b3;
  }
  return hash.toUnsigned(63).toRadixString(16);
}

Future<File> _privateLyricsFile(String audioPath) async {
  final docs = await getApplicationDocumentsDirectory();
  return File('${docs.path}/lyrics/${_pathKey(audioPath)}.lrc');
}

Future<String?> readLocalLyrics(String audioPath) async {
  final stem = _stem(audioPath);
  final candidates = [
    await _privateLyricsFile(audioPath),
    File('$stem.lrc'),
    File('$stem.txt'),
  ];
  for (final file in candidates) {
    try {
      if (!await file.exists()) continue;
      final content = await file.readAsString();
      if (content.trim().isNotEmpty) return content;
    } catch (_) {}
  }
  return null;
}

Future<void> saveLyrics(String audioPath, String content) async {
  final private = await _privateLyricsFile(audioPath);
  try {
    await File('${_stem(audioPath)}.lrc').writeAsString(content);
    if (await private.exists()) await private.delete();
    return;
  } on FileSystemException {
    await private.parent.create(recursive: true);
    await private.writeAsString(content);
  }
}

Future<void> deleteLocalLyrics(String audioPath) async {
  for (final file in [
    await _privateLyricsFile(audioPath),
    File('${_stem(audioPath)}.lrc'),
  ]) {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}

bool _knownArtist(String? artist) =>
    artist != null && artist.isNotEmpty && artist != 'Unknown Artist';

Future<String?> fetchLyrics({
  required String title,
  String? artist,
  int? durationSeconds,
}) async {
  final synced = await _fetchFromLrclib(
      title: title, artist: artist, durationSeconds: durationSeconds);
  if (synced != null) return synced;
  if (!_knownArtist(artist)) return null;
  try {
    return await fetchPlainLyrics(title: title, artist: artist!);
  } catch (_) {
    return null;
  }
}

Future<String?> fetchPlainLyrics({
  required String title,
  required String artist,
}) async {
  final res = await http
      .get(Uri.parse('https://api.lyrics.ovh/v1/'
          '${Uri.encodeComponent(artist)}/${Uri.encodeComponent(title)}'))
      .timeout(const Duration(seconds: 8));
  if (res.statusCode != 200) return null;
  final json = jsonDecode(utf8.decode(res.bodyBytes));
  final lyrics = json is Map ? json['lyrics'] : null;
  if (lyrics is! String) return null;
  final cleaned = lyrics.replaceAll('\r', '').trim();
  return cleaned.isEmpty ? null : cleaned;
}

Future<String?> _fetchFromLrclib({
  required String title,
  String? artist,
  int? durationSeconds,
}) async {
  const base = 'https://lrclib.net/api';

  String? pick(Map entry) {
    final synced = entry['syncedLyrics'];
    if (synced is String && synced.isNotEmpty) return synced;
    final plain = entry['plainLyrics'];
    return plain is String && plain.isNotEmpty ? plain : null;
  }

  int durationGap(Map entry) {
    final d = entry['duration'];
    if (durationSeconds == null || d is! num) return 1 << 30;
    return (d - durationSeconds).abs().round();
  }

  Future<String?> query(String endpoint, Map<String, String> params,
      {bool strict = false}) async {
    try {
      final res = await http.get(
          Uri.parse('$base/$endpoint').replace(queryParameters: params),
          headers: {
            'User-Agent': 'Resonance/1.0'
          }).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return null;
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      if (json is Map) return pick(json);
      if (json is! List) return null;
      var entries = json.whereType<Map>().toList();
      if (strict) {
        final wanted = _normalizeTitle(title);
        entries = entries.where((e) {
          final name = e['trackName'];
          return name is String &&
              _normalizeTitle(name) == wanted &&
              durationGap(e) <= 2;
        }).toList();
      }
      if (entries.isEmpty) return null;
      if (durationSeconds != null) {
        entries.sort((a, b) => durationGap(a).compareTo(durationGap(b)));
      }
      final synced = entries.where((e) {
        final s = e['syncedLyrics'];
        return s is String &&
            s.isNotEmpty &&
            (durationSeconds == null || durationGap(e) <= 5);
      });
      return pick(synced.isNotEmpty ? synced.first : entries.first);
    } catch (_) {
      return null;
    }
  }

  if (_knownArtist(artist)) {
    if (durationSeconds != null) {
      final exact = await query('get', {
        'track_name': title,
        'artist_name': artist!,
        'duration': '$durationSeconds',
      });
      if (exact != null) return exact;
    }
    final byArtist =
        await query('search', {'track_name': title, 'artist_name': artist!});
    if (byArtist != null) return byArtist;
  }
  if (durationSeconds == null) return null;
  return query('search', {'track_name': title}, strict: true);
}

String _normalizeTitle(String value) => value
    .toLowerCase()
    .replaceAll(RegExp(r'[\(\[].*?[\)\]]'), ' ')
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();
