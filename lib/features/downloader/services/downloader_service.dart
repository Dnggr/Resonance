import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart';
import '../../../core/models/download_record.dart';
import '../../../core/models/song_metadata.dart';
import '../../../core/utils/audio_files.dart';
import '../../../core/utils/media_scanner.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/metadata_service.dart';
import '../../../core/services/notification_service.dart';
import '../../../lyrics/lyrics_store.dart';
import '../../player/controllers/player_controller.dart';
import '../../playlist/controllers/playlist_controller.dart';

enum DownloadFormat { m4a, opus }

enum DownloadStatus { queued, connecting, downloading, paused, done, error }

class DownloadTask {
  final String videoId;
  final String title;
  final String author;
  final String thumbnail;
  final DownloadFormat format;
  final int? durationSeconds;

  RxDouble progress = 0.0.obs;
  RxString statusLabel = 'Queued'.obs;
  RxString speed = ''.obs;
  Rx<DownloadStatus> status = DownloadStatus.queued.obs;
  String? filePath;
  String? errorMessage;
  String? savedAs;
  String? _partPath;
  int? _resumeTag;
  int? _resumeTotal;
  bool _pauseRequested = false;
  bool _cancelled = false;
  bool _running = false;

  DownloadTask({
    required this.videoId,
    required this.title,
    required this.author,
    required this.thumbnail,
    required this.format,
    this.durationSeconds,
  });

  String get formatLabel => savedAs ?? format.name.toUpperCase();
  void requestPause() => _pauseRequested = true;
  bool get pauseRequested => _pauseRequested;
  void clearPauseRequest() => _pauseRequested = false;
  void cancel() => _cancelled = true;
  bool get cancelled => _cancelled;
}

class DownloaderService extends GetxController {
  late Box<DownloadRecord> _historyBox;

  RxList<dynamic> searchResults = [].obs;
  RxList<String> searchSuggestions = <String>[].obs;
  RxList<DownloadTask> activeDownloads = <DownloadTask>[].obs;
  RxList<DownloadRecord> downloadHistory = <DownloadRecord>[].obs;
  RxBool isSearching = false.obs;
  RxString searchError = ''.obs;

  @override
  void onInit() {
    super.onInit();
    _historyBox = Hive.box<DownloadRecord>('downloads');
    downloadHistory.assignAll(_historyBox.values.toList().reversed.toList());
    _removeLeftoverParts();
  }

