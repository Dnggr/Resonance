import 'dart:typed_data';

import 'package:hive/hive.dart';
import '../utils/hive_keys.dart';

/// Waveform peaks on disk: one entry per song and resolution, tagged with
/// the file's modified time so an edited file replaces its entry.
class WaveformCache {
  final Box<dynamic> box;
  WaveformCache(this.box);

  String _key(String path, int buckets) => safeKey('$path|$buckets');

  List<int>? get(String path, int buckets, int modified) {
    final v = box.get(_key(path, buckets));
    if (v case {'b': _, 'm': final int m, 'w': final List w} when m == modified) {
      return w.whereType<int>().toList();
    }
    return null;
  }

  /// [peaks] are 0..100, stored one byte each (Hive keeps a plain int list
  /// at 8 bytes a value).
  Future<void> put(String path, int buckets, int modified, List<int> peaks) =>
      box.put(_key(path, buckets), {
        'p': path,
        'b': buckets,
        'm': modified,
        'w': Uint8List.fromList([for (final v in peaks) v.clamp(0, 255)]),
      });

  /// Drops entries for songs not in [library] and entries in older formats.
  /// It's a cache, so anything dropped is rebuilt on demand. An empty
  /// [library] (no permission yet) drops nothing.
  Future<void> dropExcept(Set<String> library) async {
    if (library.isEmpty) return;
    final stale = box.keys
        .where((key) => switch (box.get(key)) {
              {'p': final String p, 'b': _} => !library.contains(p),
              _ => true,
            })
        .toList();
    if (stale.isNotEmpty) await box.deleteAll(stale);
  }
}
