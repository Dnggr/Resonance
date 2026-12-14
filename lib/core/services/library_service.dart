import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'pulse_math.dart' show envelopeRate;
import 'waveform_cache.dart';

const _channel = MethodChannel('com.resonance/library');

/// Tags as Android's media index reports them.
class TrackTags {
  final String? title;
  final String? artist;
  final String? album;
  final String? genre;
  final int durationMs;
  final int track;
  final int year;
  final int dateAdded;

  const TrackTags({
    this.title,
    this.artist,
    this.album,
    this.genre,
    this.durationMs = 0,
    this.track = 0,
    this.year = 0,
    this.dateAdded = 0,
  });

  static String? _s(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
  static int _i(Object? v) => v is int ? v : (v is num ? v.toInt() : 0);

  factory TrackTags.fromMap(Map<dynamic, dynamic> m) => TrackTags(
        title: _s(m['title']),
        artist: _s(m['artist']),
        album: _s(m['album']),
        genre: _s(m['genre']),
        durationMs: _i(m['durationMs']),
        track: _i(m['track']),
        year: _i(m['year']),
        dateAdded: _i(m['dateAdded']),
      );
}

/// Bridges MediaStore tags, embedded artwork and waveform peaks.
class LibraryService extends GetxService {
  final Map<String, TrackTags> _tags = {};
  final Map<String, Future<String?>> _art = {};
  final Map<String, Future<List<int>?>> _waves = {};
  final RxInt revision = 0.obs;

  bool get _android => !kIsWeb && Platform.isAndroid;

  WaveformCache? get waveCache => Hive.isBoxOpen('waveforms')
      ? WaveformCache(Hive.box<dynamic>('waveforms'))
      : null;

  TrackTags? tags(String path) => _tags[path];

  Future<void> refreshTags() async {
    if (!_android) return;
    try {
      final rows = await _channel.invokeListMethod<dynamic>('query');
      if (rows == null) return;
      _tags.clear();
      for (final row in rows) {
        if (row is! Map) continue;
        final path = row['path'];
        if (path is String) _tags[path] = TrackTags.fromMap(row);
      }
      revision.value++;
    } catch (e) {
      debugPrint('Tag query failed (non-fatal): $e');
    }
  }

  /// Cached path to the song's embedded cover, or null.
  Future<String?> artwork(String path, {int size = 512}) {
    if (!_android) return Future.value(null);
    return _art.putIfAbsent('$path|$size', () async {
      try {
        return await _channel
            .invokeMethod<String>('artwork', {'path': path, 'size': size});
      } catch (_) {
        return null;
      }
    });
  }

  /// 0..100 loudness per bucket; cached on disk.
  Future<List<int>?> waveform(String path, {int buckets = 96}) {
    return _waves.putIfAbsent(path, () async {
      final modified = _modified(path);
      final cached = waveCache?.get(path, buckets, modified);
      if (cached != null) return cached;
      if (!_android) return null;
      try {
        final raw = await _channel.invokeListMethod<dynamic>(
            'waveform', {'path': path, 'buckets': buckets});
        if (raw == null) return null;
        final peaks = raw.whereType<int>().toList();
        if (peaks.length == buckets) {
          await waveCache?.put(path, buckets, modified, peaks);
        }
        return peaks;
      } catch (_) {
        return null;
      }
    });
  }

  String? _envPath;
  Future<List<int>?>? _envJob;

  /// Loudness [envelopeRate] times a second over the whole song (0..100),
  /// for the visualizer when live capture isn't allowed. Cached on disk
  /// (resolution key -[envelopeRate]); only the current song stays in memory.
  /// Asking for another song makes Android drop a decode still waiting.
  Future<List<int>?> envelope(String path) {
    if (path == _envPath && _envJob != null) return _envJob!;
    _envPath = path;
    return _envJob = () async {
      final modified = _modified(path);
      final cached = waveCache?.get(path, -envelopeRate, modified);
      if (cached != null) return cached;
      if (!_android) return null;
      try {
        final raw = await _channel.invokeListMethod<dynamic>(
            'envelope', {'path': path, 'perSecond': envelopeRate});
        if (raw == null) return null;
        final env = raw.whereType<int>().toList();
        if (env.isNotEmpty) await waveCache?.put(path, -envelopeRate, modified, env);
        return env;
      } catch (_) {
        return null;
      } finally {
        if (_envPath == path) _envJob = null;
      }
    }();
  }

  int _modified(String path) {
    try {
      return File(path).lastModifiedSync().millisecondsSinceEpoch;
    } catch (_) {
      return 0;
    }
  }
}
