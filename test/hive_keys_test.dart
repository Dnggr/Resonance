import 'package:flutter_test/flutter_test.dart';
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
}
