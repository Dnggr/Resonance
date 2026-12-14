import 'dart:async';
import 'dart:io';

import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../utils/hive_keys.dart';
import '../utils/song_names.dart';
import 'itunes.dart';
import 'library_service.dart';
import 'metadata_service.dart';

typedef Searcher = Future<List<InfoMatch>> Function(String term);
typedef ArtSaver = Future<String?> Function(String url, String fileName);
typedef HasArt = Future<bool> Function(String path);
typedef SongRef = ({String path, String name});

/// Finds artwork, title, artist, album and genre online for songs with messy
/// names, one lookup at a time. Results live in the `auto_info` box:
/// `{p, title, artist, album, genre, art, artUrl, state}` where state is
/// `applied`, `review`, `none` (no match) or `skipped`.
class AutoInfoService extends GetxService {
  final Searcher _search;
  final ArtSaver _saveArt;
  final HasArt _hasEmbeddedArt;
  final Duration spacing;

  AutoInfoService({
    Searcher? searcher,
    ArtSaver? artSaver,
    HasArt? hasEmbeddedArt,
    this.spacing = const Duration(seconds: 3),
  })  : _search = searcher ?? ((term) => searchItunes(term)),
        _saveArt = artSaver ?? _downloadArt,
        _hasEmbeddedArt = hasEmbeddedArt ?? _libraryHasArt;

  final RxBool running = false.obs;
  final RxInt done = 0.obs;
  final RxInt total = 0.obs;
  final RxString message = ''.obs;
  final RxList<String> reviewPaths = <String>[].obs;

  Box<dynamic>? get _box =>
      Hive.isBoxOpen('auto_info') ? Hive.box<dynamic>('auto_info') : null;
  MetadataService? get _meta =>
      Get.isRegistered<MetadataService>() ? Get.find<MetadataService>() : null;

  @override
  void onInit() {
    super.onInit();
    final box = _box;
    if (box == null) return;
    reviewPaths.assignAll([
      for (final v in box.values)
        if (v case {'state': 'review', 'p': final String p}) p
    ]);
  }

  Map? entry(String path) {
    final v = _box?.get(safeKey(path));
    return v is Map ? v : null;
  }

  void _changed() => _meta?.revision.value++;

  /// What we'd search for: the tidied title and artist.
  TidyName want(String path, String name) {
    final meta = _meta;
    if (meta == null) return tidyName(name);
    final artist = meta.displayArtist(path);
    return TidyName(meta.displayTitle(path, name),
        artist == 'Unknown Artist' ? null : artist);
  }

  /// Needs a lookup: no earlier result, not fixed by hand, and either no
  /// artist tag or a video-style name.
  bool needsLookup(String path, String name) {
    if (entry(path) != null) return false;
    final meta = _meta;
    final own = meta?.get(path);
    if (own?.customTitle != null && own?.customArtist != null) return false;
    final tags = meta?.tags(path);
    final raw = tags?.title ?? name;
    final artist = tags?.artist?.trim() ?? '';
    return artist.isEmpty || tagTitleNeedsTidy(raw, artist);
  }

  /// Bumped by every start and stop; a loop from an older run exits.
  int _run = 0;

  /// The latest run; a new run waits for a stopped one's last lookup.
  Future<void>? _active;

  void stop() {
    if (!running.value) return;
    _run++;
    running.value = false;
    message.value = 'Stopped at ${done.value} of ${total.value}';
  }

  /// Looks up every song in [songs] that [needsLookup]. Stops on the first
  /// network error; finished songs keep their results.
  Future<void> fixAll(List<SongRef> songs) async {
    if (running.value) return;
    final run = ++_run;
    bool live() => run == _run;
    running.value = true;
    message.value = '';
    final previous = _active;
    final finished = Completer<void>();
    _active = finished.future;
    try {
      if (previous != null) await previous;
      if (!live()) return;
      final todo = songs.where((s) => needsLookup(s.path, s.name)).toList();
      total.value = todo.length;
      done.value = 0;
      if (todo.isEmpty) {
        message.value = 'Nothing to fix';
        return;
      }
      for (final (i, s) in todo.indexed) {
        if (!live()) return;
        if (i > 0 && spacing > Duration.zero) await Future.delayed(spacing);
        if (!live()) return;
        // It may have been fixed by hand ("Find info online") meanwhile.
        if (needsLookup(s.path, s.name)) {
          try {
            await _lookupAndStore(s.path, s.name);
          } on LookupError catch (e) {
            if (live()) {
              message.value =
                  '${e.message}. Fixed ${done.value} of ${total.value}.';
            }
            return;
          }
        }
        if (live()) done.value++;
      }
      if (live()) message.value = 'Done: ${reviewPaths.length} to review';
    } catch (e) {
      if (live()) message.value = 'Something went wrong: $e';
    } finally {
      if (live()) running.value = false;
      finished.complete();
    }
  }

