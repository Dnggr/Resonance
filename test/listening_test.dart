import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:resonance/core/services/listening.dart';

void main() {
  group('playThreshold', () {
    test('caps at 30 seconds for long songs', () {
      expect(playThreshold(const Duration(minutes: 4)), const Duration(seconds: 30));
    });
    test('is half the length for short songs', () {
      expect(playThreshold(const Duration(seconds: 40)), const Duration(seconds: 20));
    });
    test('falls back to 30 seconds when the length is unknown', () {
      expect(playThreshold(Duration.zero), const Duration(seconds: 30));
    });
  });

  group('shouldResetCount', () {
    test('a jump back to the start (repeat-one loop) resets', () {
      expect(shouldResetCount(const Duration(seconds: 90), const Duration(seconds: 1)), isTrue);
    });
    test('normal small position jitter does not reset', () {
      expect(shouldResetCount(const Duration(seconds: 90), const Duration(seconds: 88)), isFalse);
    });
  });

  final stats = {
    '/a': const PlayStat(count: 2, lastMs: 300),
    '/b': const PlayStat(count: 5, lastMs: 100),
    '/c': const PlayStat(count: 5, lastMs: 200),
    '/gone': const PlayStat(count: 9, lastMs: 999),
  };
  final library = {'/a', '/b', '/c', '/new'};

  test('recentPaths orders by last play and drops songs no longer in the library', () {
    expect(recentPaths(stats, library), ['/a', '/c', '/b']);
  });

  test('mostPlayedPaths breaks ties by the more recent play', () {
    expect(mostPlayedPaths(stats, library), ['/c', '/b', '/a']);
  });

  test('recentPaths respects the limit', () {
    expect(recentPaths(stats, library, limit: 2), ['/a', '/c']);
  });

  test('rediscoverPaths keeps never-played and long-unplayed songs only', () {
    final now = DateTime(2026, 12, 14);
    final day = const Duration(days: 1).inMilliseconds;
    final s = {
      '/old': PlayStat(count: 3, lastMs: now.millisecondsSinceEpoch - 31 * day),
      '/fresh': PlayStat(count: 3, lastMs: now.millisecondsSinceEpoch - 2 * day),
    };
    final out = rediscoverPaths(s, ['/old', '/fresh', '/never'], now, Random(1));
    expect(out.toSet(), {'/old', '/never'});
  });

  test('rediscoverPaths respects the limit', () {
    final lib = [for (var i = 0; i < 40; i++) '/s$i'];
    expect(rediscoverPaths({}, lib, DateTime(2026), Random(1)).length, 25);
  });
}
