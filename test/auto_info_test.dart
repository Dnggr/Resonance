import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:resonance/core/models/song_metadata.dart';
import 'package:resonance/core/services/auto_info.dart';
import 'package:resonance/core/services/itunes.dart';
import 'package:resonance/core/services/library_service.dart';
import 'package:resonance/core/services/metadata_service.dart';

void main() {
  late Directory dir;
  late Map<String, List<InfoMatch>> catalogue;
  late List<String> searched;
  late Set<String> embeddedArt;
  final tags = <String, TrackTags>{};
  var failAfter = -1;

  AutoInfoService service() => AutoInfoService(
        searcher: (term) async {
          if (failAfter == 0) throw const LookupError('No connection');
          if (failAfter > 0) failAfter--;
          searched.add(term);
          return catalogue[term] ?? const [];
        },
        artSaver: (url, key) async {
          final f = File('${dir.path}/$key.jpg')..writeAsStringSync(url);
          return f.path;
        },
        hasEmbeddedArt: (path) async => embeddedArt.contains(path),
        spacing: Duration.zero,
      )..onInit();

  const creed = '/m/Creed - One Last Breath (Official Video).m4a';
  const stan = '/m/Cotton-Eye Stan.m4a';
  const tagged = '/m/track.flac';
  ({String path, String name}) song(String p) =>
      (path: p, name: p.split('/').last.replaceAll(RegExp(r'\.\w+$'), ''));

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('auto');
    Hive.init(dir.path);
    Hive.registerAdapter(SongMetadataAdapter(), override: true);
    await Hive.openBox<SongMetadata>('song_metadata');
    await Hive.openBox<dynamic>('auto_info');
    tags
      ..clear()
      ..[tagged] = const TrackTags(title: 'Daylight', artist: 'David Kushner');
    Get.put(MetadataService(tagLookup: (p) => tags[p]));
    catalogue = {
      'Creed One Last Breath': const [
        InfoMatch(
            title: 'One Last Breath',
            artist: 'Creed',
            album: 'Weathered',
            genre: 'Rock',
            artUrl: 'https://art/600x600.jpg'),
      ],
      'Cotton-Eye Stan': const [
        InfoMatch(title: 'Cotton Eye Joe', artist: 'Rednex', genre: 'Dance'),
      ],
    };
    searched = [];
    embeddedArt = {};
    failAfter = -1;
  });

  tearDown(() async {
    Get.reset();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  MetadataService meta() => Get.find<MetadataService>();

  test('a confident match is applied with artwork, album and genre', () async {
    await service().fixAll([song(creed)]);
    expect(meta().displayTitle(creed, 'x'), 'One Last Breath');
    expect(meta().displayAlbum(creed), 'Weathered');
    expect(meta().displayGenre(creed), 'Rock');
    expect(File(meta().artImagePath(creed)!).existsSync(), isTrue);
  });

  test('embedded artwork is kept; the rest is still filled in', () async {
    embeddedArt.add(creed);
    await service().fixAll([song(creed)]);
    expect(meta().artImagePath(creed), isNull);
    expect(meta().displayGenre(creed), 'Rock');
  });

  test('an unsure match waits for review and is not shown yet', () async {
    final s = service();
    await s.fixAll([song(stan)]);
    expect(s.reviewPaths, [stan]);
    expect(meta().displayTitle(stan, 'Cotton-Eye Stan'), 'Cotton-Eye Stan');
    await s.accept(stan);
    expect(meta().displayTitle(stan, 'Cotton-Eye Stan'), 'Cotton Eye Joe');
    expect(s.reviewPaths, isEmpty);
  });

  test('skipping a review keeps the song as it was and is not asked again', () async {
    final s = service();
    await s.fixAll([song(stan)]);
    await s.skip(stan);
    expect(s.reviewPaths, isEmpty);
    searched.clear();
    await s.fixAll([song(stan)]);
    await s.retryUnmatched([song(stan)]);
    expect(searched, isEmpty);
  });

  test('properly tagged songs are not looked up', () async {
    await service().fixAll([song(tagged)]);
    expect(searched, isEmpty);
  });

  test('no match is remembered, and retried only on request', () async {
    catalogue.clear();
    final s = service();
    await s.fixAll([song(creed)]);
    await s.fixAll([song(creed)]);
    expect(searched.length, 1);
    await s.retryUnmatched([song(creed)]);
    expect(searched.length, 2);
  });

  test('a network error stops the run and leaves later songs untouched', () async {
    failAfter = 1;
    final s = service();
    await s.fixAll([song(creed), song(stan)]);
    expect(s.running.value, isFalse);
    expect(s.message.value, contains('No connection'));
    expect(s.done.value, 1);
    failAfter = -1;
    searched.clear();
    await s.fixAll([song(creed), song(stan)]);
    expect(searched, ['Cotton-Eye Stan'], reason: 'stan was never marked as no-match');
  });

  test('undo removes the fix and its artwork', () async {
    final s = service();
    await s.fixAll([song(creed)]);
    final art = meta().artImagePath(creed)!;
    await s.undo(creed);
    expect(meta().displayGenre(creed), 'Unknown Genre');
    expect(File(art).existsSync(), isFalse);
  });

  test('songs you fixed by hand are not looked up', () async {
    await meta().save(SongMetadata(filePath: creed, customTitle: 'T', customArtist: 'A'));
    await service().fixAll([song(creed)]);
    expect(searched, isEmpty);
  });
}
