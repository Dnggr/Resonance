import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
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

  group('PlayCounter', () {
    const four = Duration(minutes: 4);
    test('reports a song once when it passes the threshold', () {
      final c = PlayCounter();
      expect(c.onPosition('/a', const Duration(seconds: 10), four), isNull);
      expect(c.onPosition('/a', const Duration(seconds: 31), four), '/a');
      expect(c.onPosition('/a', const Duration(seconds: 60), four), isNull);
    });
    test('a repeat-one loop counts the song again', () {
      final c = PlayCounter();
      c.onPosition('/a', const Duration(seconds: 200), four);
      expect(c.onPosition('/a', const Duration(seconds: 1), four), isNull);
      expect(c.onPosition('/a', const Duration(seconds: 31), four), '/a');
    });
    test('a new song after reset is counted', () {
      final c = PlayCounter();
      c.onPosition('/a', const Duration(seconds: 40), four);
      c.reset();
      expect(c.onPosition('/b', const Duration(seconds: 40), four), '/b');
    });
    test('replaying the same song from a new queue counts again after reset', () {
      final c = PlayCounter();
      c.onPosition('/a', const Duration(seconds: 40), four);
      c.reset();
      expect(c.onPosition('/a', const Duration(seconds: 40), four), '/a');
    });
    test('a song resumed from a saved session is not counted again', () {
      final c = PlayCounter();
      c.reset(resumed: '/a');
      expect(c.onPosition('/a', const Duration(seconds: 120), four), isNull);
    });
  });

  group('smartPaths', () {
    final lib = ['/a', '/b', '/c'];
    final now = DateTime(2026, 12, 14, 9);
    test('favorites follow library order and skip missing songs', () {
      expect(smartPaths(SmartList.favorites, {}, {'/c', '/a', '/gone'}, lib, now),
          ['/a', '/c']);
    });
    test('rediscover stays the same through one day', () {
      final big = [for (var i = 0; i < 60; i++) '/s$i'];
      final morning = smartPaths(SmartList.rediscover, {}, {}, big, now);
      final evening = smartPaths(
          SmartList.rediscover, {}, {}, big, DateTime(2026, 12, 14, 22));
      expect(evening, morning);
    });
    test('most played uses play counts', () {
      final stats = {
        '/a': const PlayStat(count: 1, lastMs: 5),
        '/b': const PlayStat(count: 4, lastMs: 1),
      };
      expect(smartPaths(SmartList.mostPlayed, stats, {}, lib, now), ['/b', '/a']);
    });
  });

  group('review fixes', () {
    const four = Duration(minutes: 4);

    test('seeking back past the threshold does not count the song again', () {
      final c = PlayCounter();
      expect(c.onPosition('/a', const Duration(seconds: 31), four), '/a');
      c.onPosition('/a', const Duration(seconds: 60), four);
      expect(c.onPosition('/a', const Duration(seconds: 45), four), isNull);
    });

    test('a resume from the start is not treated as already counted', () {
      expect(resumedPath('/a', Duration.zero, four), isNull);
      expect(resumedPath('/a', const Duration(seconds: 5), four), isNull);
      expect(resumedPath('/a', const Duration(seconds: 90), four), '/a');
      expect(resumedPath('/a', null, four), isNull);
    });

    test('rediscover keeps its order when one song gets played', () {
      final now = DateTime(2026, 12, 14);
      final lib = [for (var i = 0; i < 60; i++) '/s$i'];
      final before = smartPaths(SmartList.rediscover, {}, {}, lib, now);
      final played = before.first;
      final after = smartPaths(SmartList.rediscover,
          {played: PlayStat(count: 1, lastMs: now.millisecondsSinceEpoch)}, {}, lib, now);
      expect(after.take(10).toList(), before.skip(1).take(10).toList());
    });

    test('plays for very long non-ASCII paths survive a reopen', () async {
      final dir = await Directory.systemTemp.createTemp('plays');
      Hive.init(dir.path);
      await Hive.openBox<dynamic>('plays');
      final path = '/storage/emulated/0/Music/${'音楽フォルダ' * 30}/song.flac';
      ListeningService().recordPlay(path);
      await Hive.close();
      await Hive.openBox<dynamic>('plays');
      final stats = ListeningService().stats;
      expect(stats[path]?.count, 1);
      await Hive.close();
      await dir.delete(recursive: true);
    });
  });

  group('short clips', () {
    test('a 3-second clip on repeat counts each loop', () {
      const clip = Duration(seconds: 3);
      final c = PlayCounter();
      expect(c.onPosition('/c', const Duration(milliseconds: 1600), clip), '/c');
      c.onPosition('/c', const Duration(milliseconds: 2900), clip);
      c.onPosition('/c', const Duration(milliseconds: 100), clip);
      expect(c.onPosition('/c', const Duration(milliseconds: 1600), clip), '/c');
    });

    test('rewinding to just below the threshold does not count again', () {
      final c = PlayCounter();
      const four = Duration(minutes: 4);
      expect(c.onPosition('/a', const Duration(seconds: 31), four), '/a');
      c.onPosition('/a', const Duration(seconds: 35), four);
      c.onPosition('/a', const Duration(seconds: 25), four);
      expect(c.onPosition('/a', const Duration(seconds: 31), four), isNull);
    });
  });

  test('position jitter on a tiny clip does not count it twice', () {
    const clip = Duration(seconds: 3);
    final c = PlayCounter();
    expect(c.onPosition('/c', const Duration(milliseconds: 1550), clip), '/c');
    c.onPosition('/c', const Duration(milliseconds: 1450), clip);
    expect(c.onPosition('/c', const Duration(milliseconds: 1600), clip), isNull);
  });
}

