import 'package:get/get.dart';
import 'package:hive/hive.dart';
import '../models/song_metadata.dart';
import '../utils/audio_files.dart';
import '../utils/hive_keys.dart';
import '../utils/song_names.dart';
import 'library_service.dart';

/// Display info for a song. Priority: your edits > auto-fix (found online)
/// > file tags > tidied file name.
class MetadataService extends GetxController {
  late Box<SongMetadata> _box;
  final RxInt revision = 0.obs;

  /// Overrides where file tags come from (tests).
  final TrackTags? Function(String path)? tagLookup;
  MetadataService({this.tagLookup});

  Box<dynamic>? get _autoBox =>
      Hive.isBoxOpen('auto_info') ? Hive.box<dynamic>('auto_info') : null;

  /// The applied auto-fix for [filePath], if any.
  Map? auto(String filePath) {
    revision.value;
    final v = _autoBox?.get(_key(filePath));
    return v is Map && v['state'] == 'applied' ? v : null;
  }

  String? _autoField(String filePath, String field) {
    final v = auto(filePath)?[field];
    return v is String ? _clean(v) : null;
  }

  final Map<String, TidyName> _tidyCache = {};
  TidyName _tidy(String raw) => _tidyCache.putIfAbsent(raw, () => tidyName(raw));
  final Map<String, bool> _messyCache = {};
  bool _needsTidy(String title, String artist) => _messyCache.putIfAbsent(
      '$title\u0000$artist', () => tagTitleNeedsTidy(title, artist));

  /// Title tag, or the file name when there's no title tag.
  String _rawName(String filePath) =>
      _clean(tags(filePath)?.title) ?? stripAudioExt(filePath.split('/').last);

  /// Tags we can trust as-is: artist and title set, and the title isn't a
  /// video name copied into the tag (see [tagTitleNeedsTidy]).
  bool _tagsClean(String filePath) {
    final t = tags(filePath);
    final artist = _clean(t?.artist), title = _clean(t?.title);
    return artist != null && title != null && !_needsTidy(title, artist);
  }

  LibraryService? get _lib =>
      Get.isRegistered<LibraryService>() ? Get.find<LibraryService>() : null;

  @override
  void onInit() {
    super.onInit();
    _box = Hive.box<SongMetadata>('song_metadata');
  }

  /// Moves records saved under raw-path keys to [safeKey] keys. Run once at
  /// startup, before the service is used. Writes before deleting, so a crash
  /// midway leaves both copies and the next run finishes the job; a record
  /// already under the new key is newer and wins.
  static Future<void> migrateLegacyKeys(Box<SongMetadata> box) async {
    final legacy = box.keys.where(isLegacyPathKey).cast<String>().toList();
    if (legacy.isEmpty) return;
    final moved = <String, SongMetadata>{};
    for (final key in legacy) {
      final old = box.get(key);
      final target = safeKey(key);
      if (old == null || box.containsKey(target)) continue;
      moved[target] = SongMetadata(
        filePath: key,
        customTitle: old.customTitle,
        customArtist: old.customArtist,
        customAlbum: old.customAlbum,
        artImagePath: old.artImagePath,
        genre: old.genre,
      );
    }
    if (moved.isNotEmpty) await box.putAll(moved);
    await box.deleteAll(legacy);
  }

  /// Hashing a path is cheap but sorting does it thousands of times.
  final Map<String, String> _keys = {};
  String _key(String filePath) => _keys.putIfAbsent(filePath, () => safeKey(filePath));

  SongMetadata? get(String filePath) {
    revision.value;
    return _box.get(_key(filePath));
  }

  TrackTags? tags(String filePath) {
    final override = tagLookup;
    if (override != null) return override(filePath);
    final lib = _lib;
    if (lib == null) return null;
    lib.revision.value;
    return lib.tags(filePath);
  }

  Future<void> save(SongMetadata meta) async {
    await _box.put(safeKey(meta.filePath), meta);
    revision.value++;
  }

  Future<void> delete(String filePath) async {
    await _box.delete(safeKey(filePath));
    revision.value++;
  }

  String? _clean(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  String displayTitle(String filePath, String fallbackName) =>
      _clean(get(filePath)?.customTitle) ??
      _autoField(filePath, 'title') ??
      (_tagsClean(filePath)
          ? tags(filePath)!.title!.trim()
          : _tidy(_clean(tags(filePath)?.title) ?? fallbackName).title);

  String displayArtist(String filePath) =>
      _clean(get(filePath)?.customArtist) ??
      _autoField(filePath, 'artist') ??
      _clean(tags(filePath)?.artist) ??
      _tidy(_rawName(filePath)).artist ??
      'Unknown Artist';

  String displayAlbum(String filePath) =>
      _clean(get(filePath)?.customAlbum) ??
      _autoField(filePath, 'album') ??
      _clean(tags(filePath)?.album) ??
      'Unknown Album';

  String displayGenre(String filePath) =>
      _clean(get(filePath)?.genre) ??
      _autoField(filePath, 'genre') ??
      _clean(tags(filePath)?.genre) ??
      'Unknown Genre';

  /// Your own picked art, else art found by the auto-fix. Embedded art comes
  /// from [LibraryService.artwork].
  String? artImagePath(String filePath) =>
      _clean(get(filePath)?.artImagePath) ?? _autoField(filePath, 'art');
}
