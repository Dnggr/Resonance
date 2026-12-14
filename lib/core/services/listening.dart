import 'dart:io';
import 'dart:math';

import 'package:get/get.dart';
import 'package:hive/hive.dart';
import '../utils/hive_keys.dart';

/// How often a song was played and when it was last played.
class PlayStat {
  final int count;
  final int lastMs;
  const PlayStat({required this.count, required this.lastMs});
}

/// A play counts once the song has run for 30 s, or half of it if shorter.
Duration playThreshold(Duration total) {
  const cap = Duration(seconds: 30);
  if (total <= Duration.zero) return cap;
  final half = total ~/ 2;
  return half < cap ? half : cap;
}

/// Playback went back to the very start (a repeat-one loop or a restart),
/// so the next listen counts again. Works for clips of any length.
bool shouldResetCount(Duration previous, Duration now) =>
    now <= const Duration(seconds: 2) &&
    previous - now > const Duration(milliseconds: 500);

/// Decides when the song that is playing has earned a play.
class PlayCounter {
  String? _counted;
  Duration _last = Duration.zero;

  /// Call when a new song starts. Pass [resumed] when it picks up mid-song
  /// from a saved session, so the restore itself isn't counted as a play.
  void reset({String? resumed}) {
    _counted = resumed;
    _last = Duration.zero;
  }

  /// Returns [path] the first time it crosses the play threshold.
  String? onPosition(String path, Duration pos, Duration total) {
    // Only a jump back to before the threshold (a loop or a restart) re-arms;
    // rewinding a few seconds mid-song is still the same listen.
    if (shouldResetCount(_last, pos) && pos < playThreshold(total)) {
      _counted = null;
    }
    _last = pos;
    if (_counted == path || pos < playThreshold(total)) return null;
    _counted = path;
    return path;
  }
}

/// The song to treat as already counted when playback resumes at [startAt]:
/// only if the earlier session had played it past the threshold.
String? resumedPath(String path, Duration? startAt, Duration total) =>
    startAt != null && startAt >= playThreshold(total) ? path : null;

List<String> _ranked(Map<String, PlayStat> stats, Set<String> library,
    int Function(PlayStat a, PlayStat b) cmp, int limit) {
  final entries = stats.entries.where((e) => library.contains(e.key)).toList()
    ..sort((a, b) => cmp(a.value, b.value));
  return entries.take(limit).map((e) => e.key).toList();
}

List<String> recentPaths(Map<String, PlayStat> stats, Set<String> library,
        {int limit = 20}) =>
    _ranked(stats, library, (a, b) => b.lastMs.compareTo(a.lastMs), limit);

List<String> mostPlayedPaths(Map<String, PlayStat> stats, Set<String> library,
        {int limit = 20}) =>
    _ranked(stats, library, (a, b) {
      final c = b.count.compareTo(a.count);
      return c != 0 ? c : b.lastMs.compareTo(a.lastMs);
    }, limit);

/// Songs never played, or not played for 30+ days, in random order.
List<String> rediscoverPaths(Map<String, PlayStat> stats,
    Iterable<String> library, DateTime now, Random rng,
    {int limit = 25}) {
  final cutoff =
      now.subtract(const Duration(days: 30)).millisecondsSinceEpoch;
  // Shuffle first, then filter: playing one pick drops it without
  // reordering the rest.
  final order = library.toList()..shuffle(rng);
  return order
      .where((p) {
        final s = stats[p];
        return s == null || s.lastMs <= cutoff;
      })
      .take(limit)
      .toList();
}

/// The automatic lists on the For You tab.
enum SmartList { favorites, recent, mostPlayed, rediscover }

extension SmartListLabel on SmartList {
  String get label => switch (this) {
        SmartList.favorites => 'Favorites',
        SmartList.recent => 'Recently played',
        SmartList.mostPlayed => 'Most played',
        SmartList.rediscover => 'Rediscover',
      };
}

/// Paths for [kind], limited to songs still in [library] (in library order
/// for favorites). Rediscover is shuffled with a per-day seed so it doesn't
/// reshuffle while you browse.
List<String> smartPaths(SmartList kind, Map<String, PlayStat> stats,
    Set<String> favorites, List<String> library, DateTime now,
    {Set<String>? librarySet}) {
  final inLibrary = librarySet ?? library.toSet();
  return switch (kind) {
    SmartList.favorites => library.where(favorites.contains).toList(),
    SmartList.recent => recentPaths(stats, inLibrary),
    SmartList.mostPlayed => mostPlayedPaths(stats, inLibrary),
    SmartList.rediscover => rediscoverPaths(stats, library, now,
        Random(DateTime(now.year, now.month, now.day).millisecondsSinceEpoch ~/
            Duration.millisecondsPerDay)),
  };
}

