import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:resonance/core/services/waveform_cache.dart';

void main() {
  late Directory dir;
  late Box<dynamic> box;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wave');
    Hive.init(dir.path);
    box = await Hive.openBox<dynamic>('waveforms');
  });
  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test('a changed file replaces its entry instead of adding one', () async {
    final cache = WaveformCache(box);
    await cache.put('/a.mp3', 96, 1, [1, 2]);
    await cache.put('/a.mp3', 96, 2, [3, 4]);
    expect(box.length, 1);
    expect(cache.get('/a.mp3', 96, 2), [3, 4]);
  });

  test('an entry for an older version of the file is not used', () async {
    final cache = WaveformCache(box);
    await cache.put('/a.mp3', 96, 1, [1, 2]);
    expect(cache.get('/a.mp3', 96, 2), isNull);
  });

  test('entries for songs no longer in the library, and old-format ones, are dropped', () async {
    final cache = WaveformCache(box);
    await cache.put('/a.mp3', 96, 1, [1]);
    await cache.put('/gone.mp3', 96, 1, [2]);
    await box.put('0123456789abcdef', [9, 9]);
    await cache.dropExcept({'/a.mp3'});
    expect(box.length, 1);
    expect(cache.get('/a.mp3', 96, 1), [1]);
  });

  test('an empty library drops nothing', () async {
    final cache = WaveformCache(box);
    await cache.put('/a.mp3', 96, 1, [1]);
    await cache.dropExcept({});
    expect(box.length, 1);
  });
}
