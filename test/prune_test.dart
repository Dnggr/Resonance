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

  test('forgets deleted files but keeps ones on a missing (unmounted) folder', () async {
    await svc.pruneMissing({kept});
    expect(svc.favorites, {kept, unmounted});
    expect(svc.stats.keys.toSet(), {kept, unmounted});
  });

  test('a song that is hidden but still on disk is kept', () async {
    await svc.pruneMissing({'${dir.path}/music/other.mp3'});
    expect(svc.favorites.contains(kept), isTrue);
  });

  test('an empty scan (no permission yet) prunes nothing', () async {
    await svc.pruneMissing({});
    expect(svc.favorites.length, 3);
    expect(svc.stats.length, 3);
  });
}