  Future<void> _removeLeftoverParts() async {
    try {
      final dir = await _getMusicDir();
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.endsWith('.part')) {
          await _deleteQuietly(entity);
        }
      }
    } catch (_) {}
  }

  YoutubeExplode _freshYt() => YoutubeExplode();

  static final _manifestClients = [
    YoutubeApiClient.ios,
    YoutubeApiClient.androidVr,
    YoutubeApiClient.safari,
    YoutubeApiClient.android,
  ];

  Future<void> searchMusic(String query) async {
    if (query.trim().isEmpty) return;
    searchResults.clear();
    searchSuggestions.clear();
    isSearching.value = true;
    searchError.value = '';

    final yt = _freshYt();
    try {
      final results = await yt.search.search(query);
      searchResults.assignAll(results);
    } catch (e) {
      searchError.value = 'Search failed. Check your connection.';
      debugPrint('Search error: $e');
    } finally {
      yt.close();
      isSearching.value = false;
    }
  }

  void updateSuggestions(String query) {
    if (query.trim().length < 2) {
      searchSuggestions.clear();
      return;
    }
    final q = query.toLowerCase();
    final titles = searchResults
        .map<String>((v) => (v.title ?? '').toString())
        .where((t) => t.toLowerCase().contains(q))
        .take(5)
        .toList();
    searchSuggestions.assignAll(titles);
  }

  Future<String?> getPreviewUrl(String videoId) async {
    for (final client in _manifestClients) {
      final yt = _freshYt();
      try {
        final manifest =
            await yt.videos.streams.getManifest(videoId, ytClients: [client]);
        final streams = manifest.audioOnly;
        if (streams.isEmpty) continue;
        final best = streams.withHighestBitrate();
        final url = best.url.toString();
        if (url.isNotEmpty) return url;
      } catch (e) {
        debugPrint('Preview client $client failed: $e');
        continue;
      } finally {
        yt.close();
      }
    }
    return null;
  }

  Future<void> queueDownload(dynamic video, DownloadFormat format) async {
    final videoId = (video.id?.value ?? video.id).toString();
    final exists =
        activeDownloads.any((t) => t.videoId == videoId && t.format == format);
    if (exists) {
      Get.snackbar('Already queued', '"${video.title}" is already downloading',
          backgroundColor: AppTheme.yellow,
          colorText: AppTheme.ink,
          borderColor: AppTheme.ink,
          borderWidth: 2,
          borderRadius: 4,
          duration: const Duration(seconds: 2),
          snackPosition: SnackPosition.BOTTOM);
      return;
    }

    final task = DownloadTask(
      videoId: videoId,
      title: video.title?.toString() ?? 'Unknown',
      author: video.author?.toString() ?? 'Unknown',
      thumbnail: video.thumbnails?.mediumResUrl?.toString() ??
          video.thumbnails?.lowResUrl?.toString() ??
          '',
      format: format,
      durationSeconds: _durationOf(video),
    );
    activeDownloads.add(task);
    await NotificationService.requestPermission();
    _pump();
  }

  static const _maxParallel = 2;

  void _pump() {
    var running = activeDownloads.where((t) => t._running).length;
    for (final task in activeDownloads.toList()) {
      if (running >= _maxParallel) break;
      if (task._running || task.status.value != DownloadStatus.queued) continue;
      task._running = true;
      running++;
      _processDownload(task).whenComplete(() {
        task._running = false;
        _pump();
      });
    }
  }

  int? _durationOf(dynamic video) {
    try {
      final duration = video.duration;
      return duration is Duration && duration.inSeconds > 0
          ? duration.inSeconds
          : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _downloadLyrics(DownloadTask task, String filePath) async {
    try {
      if (await readLocalLyrics(filePath) != null) return;
      final cleaned = cleanYouTubeTitle(task.title, task.author);
      final lyrics = await fetchLyrics(
        title: cleaned.title,
        artist: cleaned.artist.isEmpty ? null : cleaned.artist,
        durationSeconds: task.durationSeconds,
      );
      if (lyrics == null || lyrics.trim().isEmpty) return;
      if (!await File(filePath).exists()) return;
      await saveLyrics(filePath, lyrics);
    } catch (e) {
      debugPrint('Lyrics download failed (non-fatal): $e');
    }
  }

  int _notifId(DownloadTask task) =>
      (task.videoId + task.format.name).hashCode.abs() % 100000;

  Future<void> _processDownload(DownloadTask task) async {
    task.clearPauseRequest();
    final notifId = _notifId(task);
    File? part;
    IOSink? sink;
    YoutubeExplode? yt;
    YoutubeHttpClient? httpClient;
    AudioOnlyStreamInfo? streamInfo;
    int downloaded = 0;

    try {
      task.status.value = DownloadStatus.connecting;
      task.statusLabel.value = 'Fetching stream info...';

      final saveDir = await _getMusicDir();

      StreamManifest? manifest;
      for (final client in _manifestClients) {
        if (task.cancelled) return;
        try {
          yt?.close();
          httpClient = YoutubeHttpClient();
          yt = YoutubeExplode(httpClient);
          manifest = await yt.videos.streams
              .getManifest(task.videoId, ytClients: [client]);
          if (manifest.audioOnly.isNotEmpty) break;
        } catch (e) {
          debugPrint('Client $client failed: $e');
          manifest = null;
        }
      }

      if (manifest == null || manifest.audioOnly.isEmpty) {
        _fail(task, 'No audio stream found. Try again later.');
        return;
      }
      if (task.cancelled) return;

      final audio = manifest.audioOnly;
      final resumable = task._resumeTag == null
          ? null
          : audio.firstWhereOrNull((s) =>
              s.tag == task._resumeTag &&
              s.size.totalBytes == task._resumeTotal);
      if (resumable != null) {
        streamInfo = resumable;
      } else {
        final wanted = task.format == DownloadFormat.m4a
            ? StreamContainer.mp4
            : StreamContainer.webM;
        final matching = audio.where((s) => s.container == wanted);
        streamInfo = matching.isNotEmpty
            ? matching.withHighestBitrate()
            : audio.withHighestBitrate();
      }
      final totalBytes = streamInfo.size.totalBytes;
      final isMp4 = streamInfo.container == StreamContainer.mp4;
      task.savedAs = isMp4 ? 'M4A' : 'OPUS';

      final filePath =
          '${saveDir.path}/${_sanitize(task.title)}.${isMp4 ? 'm4a' : 'weba'}';
      task.filePath = filePath;
      part = File('$filePath.part');
      task._partPath = part.path;

      var start = 0;
      if (resumable != null &&
          streamInfo.fragments.isEmpty &&
          await part.exists()) {
        final existing = await part.length();
        if (existing > 0 && existing < totalBytes) start = existing;
      }
      task._resumeTag = null;
      task._resumeTotal = null;

      task.status.value = DownloadStatus.downloading;
      task.statusLabel.value = start > 0 ? 'Resuming...' : 'Downloading...';

      sink = part.openWrite(mode: start > 0 ? FileMode.append : FileMode.write);

      downloaded = start;
      int lastBytes = downloaded;
      DateTime lastTime = DateTime.now();

      final chunks = httpClient!.getStream(streamInfo,
          start: start, streamClient: yt!.videos.streams);

      await for (final chunk in chunks) {
        if (task.pauseRequested && !task.cancelled) {
          task.status.value = DownloadStatus.paused;
          task.statusLabel.value =
              'Paused · ${(task.progress.value * 100).toStringAsFixed(0)}% done';
          task.speed.value = '';
          NotificationService.cancel(notifId);
          while (task.pauseRequested && !task.cancelled) {
            await Future<void>.delayed(const Duration(milliseconds: 200));
          }
          lastBytes = downloaded;
          lastTime = DateTime.now();
        }
        if (task.cancelled) break;

        sink.add(chunk);
        downloaded += chunk.length;

        final now = DateTime.now();
        final ms = now.difference(lastTime).inMilliseconds;
        if (ms >= 500) {
          if (totalBytes > 0) {
            task.progress.value = (downloaded / totalBytes).clamp(0.0, 1.0);
          }
          final bps = ((downloaded - lastBytes) / ms * 1000).round();
          task.speed.value = _fmtSpeed(bps);
          task.statusLabel.value =
              '${task.speed.value} · ${_fmtBytes(downloaded)}/${_fmtBytes(totalBytes)}';
          lastBytes = downloaded;
          lastTime = now;

          NotificationService.showDownloadProgress(
            id: notifId,
            title: task.title,
            author: task.author,
            percent: totalBytes > 0 ? (task.progress.value * 100).round() : -1,
          );
        }
      }

      await sink.flush();
      await sink.close();
      sink = null;

      if (task.cancelled) {
        await _deleteQuietly(part);
        NotificationService.cancel(notifId);
        return;
      }
      if (totalBytes > 0 && downloaded < totalBytes) {
        throw const HttpException('Connection closed before the file finished');
      }

      final file = File(filePath);
      await _deleteQuietly(file);
      await part.rename(filePath);
      task._partPath = null;

      await _completeTask(task, filePath, notifId);
    } catch (e) {
      try {
        await sink?.flush();
        await sink?.close();
      } catch (_) {}
      NotificationService.cancel(notifId);
      if (task.cancelled) {
        if (part != null) await _deleteQuietly(part);
        return;
      }
      final msg = e.toString();
      debugPrint('Download error: $msg');

      final info = streamInfo;
      final total = info?.size.totalBytes ?? 0;
      if (info != null &&
          part != null &&
          info.fragments.isEmpty &&
          downloaded > 0 &&
          downloaded < total) {
        task._resumeTag = info.tag;
        task._resumeTotal = total;
        _fail(task,
            'Connection lost at ${(downloaded / total * 100).toStringAsFixed(0)}% · Retry to resume');
        return;
      }
      if (part != null) await _deleteQuietly(part);
      _fail(task, msg.length > 100 ? '${msg.substring(0, 100)}...' : msg);
    } finally {
      yt?.close();
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  String _thumbPathFor(String filePath) =>
      '${stripAudioExt(filePath)}_thumb.jpg';

  void _refreshLibrary() {
    if (Get.isRegistered<PlayerController>()) {
      Get.find<PlayerController>().refreshLibrary();
    }
  }

  Future<void> _completeTask(
      DownloadTask task, String filePath, int notifId) async {
    await MediaScanner.scanFile(filePath);
    await _writeDownloadMetadata(task, filePath);
    unawaited(_downloadLyrics(task, filePath));

    task.filePath = filePath;
    task.progress.value = 1.0;
    task.status.value = DownloadStatus.done;
    task.statusLabel.value = 'Saved ✓';
    task.speed.value = '';

    final record = DownloadRecord(
      videoId: task.videoId,
      title: task.title,
      author: task.author,
      thumbnail: task.thumbnail,
      filePath: filePath,
      format: task.formatLabel,
      downloadedAt: DateTime.now(),
    );

    await _historyBox.put(task.videoId + task.formatLabel, record);
    downloadHistory.removeWhere(
        (r) => r.videoId == record.videoId && r.format == record.format);
    downloadHistory.insert(0, record);
    activeDownloads.remove(task);
    _refreshLibrary();

    await NotificationService.showDownloadDone(
      id: notifId,
      title: task.title,
      format: task.formatLabel,
    );
  }

  Future<void> _writeDownloadMetadata(
      DownloadTask task, String filePath) async {
    try {
      String? artPath;

      if (task.thumbnail.isNotEmpty) {
        final httpClient = HttpClient();
        try {
          final response =
              await (await httpClient.getUrl(Uri.parse(task.thumbnail)))
                  .close();
          if (response.statusCode == 200) {
            final thumbPath = _thumbPathFor(filePath);
            final bytes = BytesBuilder(copy: false);
            await for (final chunk in response) {
              bytes.add(chunk);
            }
            final thumbFile = File(thumbPath);
            await FileImage(thumbFile).evict();
            await thumbFile.writeAsBytes(bytes.takeBytes());
            artPath = thumbPath;
          }
        } catch (_) {
        } finally {
          httpClient.close(force: true);
        }
      }

      final cleaned = cleanYouTubeTitle(task.title, task.author);

      final metadata = Get.find<MetadataService>();
      if (metadata.get(filePath) == null) {
        await metadata.save(SongMetadata(
          filePath: filePath,
          customTitle: cleaned.title.isNotEmpty ? cleaned.title : null,
          customArtist: cleaned.artist.isNotEmpty ? cleaned.artist : null,
          customAlbum: 'YouTube Download',
          artImagePath: artPath,
        ));
      }
    } catch (e) {
      debugPrint('Auto-metadata write failed (non-fatal): $e');
    }
  }

  void pauseTask(DownloadTask task) {
    final status = task.status.value;
    if (status == DownloadStatus.downloading ||
        status == DownloadStatus.connecting) {
      task.requestPause();
    }
  }

  void resumeTask(DownloadTask task) {
    if (task.status.value == DownloadStatus.paused) {
      task.status.value = DownloadStatus.downloading;
      task.statusLabel.value = 'Resuming...';
      task.clearPauseRequest();
    }
  }

  void retryTask(DownloadTask task) {
    task.cancel();
    activeDownloads.remove(task);
    final t = DownloadTask(
      videoId: task.videoId,
      title: task.title,
      author: task.author,
      thumbnail: task.thumbnail,
      format: task.format,
      durationSeconds: task.durationSeconds,
    )
      .._partPath = task._partPath
      .._resumeTag = task._resumeTag
      .._resumeTotal = task._resumeTotal;
    activeDownloads.add(t);
    _pump();
  }

  void cancelTask(DownloadTask task) {
    task.cancel();
    activeDownloads.remove(task);
    NotificationService.cancel(_notifId(task));
    final partPath = task._partPath;
    if (partPath != null) _deleteQuietly(File(partPath));
  }

  Future<void> deleteHistoryRecord(DownloadRecord record) async {
    await _deleteQuietly(File(record.filePath));
    await _deleteQuietly(File(_thumbPathFor(record.filePath)));
    await deleteLocalLyrics(record.filePath);
    await Get.find<MetadataService>().delete(record.filePath);
    if (Get.isRegistered<PlaylistController>()) {
      Get.find<PlaylistController>().removeSongEverywhere(record.filePath);
    }
    await _historyBox.delete(record.videoId + record.format);
    downloadHistory.remove(record);
    _refreshLibrary();
  }

  void clearHistory() {
    _historyBox.clear();
    downloadHistory.clear();
  }

  void _fail(DownloadTask task, String msg) {
    task.status.value = DownloadStatus.error;
    task.statusLabel.value = msg;
    task.errorMessage = msg;
  }

  String _sanitize(String n) => n
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
      .substring(0, n.length.clamp(0, 80));

  String _fmtSpeed(int bps) {
    if (bps > 1024 * 1024) {
      return '${(bps / 1024 / 1024).toStringAsFixed(1)} MB/s';
    }
    if (bps > 1024) return '${(bps / 1024).toStringAsFixed(0)} KB/s';
    return '$bps B/s';
  }

  String _fmtBytes(int b) {
    if (b > 1024 * 1024) return '${(b / 1024 / 1024).toStringAsFixed(1)}MB';
    return '${(b / 1024).toStringAsFixed(0)}KB';
  }

  Future<Directory> _getMusicDir() async {
    try {
      final dirs =
          await getExternalStorageDirectories(type: StorageDirectory.music);
      if (dirs != null && dirs.isNotEmpty) {
        final d = dirs.first;
        if (!await d.exists()) await d.create(recursive: true);
        return d;
      }
    } catch (_) {}
    final app = await getApplicationDocumentsDirectory();
    final d = Directory('${app.path}/Music');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }
}

({String title, String artist}) cleanYouTubeTitle(
    String rawTitle, String channelName) {
  String title = rawTitle.trim();
  String artist = channelName.trim();

  final noiseSuffixes = [
    r'\s*[\(\[](Official Music Video|Official Video|Official Audio|Official Lyric Video|Official Lyrics|Lyric Video|Lyrics Video|Lyrics|Audio|Music Video|HD|HQ|4K|MV|Performance Video|Visualizer|Animated Video|Fan Made|Fan Video|Official Visualizer)[\)\]]',
    r'\s*[\(\[]ft\.?.*?[\)\]]',
    r'\s*[\(\[]feat\.?.*?[\)\]]',
    r'\s*[\(\[]with\s.*?[\)\]]',
    r'\s*[\(\[]prod\.?.*?[\)\]]',
    r'\s+(ft|feat)\.?\s+.*$',
    r'\s*[\(\[]\d{4}[\)\]]',
    r'\s*\|\s*.*$',
  ];

  for (final pattern in noiseSuffixes) {
    title = title.replaceAll(RegExp(pattern, caseSensitive: false), '');
  }
  title = title.trim();

  final sepIdx = title.indexOf(' - ');
  if (sepIdx > 0 && sepIdx < title.length - 3) {
    artist = title.substring(0, sepIdx).trim();
    title = title.substring(sepIdx + 3).trim();

    for (final pattern in noiseSuffixes) {
      title = title.replaceAll(RegExp(pattern, caseSensitive: false), '');
    }
    title = title.trim();
  }

  artist = artist
      .replaceAll(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*VEVO$', caseSensitive: false), '')
      .replaceAll(RegExp(r'\s*Official$', caseSensitive: false), '')
      .trim();

  if (title.isEmpty) title = rawTitle.trim();

  return (title: title, artist: artist);
}
