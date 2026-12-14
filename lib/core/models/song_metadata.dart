import 'package:hive/hive.dart';

part 'song_metadata.g.dart';

@HiveType(typeId: 2)
class SongMetadata extends HiveObject {
  @HiveField(0)
  String filePath;

  @HiveField(1)
  String? customTitle;

  @HiveField(2)
  String? customArtist;

  @HiveField(3)
  String? customAlbum;

  @HiveField(4)
  String? artImagePath;

  @HiveField(5)
  String? genre;

  SongMetadata({
    required this.filePath,
    this.customTitle,
    this.customArtist,
    this.customAlbum,
    this.artImagePath,
    this.genre,
  });
}