  /// Looks up songs that found no match before. Skipped ones stay skipped.
  Future<void> retryUnmatched(List<SongRef> songs) async {
    final box = _box;
    if (box == null) return;
    final none = [
      for (final k in box.keys)
        if (box.get(k) case {'state': 'none'}) k
    ];
    await box.deleteAll(none);
    await fixAll(songs);
  }

  Future<void> _lookupAndStore(String path, String name) async {
    final w = want(path, name);
    final term = [w.artist, w.title].whereType<String>().join(' ');
    final match = bestMatch(await _search(term), w);
    if (match == null) {
      await _box?.put(safeKey(path), {'p': path, 'state': 'none'});
      return;
    }
    if (isConfident(match, w)) {
      await applyMatch(path, match, artMustLoad: true);
    } else {
      await _box
          ?.put(safeKey(path), {..._fields(path, match), 'state': 'review'});
      if (!reviewPaths.contains(path)) reviewPaths.add(path);
    }
  }

  Map<String, Object?> _fields(String path, InfoMatch m) => {
        'p': path,
        'title': m.title,
        'artist': m.artist,
        'album': m.album,
        'genre': m.genre,
        'artUrl': m.artUrl,
      };

  /// Looks one song up and returns the best match without applying it.
  Future<InfoMatch?> lookupOne(String path, String name) async {
    final w = want(path, name);
    final term = [w.artist, w.title].whereType<String>().join(' ');
    return bestMatch(await _search(term), w);
  }

  /// Applies [m] to [path], saving its artwork unless the file has its own.
  /// With [artMustLoad] (background runs) a failed download throws
  /// [LookupError] and nothing is stored, so the song is tried again later.
  /// Each cover gets a new file name so no stale image is shown from cache.
  Future<void> applyMatch(String path, InfoMatch m,
      {bool artMustLoad = false}) async {
    String? art;
    final url = m.artUrl;
    if (url != null && !await _hasEmbeddedArt(path)) {
      try {
        art = await _saveArt(url,
            '${safeKey(path)}_${DateTime.now().microsecondsSinceEpoch}.jpg');
      } catch (_) {
        art = null;
      }
      if (art == null && artMustLoad) throw const LookupError('No connection');
    }
    final old = entry(path)?['art'];
    await _box?.put(
        safeKey(path), {..._fields(path, m), 'art': art, 'state': 'applied'});
    if (old is String && old != art) _deleteFile(old);
    reviewPaths.remove(path);
    _changed();
  }

  void _deleteFile(String path) {
    try {
      File(path).deleteSync();
    } catch (_) {}
  }

  /// Applies a suggestion waiting in the review list.
  Future<void> accept(String path) async {
    final e = entry(path);
    if (e == null) return;
    await applyMatch(
        path,
        InfoMatch(
          title: e['title'] as String,
          artist: e['artist'] as String,
          album: e['album'] as String?,
          genre: e['genre'] as String?,
          artUrl: e['artUrl'] as String?,
        ));
  }

  Future<void> skip(String path) async {
    await _box?.put(safeKey(path), {'p': path, 'state': 'skipped'});
    reviewPaths.remove(path);
  }

  Future<void> undo(String path) async {
    final art = entry(path)?['art'];
    if (art is String) _deleteFile(art);
    await _box?.delete(safeKey(path));
    reviewPaths.remove(path);
    _changed();
  }

  /// Undoes every applied fix. Skipped and no-match songs stay remembered.
  Future<void> undoAll() async {
    final box = _box;
    if (box == null) return;
    for (final v in box.values.toList()) {
      if (v case {'state': 'applied', 'p': final String p}) await undo(p);
    }
  }

  int get appliedCount =>
      _box?.values.where((v) => v is Map && v['state'] == 'applied').length ??
      0;
}

Future<String?> _downloadArt(String url, String fileName) async {
  final res =
      await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
  if (res.statusCode != 200 || res.bodyBytes.isEmpty) return null;
  final docs = await getApplicationDocumentsDirectory();
  final dir = Directory('${docs.path}/auto_art');
  await dir.create(recursive: true);
  final file = File('${dir.path}/$fileName');
  await file.writeAsBytes(res.bodyBytes, flush: true);
  return file.path;
}

Future<bool> _libraryHasArt(String path) async {
  if (!Get.isRegistered<LibraryService>()) return false;
  return await Get.find<LibraryService>().artwork(path) != null;
}
