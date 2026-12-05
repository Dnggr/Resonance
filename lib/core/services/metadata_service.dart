import 'package:get/get.dart';
import 'package:hive/hive.dart';
import '../models/song_metadata.dart';

class MetadataService extends GetxController {
  late Box<SongMetadata> _box;
  final RxInt revision = 0.obs;

  @override
  void onInit() {
    super.onInit();
    _box = Hive.box<SongMetadata>('song_metadata');
  }

  SongMetadata? get(String filePath) {
    revision.value;
    return _box.get(filePath);
  }

  Future<void> save(SongMetadata meta) async {
    await _box.put(meta.filePath, meta);
    revision.value++;
  }

  Future<void> delete(String filePath) async {
    await _box.delete(filePath);
    revision.value++;
  }

  String? _clean(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  String displayTitle(String filePath, String fallbackName) =>
      _clean(get(filePath)?.customTitle) ?? fallbackName;

  String displayArtist(String filePath) =>
      _clean(get(filePath)?.customArtist) ?? 'Unknown Artist';

  String displayAlbum(String filePath) =>
      _clean(get(filePath)?.customAlbum) ?? 'Unknown Album';

  String? artImagePath(String filePath) => get(filePath)?.artImagePath;
}
