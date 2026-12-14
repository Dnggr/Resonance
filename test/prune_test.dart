import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:resonance/core/services/listening.dart';

void main() {
  late Directory dir;
  late ListeningService svc;
  late String kept, deleted, unmounted;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('prune');
    Hive.init('${dir.path}/hive');
    await Hive.openBox<dynamic>('plays');
    await Hive.openBox<dynamic>('settings');
    await Directory('${dir.path}/music').create();
    kept = '${dir.path}/music/kept.mp3';
    deleted = '${dir.path}/music/deleted.mp3';
    unmounted = '${dir.path}/sdcard/away.mp3';
    await File(kept).writeAsString('x');
    svc = ListeningService()..onInit();
    for (final p in [kept, deleted, unmounted]) {
      svc.recordPlay(p);
      svc.toggleFavorite(p);
    }
  });

  tearDown(() async {
    await Hive.close();
    await dir.delete(recursive: true);
  });

  final day0 = DateTime(2026, 12, 1);
  DateTime later(int days) => day0.add(Duration(days: days));

  test('forgets a deleted file only after 3 scans over 7+ days', () async {
    await svc.pruneMissing({kept}, now: day0);
    await svc.pruneMissing({kept}, now: later(3));
    expect(svc.favorites.contains(deleted), isTrue, reason: 'too soon');
    await svc.pruneMissing({kept}, now: later(8));
    expect(svc.favorites, {kept, unmounted});
    expect(svc.stats.keys.toSet(), {kept, unmounted});
  });

  test('three quick scans in one day forget nothing', () async {
    for (var i = 0; i < 3; i++) {
      await svc.pruneMissing({kept}, now: day0.add(Duration(hours: i)));
    }
    expect(svc.favorites.length, 3);
  });

  test('a file that comes back clears its strikes', () async {
    await svc.pruneMissing({kept}, now: day0);
    await svc.pruneMissing({kept}, now: later(3));
    await svc.pruneMissing({kept, deleted}, now: later(4));
    await svc.pruneMissing({kept}, now: later(9));
    expect(svc.favorites.contains(deleted), isTrue);
  });

  test('a song that is hidden but still on disk is kept', () async {
    for (final d in [0, 4, 9]) {
      await svc.pruneMissing({'${dir.path}/music/other.mp3'}, now: later(d));
    }
    expect(svc.favorites.contains(kept), isTrue);
  });

  test('an empty scan (no permission yet) prunes nothing', () async {
    for (final d in [0, 4, 9]) {
      await svc.pruneMissing({}, now: later(d));
    }
    expect(svc.favorites.length, 3);
    expect(svc.stats.length, 3);
  });
}
