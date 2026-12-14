import 'package:get/get.dart';
import 'package:hive/hive.dart';
import '../models/song_metadata.dart';
import '../utils/hive_keys.dart';
import 'library_service.dart';

/// Display info for a song. Priority: your edits > file tags > file name.
class MetadataService extends GetxController {
  late Box<SongMetadata> _box;
  final RxInt revision = 0.obs;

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
      );
    }
    if (moved.isNotEmpty) await box.putAll(moved);
    await box.deleteAll(legacy);
  }

  SongMetadata? get(String filePath) {
    revision.value;
    return _box.get(safeKey(filePath));
  }

  TrackTags? tags(String filePath) {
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
      _clean(tags(filePath)?.title) ??
      fallbackName;

  String displayArtist(String filePath) =>
      _clean(get(filePath)?.customArtist) ??
      _clean(tags(filePath)?.artist) ??
      'Unknown Artist';

  String displayAlbum(String filePath) =>
      _clean(get(filePath)?.customAlbum) ??
      _clean(tags(filePath)?.album) ??
      'Unknown Album';

  String displayGenre(String filePath) =>
      _clean(tags(filePath)?.genre) ?? 'Unknown Genre';

  /// Your own picked art only. Embedded art comes from [LibraryService.artwork].
  String? artImagePath(String filePath) => get(filePath)?.artImagePath;
}