/// Favorites and play history, kept in Hive.
class ListeningService extends GetxService {
  final RxSet<String> favorites = <String>{}.obs;

  /// Bumped on every recorded play so lists built from [stats] rebuild.
  final RxInt revision = 0.obs;

  Box<dynamic>? get _plays =>
      Hive.isBoxOpen('plays') ? Hive.box<dynamic>('plays') : null;
  Box<dynamic>? get _settings =>
      Hive.isBoxOpen('settings') ? Hive.box<dynamic>('settings') : null;

  @override
  void onInit() {
    super.onInit();
    final saved = _settings?.get('library.favorites');
    if (saved is List) favorites.addAll(saved.whereType<String>());
  }

  bool isFavorite(String path) => favorites.contains(path);

  /// Returns the new state.
  bool toggleFavorite(String path) {
    final on = !favorites.contains(path);
    on ? favorites.add(path) : favorites.remove(path);
    _settings?.put('library.favorites', favorites.toList());
    return on;
  }

  void recordPlay(String path) {
    final box = _plays;
    if (box == null) return;
    final key = safeKey(path);
    final old = box.get(key);
    final count = old is Map ? (old['c'] as int? ?? 0) : 0;
    box.put(key, {
      'p': path,
      'c': count + 1,
      'l': DateTime.now().millisecondsSinceEpoch,
    });
    revision.value++;
  }

  /// Forgets favorites and plays for files that were deleted. [library] is
  /// the latest scan. A path counts as missing only if the scan missed it,
  /// the file is gone and its folder still exists (an unmounted SD card is
  /// left alone). It is forgotten only after being missing in 3 scans spread
  /// over 7+ days, so a brief glitch (a permission hiccup, a tag editor
  /// rewriting the file) never costs data. An empty scan does nothing.
  Future<void> pruneMissing(Set<String> library, {DateTime? now}) async {
    if (library.isEmpty) return;
    final at = (now ?? DateTime.now()).millisecondsSinceEpoch;
    bool gone(String path) {
      if (library.contains(path) || File(path).existsSync()) return false;
      return File(path).parent.existsSync();
    }

    final box = _plays;
    final playKeys = <String, Object>{};
    if (box != null) {
      for (final key in box.keys) {
        if (box.get(key) case {'p': final String path}) playKeys[path] = key;
      }
    }
    final saved = _settings?.get('prune.strikes');
    final strikes = <String, List<int>>{
      if (saved is Map)
        for (final e in saved.entries)
          if (e.key is String && e.value is List)
            e.key as String: (e.value as List).whereType<int>().toList(),
    };
    final next = <String, List<int>>{};
    final forget = <String>[];
    for (final path in {...favorites, ...playKeys.keys}) {
      if (!gone(path)) continue;
      final old = strikes[path];
      final first = old != null && old.length == 2 ? old[0] : at;
      final count = (old != null && old.length == 2 ? old[1] : 0) + 1;
      if (count >= 3 && at - first >= const Duration(days: 7).inMilliseconds) {
        forget.add(path);
      } else {
        next[path] = [first, count];
      }
    }
    await _settings?.put('prune.strikes', next);
    if (forget.isEmpty) return;
    final staleFavs = forget.where(favorites.contains).toList();
    if (staleFavs.isNotEmpty) {
      favorites.removeAll(staleFavs);
      await _settings?.put('library.favorites', favorites.toList());
    }
    final staleKeys = [
      for (final p in forget)
        if (playKeys[p] case final Object k) k
    ];
    if (box != null && staleKeys.isNotEmpty) {
      await box.deleteAll(staleKeys);
      revision.value++;
    }
  }

  Map<String, PlayStat>? _statsCache;
  int _statsRevision = -1;

  Map<String, PlayStat> get stats {
    final rev = revision.value;
    final cached = _statsCache;
    if (cached != null && rev == _statsRevision) return cached;
    final box = _plays;
    if (box == null) return const {};
    final out = <String, PlayStat>{};
    for (final key in box.keys) {
      final v = box.get(key);
      final path = v is Map ? v['p'] : null;
      if (path is String) {
        out[path] = PlayStat(count: v['c'] as int? ?? 0, lastMs: v['l'] as int? ?? 0);
      }
    }
    _statsRevision = rev;
    return _statsCache = out;
  }
}
