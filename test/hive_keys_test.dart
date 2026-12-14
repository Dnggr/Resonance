import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:resonance/core/utils/hive_keys.dart';

void main() {
  test('safe keys are short, stable and distinct', () {
    final long = '/Music/${'音楽' * 200}.flac';
    expect(safeKey(long).length, 16);
    expect(safeKey(long), safeKey(long));
    expect(safeKey('/a.mp3'), isNot(safeKey('/b.mp3')));
  });

  test('raw path keys are recognised as legacy', () {
    expect(isLegacyPathKey('/storage/emulated/0/a.mp3'), isTrue);
    expect(isLegacyPathKey('/a.mp3|96|1700000'), isTrue);
    expect(isLegacyPathKey(safeKey('/a.mp3')), isFalse);
  });

  test('old raw-path cache entries are dropped, new ones kept', () async {
    final dir = await Directory.systemTemp.createTemp('wave');
    Hive.init(dir.path);
    final box = await Hive.openBox<dynamic>('waveforms');
    await box.put('/a.mp3|96|1', [1, 2]);
    await box.put(safeKey('/a.mp3|96|1'), [1, 2]);
    await dropLegacyPathKeys(box);
    expect(box.keys.toList(), [safeKey('/a.mp3|96|1')]);
    await Hive.close();
    await dir.delete(recursive: true);
  });
}
