import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:resonance/core/models/song_metadata.dart';
import 'package:resonance/core/services/metadata_service.dart';

void main() {
  late Directory dir;
  setUpAll(() => Hive.registerAdapter(SongMetadataAdapter()));
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('meta');
    Hive.init(dir.path);
  });
  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('edits saved under old raw-path keys are still found after upgrade', () async {
    final box = await Hive.openBox<SongMetadata>('song_metadata');
    await box.put('/Music/a.mp3',
        SongMetadata(filePath: '/Music/a.mp3', customTitle: 'Mine'));
    await MetadataService.migrateLegacyKeys(box);
    final svc = MetadataService()..onInit();
    expect(svc.get('/Music/a.mp3')?.customTitle, 'Mine');
    expect(box.keys.any((k) => k.toString().startsWith('/')), isFalse);
  });

  test('edits for very long non-ASCII paths survive a reopen', () async {
    await Hive.openBox<SongMetadata>('song_metadata');
    final path = '/Music/${'音楽フォルダ' * 30}/song.flac';
    await (MetadataService()..onInit())
        .save(SongMetadata(filePath: path, customTitle: 'Long'));
    await Hive.close();
    await Hive.openBox<SongMetadata>('song_metadata');
    expect((MetadataService()..onInit()).get(path)?.customTitle, 'Long');
  });

  test('a half-finished migration (both keys present) keeps the newer edit', () async {
    final box = await Hive.openBox<SongMetadata>('song_metadata');
    await MetadataService.migrateLegacyKeys(box);
    await (MetadataService()..onInit())
        .save(SongMetadata(filePath: '/Music/a.mp3', customTitle: 'New'));
    await box.put('/Music/a.mp3',
        SongMetadata(filePath: '/Music/a.mp3', customTitle: 'Old'));
    await MetadataService.migrateLegacyKeys(box);
    expect((MetadataService()..onInit()).get('/Music/a.mp3')?.customTitle, 'New');
    expect(box.length, 1);
  });
}

