import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:resonance/core/models/song_metadata.dart';
import 'package:resonance/core/services/library_service.dart';
import 'package:resonance/core/services/metadata_service.dart';
import 'package:resonance/core/utils/hive_keys.dart';

/// The adapter as it was before the genre field (5 fields).
class _OldAdapter extends TypeAdapter<SongMetadata> {
  @override
  final int typeId = 2;
  @override
  SongMetadata read(BinaryReader reader) => throw UnimplementedError();
  @override
  void write(BinaryWriter writer, SongMetadata obj) {
    writer
      ..writeByte(5)
      ..writeByte(0)
      ..write(obj.filePath)
      ..writeByte(1)
      ..write(obj.customTitle)
      ..writeByte(2)
      ..write(obj.customArtist)
      ..writeByte(3)
      ..write(obj.customAlbum)
      ..writeByte(4)
      ..write(obj.artImagePath);
  }
}

void main() {
  late Directory dir;
  final tags = <String, TrackTags>{};
  MetadataService svc() =>
      MetadataService(tagLookup: (p) => tags[p])..onInit();

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('display');
    Hive.init(dir.path);
    Hive.registerAdapter(SongMetadataAdapter(), override: true);
    await Hive.openBox<SongMetadata>('song_metadata');
    await Hive.openBox<dynamic>('auto_info');
    tags.clear();
  });
  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  const messy = '/Music/Creed - One Last Breath (Official HD Music Video).m4a';

  test('an untagged messy file name is tidied', () {
    final s = svc();
    expect(s.displayTitle(messy, 'Creed - One Last Breath (Official HD Music Video)'),
        'One Last Breath');
    expect(s.displayArtist(messy), 'Creed');
  });

  test('a properly tagged song is shown as tagged', () {
    const p = '/Music/track01.flac';
    tags[p] = const TrackTags(title: 'Daylight', artist: 'David Kushner', genre: 'Pop');
    final s = svc();
    expect(s.displayTitle(p, 'track01'), 'Daylight');
    expect(s.displayArtist(p), 'David Kushner');
    expect(s.displayGenre(p), 'Pop');
  });

  test('a video title written into the tag is tidied too', () {
    const p = '/Music/x.m4a';
    tags[p] = const TrackTags(title: 'Creed - One Last Breath (Official Video)');
    final s = svc();
    expect(s.displayTitle(p, 'x'), 'One Last Breath');
    expect(s.displayArtist(p), 'Creed');
  });

  test('an applied auto-fix beats file tags, a review one does not', () async {
    const p = '/Music/a.mp3';
    tags[p] = const TrackTags(title: 'a', artist: 'b');
    final box = Hive.box<dynamic>('auto_info');
    await box.put(safeKey(p), {
      'p': p, 'title': 'Real', 'artist': 'Band', 'album': 'LP',
      'genre': 'Rock', 'art': '/art.jpg', 'state': 'applied',
    });
    final s = svc();
    expect(s.displayTitle(p, 'a'), 'Real');
    expect(s.displayArtist(p), 'Band');
    expect(s.displayAlbum(p), 'LP');
    expect(s.displayGenre(p), 'Rock');
    expect(s.artImagePath(p), '/art.jpg');
    await box.put(safeKey(p), {'p': p, 'title': 'Real', 'state': 'review'});
    s.revision.value++;
    expect(s.displayTitle(p, 'a'), 'a');
  });

  test('your own edits beat the auto-fix', () async {
    const p = '/Music/a.mp3';
    await Hive.box<dynamic>('auto_info').put(safeKey(p),
        {'p': p, 'title': 'Auto', 'genre': 'Rock', 'art': '/auto.jpg', 'state': 'applied'});
    final s = svc();
    await s.save(SongMetadata(
        filePath: p, customTitle: 'Mine', genre: 'Jazz', artImagePath: '/mine.jpg'));
    expect(s.displayTitle(p, 'a'), 'Mine');
    expect(s.displayGenre(p), 'Jazz');
    expect(s.artImagePath(p), '/mine.jpg');
  });

  test('records saved before the genre field still load', () async {
    final box = Hive.box<SongMetadata>('song_metadata');
    Hive.registerAdapter(_OldAdapter(), override: true);
    await box.put(safeKey('/a.mp3'), SongMetadata(filePath: '/a.mp3', customTitle: 'Old'));
    await Hive.close();
    Hive.registerAdapter(SongMetadataAdapter(), override: true);
    await Hive.openBox<SongMetadata>('song_metadata');
    final m = svc().get('/a.mp3');
    expect(m?.customTitle, 'Old');
    expect(m?.genre, isNull);
  });

  test('a tagged title with " - " in it is shown as tagged', () {
    const p = '/Music/queen.flac';
    tags[p] = const TrackTags(title: 'Bohemian Rhapsody - Remastered 2011', artist: 'Queen');
    final s = svc();
    expect(s.displayTitle(p, 'queen'), 'Bohemian Rhapsody - Remastered 2011');
    expect(s.displayArtist(p), 'Queen');
  });
}

