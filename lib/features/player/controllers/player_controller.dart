import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/audio_handler.dart';
import '../../../core/services/metadata_service.dart';
import '../../equalizer/controllers/equalizer_controller.dart';
import '../../playlist/controllers/playlist_controller.dart';
import '../../../core/utils/audio_files.dart';

class SongFile {
  final String path;
  final String name;
  final String ext;
  const SongFile({required this.path, required this.name, required this.ext});

  @override
  bool operator ==(Object other) => other is SongFile && other.path == path;
  @override
  int get hashCode => path.hashCode;
}

enum LoopMode { none, one, all }

class PlayerController extends GetxController {
  final AudioPlayer player;
  final ResonanceAudioHandler? _handler;

  PlayerController()
      : player = AudioPlayer(),
        _handler = null;

  PlayerController.withHandler(
    AudioPlayer sharedPlayer,
    ResonanceAudioHandler handler,
  )   : player = sharedPlayer,
        _handler = handler;

  bool get hasHandler => _handler != null;

  RxList<SongFile> songs = <SongFile>[].obs;
  RxList<SongFile> filteredSongs = <SongFile>[].obs;
  RxList<SongFile> queue = <SongFile>[].obs;
  RxInt queueIndex = (-1).obs;

  RxBool isPlaying = false.obs;
  RxBool isLoading = false.obs;
  Rx<Duration> position = Duration.zero.obs;
  Rx<Duration> duration = Duration.zero.obs;
  RxString error = ''.obs;
  RxString searchQuery = ''.obs;
  RxString queueSource = 'Library'.obs;

  Rx<LoopMode> loopMode = LoopMode.none.obs;
  RxBool shuffleEnabled = false.obs;

  final List<int> _shuffleOrder = [];
  int _shufflePos = 0;
  final Random _random = Random();

  List<int> get shuffleOrder => List.unmodifiable(_shuffleOrder);
  int get shufflePos => _shufflePos;

  DateTime _lastPositionUpdate = DateTime.now();
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  StreamSubscription<ProcessingState>? _eqInitSub;
  AppLifecycleListener? _lifecycle;
  Timer? _searchDebounce;
  int _playToken = 0;

  Duration? _pendingStart;
  DateTime _lastSessionSave = DateTime.now();
  Timer? _sleepTimer;
  final Rxn<DateTime> sleepAt = Rxn<DateTime>();
  final RxBool sleepAfterTrack = false.obs;

  Box<dynamic>? get _settings =>
      Hive.isBoxOpen('settings') ? Hive.box<dynamic>('settings') : null;

  final Set<String> _hidden = {};
  final RxInt hiddenCount = 0.obs;

  void _loadHidden() {
    final saved = _settings?.get('library.hidden');
    if (saved is List) _hidden.addAll(saved.whereType<String>());
    hiddenCount.value = _hidden.length;
  }

  void _saveHidden() {
    hiddenCount.value = _hidden.length;
    _settings?.put('library.hidden', _hidden.toList());
  }

  void hideSong(SongFile song) {
    if (isCurrentSong(song.path)) return;
    _hidden.add(song.path);
    _saveHidden();
    songs.removeWhere((s) => s.path == song.path);
    _applyFilter();
    final inQueue = queue.indexWhere((s) => s.path == song.path);
    if (inQueue >= 0) removeFromQueue(inQueue);
  }

  Future<void> unhideAll() async {
    if (_hidden.isEmpty) return;
    _hidden.clear();
    _saveHidden();
    await refreshLibrary();
  }

  MetadataService? get _meta =>
      Get.isRegistered<MetadataService>() ? Get.find<MetadataService>() : null;

  @override
  void onInit() {
    super.onInit();
    _subscriptions.addAll([
      player.positionStream.listen((p) {
        if (_pendingStart != null) return;
        final now = DateTime.now();
        if (now.difference(_lastPositionUpdate).inMilliseconds >= 250) {
          position.value = p;
          _lastPositionUpdate = now;
        }
        if (now.difference(_lastSessionSave).inSeconds >= 15) _saveSession();
      }),
      player.durationStream.listen((d) => duration.value = d ?? Duration.zero),
      player.playingStream.listen((p) {
        isPlaying.value = p;
        if (!p) _saveSession();
      }),
      player.processingStateStream.listen((s) {
        if (s == ProcessingState.completed) _onTrackComplete();
      }),
    ]);

    _loadHidden();
    loadSongs().then((_) => _restoreSession());
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (!isLoading.value) refreshLibrary();
      },
      onPause: _saveSession,
    );
  }

  void _saveQueue() {
    _settings?.put('session.queue', queue.map((s) => s.path).toList());
    _settings?.put('session.source', queueSource.value);
  }

  void _saveSession() {
    final song = currentSong;
    if (song == null) return;
    _lastSessionSave = DateTime.now();
    final pos = _pendingStart ?? player.position;
    _settings?.put('session.state', {
      'path': song.path,
      'positionMs': pos.inMilliseconds,
      'durationMs': duration.value.inMilliseconds,
      'loop': loopMode.value.index,
      'shuffle': shuffleEnabled.value,
    });
  }

  Future<void> _restoreSession() async {
    try {
      final settings = _settings;
      final state = settings?.get('session.state');
      final paths = settings?.get('session.queue');
      if (state is! Map || paths is! List) return;
      if (queue.isNotEmpty) return;

      final byPath = {for (final s in songs) s.path: s};
      final restored = <SongFile>[];
      for (final path in paths.whereType<String>()) {
        final known = byPath[path];
        if (known != null) {
          restored.add(known);
        } else if (await File(path).exists()) {
          restored.add(SongFile(
            path: path,
            name: stripAudioExt(path.split('/').last),
            ext: audioExtOf(path) ?? '',
          ));
        }
      }
      if (queue.isNotEmpty) return;
      final index = restored.indexWhere((s) => s.path == state['path']);
      if (index < 0) return;

      int number(String key) {
        final value = state[key];
        return value is int ? value : 0;
      }

      final source = settings?.get('session.source');
      queue.assignAll(restored);
      queueSource.value = source is String ? source : 'Library';
      loopMode.value =
          LoopMode.values[number('loop').clamp(0, LoopMode.values.length - 1)];
      shuffleEnabled.value = state['shuffle'] == true;
      queueIndex.value = index;
      _buildShuffleOrder(index);

      final total = Duration(milliseconds: number('durationMs'));
      var start = Duration(milliseconds: number('positionMs'));
      if (total > Duration.zero &&
          start >= total - const Duration(seconds: 2)) {
        start = Duration.zero;
      }
      _pendingStart = start;
      duration.value = total;
      position.value = start;
    } catch (e) {
      debugPrint('Session restore failed (non-fatal): $e');
    }
  }

  void setSleepTimer(Duration? after) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    sleepAfterTrack.value = false;
    if (after == null) {
      sleepAt.value = null;
      return;
    }
    sleepAt.value = DateTime.now().add(after);
    _sleepTimer = Timer(after, () {
      sleepAt.value = null;
      player.pause();
    });
  }

  void setSleepAfterTrack() {
    setSleepTimer(null);
    sleepAfterTrack.value = true;
  }

  bool get sleepTimerActive => sleepAt.value != null || sleepAfterTrack.value;

  void shuffleAll() {
    if (songs.isEmpty) return;
    shuffleEnabled.value = true;
    playSongFile(songs[_random.nextInt(songs.length)]);
  }

  Future<List<SongFile>> _scanLibrary() async {
    final dirs = await _getMusicDirs();
    final found =
        await compute(_scanDirsIsolate, dirs.map((d) => d.path).toList());
    final seen = <String>{};
    return found
        .where((e) => !_hidden.contains(e[1]) && seen.add(e[1]))
        .map((e) => SongFile(path: e[1], name: e[0], ext: e[2]))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  bool _matches(SongFile song, String lowerQuery) {
    if (song.name.toLowerCase().contains(lowerQuery)) return true;
    final meta = _meta?.get(song.path);
    return (meta?.customTitle ?? '').toLowerCase().contains(lowerQuery) ||
        (meta?.customArtist ?? '').toLowerCase().contains(lowerQuery);
  }

  void _applyFilter() {
    final q = searchQuery.value.trim().toLowerCase();
    filteredSongs
        .assignAll(q.isEmpty ? songs : songs.where((s) => _matches(s, q)));
  }

  Future<void> refreshLibrary() async {
    try {
      final scanned = await _scanLibrary();
      final known = songs.map((s) => s.path).toSet();
      if (scanned.length == songs.length &&
          scanned.every((s) => known.contains(s.path))) {
        return;
      }
      songs.assignAll(scanned);
      _applyFilter();
      if (Get.isRegistered<PlaylistController>()) {
        Get.find<PlaylistController>().pruneMissingSongs();
      }
    } catch (e) {
      debugPrint('Library refresh error (non-fatal): $e');
    }
  }

  void filterSongs(String query) {
    searchQuery.value = query;
    _searchDebounce?.cancel();

    if (query.trim().isEmpty) {
      _applyFilter();
      return;
    }
    _searchDebounce = Timer(const Duration(milliseconds: 300), _applyFilter);
  }

  List<String> getSearchSuggestions(String query) {
    final q = query.trim().toLowerCase();
    if (q.length < 2) return [];
    final meta = _meta;
    return songs
        .where((s) => _matches(s, q))
        .map((s) => meta?.displayTitle(s.path, s.name) ?? s.name)
        .toSet()
        .take(6)
        .toList();
  }

  Future<void> loadSongs() async {
    isLoading.value = true;
    error.value = '';
    try {
      await _requestPermissions();
      songs.assignAll(await _scanLibrary());
      _applyFilter();
    } catch (e) {
      error.value = 'Could not load songs: $e';
    } finally {
      isLoading.value = false;
    }
  }

  Future<void> playSongFile(SongFile song) async {
    final allSongs = List<SongFile>.from(songs);
    var start = allSongs.indexWhere((s) => s.path == song.path);
    if (start < 0) {
      allSongs.insert(0, song);
      start = 0;
    }
    queue.assignAll(allSongs);
    queueSource.value = 'Library';
    queueIndex.value = start;
    _buildShuffleOrder(start);
    _saveQueue();
    await _playCurrentQueueItem();
  }

  Future<void> playFromPlaylist(
      List<SongFile> playlistSongs, int startIndex, String playlistName) async {
    if (playlistSongs.isEmpty) return;
    final safeStart = startIndex.clamp(0, playlistSongs.length - 1);
    queue.assignAll(playlistSongs);
    queueSource.value = playlistName;
    queueIndex.value = safeStart;
    _buildShuffleOrder(safeStart);
    _saveQueue();
    await _playCurrentQueueItem();
  }

  void _updateQueue(List<SongFile> newQueue, {String? playNextPath}) {
    final currentPath = currentSong?.path;
    final orderPaths = [
      for (final i in _shuffleOrder)
        if (i >= 0 && i < queue.length) queue[i].path
    ];
    final indexOfPath = {
      for (var i = 0; i < newQueue.length; i++) newQueue[i].path: i
    };

    final remapped = <int>[];
    var newPos = 0;
    if (shuffleEnabled.value) {
      for (var k = 0; k < orderPaths.length; k++) {
        if (k == _shufflePos) newPos = remapped.length;
        final idx = indexOfPath[orderPaths[k]];
        if (idx == null || orderPaths[k] == playNextPath) continue;
        remapped.add(idx);
      }
      final placed = remapped.toSet();
      final unplaced = [
        for (var i = 0; i < newQueue.length; i++)
          if (!placed.contains(i)) i
      ];
      remapped.insertAll(min(newPos + 1, remapped.length), unplaced);
    }

    _shuffleOrder
      ..clear()
      ..addAll(remapped);
    _shufflePos = newPos;
    queue.assignAll(newQueue);
    queueIndex.value =
        currentPath == null ? -1 : indexOfPath[currentPath] ?? -1;
    _saveQueue();
  }

  void addToPlayNext(SongFile song) {
    if (queue.isEmpty) {
      queue.assignAll([song]);
      queueSource.value = 'Library';
      queueIndex.value = 0;
      _buildShuffleOrder(0);
      _saveQueue();
      _playCurrentQueueItem();
      return;
    }
    final currentPath = currentSong?.path;
    if (song.path == currentPath) return;

    final newQueue = queue.where((s) => s.path != song.path).toList();
    final currentIdx = newQueue.indexWhere((s) => s.path == currentPath);
    newQueue.insert(currentIdx + 1, song);
    _updateQueue(newQueue, playNextPath: song.path);

    Get.snackbar('Up Next', '"${song.name}" added to play next',
        backgroundColor: AppTheme.yellow,
        colorText: AppTheme.ink,
        borderColor: AppTheme.ink,
        borderWidth: 2,
        borderRadius: 4,
        duration: const Duration(seconds: 2),
        snackPosition: SnackPosition.BOTTOM);
  }

  void reorderQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= queue.length) return;
    if (newIndex > oldIndex) newIndex--;
    final newQueue = List<SongFile>.from(queue);
    final item = newQueue.removeAt(oldIndex);
    newQueue.insert(newIndex.clamp(0, newQueue.length), item);
    _updateQueue(newQueue);
  }

  void removeFromQueue(int index) {
    if (index < 0 || index >= queue.length) return;
    if (index == queueIndex.value) return;
    _updateQueue(List<SongFile>.from(queue)..removeAt(index));
  }

  MediaItem _mediaItemFor(SongFile song, {Duration? duration}) {
    final meta = _meta;
    final artPath = meta?.artImagePath(song.path);
    return MediaItem(
      id: song.path,
      title: meta?.displayTitle(song.path, song.name) ?? song.name,
      artist: meta?.displayArtist(song.path) ?? 'Unknown Artist',
      album: meta?.displayAlbum(song.path) ?? song.ext.toUpperCase(),
      artUri: artPath != null && File(artPath).existsSync()
          ? Uri.file(artPath)
          : null,
      duration: duration,
    );
  }

  Future<void> _playCurrentQueueItem({Duration? startAt}) async {
    final song = currentSong;
    if (song == null) return;
    final token = ++_playToken;
    _pendingStart = null;

    await _eqInitSub?.cancel();
    _eqInitSub = null;
    position.value = startAt ?? Duration.zero;

    try {
      final handler = _handler;
      if (handler != null) {
        await handler.playFile(song.path, _mediaItemFor(song),
            startAt: startAt);
      } else {
        await player.setFilePath(song.path, initialPosition: startAt);
        unawaited(player.play());
      }
      if (token != _playToken) return;
      error.value = '';
      _saveSession();
      _scheduleEqInit();
    } on PlayerInterruptedException {
      return;
    } catch (e) {
      debugPrint('Playback error: $e');
      if (token != _playToken) return;
      error.value = 'Cannot play: ${song.name}';
      if (Get.context != null) {
        Get.snackbar('Playback error', error.value,
            backgroundColor: AppTheme.yellow,
            colorText: AppTheme.ink,
            borderColor: AppTheme.ink,
            borderWidth: 2,
            borderRadius: 4,
            duration: const Duration(seconds: 3),
            snackPosition: SnackPosition.BOTTOM);
      }
    }
  }

  void _scheduleEqInit() {
    _eqInitSub?.cancel();
    _eqInitSub = null;

    if (player.processingState == ProcessingState.ready) {
      _initEqualizer();
      return;
    }

    _eqInitSub = player.processingStateStream
        .where((s) => s == ProcessingState.ready)
        .take(1)
        .listen((_) => _initEqualizer());
  }

  Future<void> _initEqualizer() async {
    try {
      final sessionId = player.androidAudioSessionId;
      if (sessionId == null) return;
      if (!Get.isRegistered<EqualizerController>()) return;
      await Get.find<EqualizerController>().init(sessionId);
    } catch (e) {
      debugPrint('EQ init error (non-fatal): $e');
    }
  }

  void refreshCurrentSongNotification() {
    final song = currentSong;
    if (song == null) return;
    _handler?.updateMediaItem(_mediaItemFor(song, duration: player.duration));
  }

  bool get _hasNextInOrder => shuffleEnabled.value
      ? _shufflePos < _shuffleOrder.length - 1
      : queueIndex.value < queue.length - 1;

  void _onTrackComplete() {
    if (shuffleEnabled.value && _shuffleOrder.isEmpty) {
      _buildShuffleOrder(queueIndex.value);
    }
    if (sleepAfterTrack.value) {
      sleepAfterTrack.value = false;
      _stopAtEndOfQueue();
    } else if (loopMode.value == LoopMode.one) {
      player.seek(Duration.zero);
      unawaited(player.play());
    } else if (loopMode.value == LoopMode.all || _hasNextInOrder) {
      playNext();
    } else {
      _stopAtEndOfQueue();
    }
  }

  Future<void> _stopAtEndOfQueue() async {
    await player.pause();
    await player.seek(Duration.zero);
    position.value = Duration.zero;
  }

  void playNext() {
    if (queue.isEmpty) return;

    if (shuffleEnabled.value) {
      if (_shuffleOrder.isEmpty) _buildShuffleOrder(queueIndex.value);

      if (_shufflePos < _shuffleOrder.length - 1) {
        _shufflePos++;
      } else {
        _rebuildShuffleOrderFromScratch();
      }
      queueIndex.value = _shuffleOrder[_shufflePos];
    } else {
      queueIndex.value = (queueIndex.value + 1) % queue.length;
    }
    _playCurrentQueueItem();
  }

  void playPrev() {
    if (queue.isEmpty) return;
    if (player.position.inSeconds > 3) {
      seekTo(Duration.zero);
      return;
    }

    if (shuffleEnabled.value) {
      if (_shuffleOrder.isEmpty) _buildShuffleOrder(queueIndex.value);
      if (_shufflePos > 0) {
        _shufflePos--;
        queueIndex.value = _shuffleOrder[_shufflePos];
      } else {
        seekTo(Duration.zero);
        return;
      }
    } else {
      queueIndex.value =
          queueIndex.value <= 0 ? queue.length - 1 : queueIndex.value - 1;
    }
    _playCurrentQueueItem();
  }

  void playByQueueIndex(int idx) {
    if (idx < 0 || idx >= queue.length) return;
    queueIndex.value = idx;
    if (shuffleEnabled.value) {
      final posInOrder = _shuffleOrder.indexOf(idx);
      if (posInOrder >= 0) {
        _shufflePos = posInOrder;
      } else {
        _shufflePos = min(_shufflePos + 1, _shuffleOrder.length);
        _shuffleOrder.insert(_shufflePos, idx);
      }
    }
    _playCurrentQueueItem();
  }

  void pause() => player.pause();

  void togglePlay() {
    final pending = _pendingStart;
    if (pending != null) {
      _playCurrentQueueItem(startAt: pending);
      return;
    }
    if (player.playing) {
      player.pause();
    } else {
      unawaited(player.play());
    }
  }

  void seek(double seconds) =>
      seekTo(Duration(milliseconds: (seconds * 1000).round()));

  void seekTo(Duration target) {
    position.value = target;
    if (_pendingStart != null) {
      _pendingStart = target;
      return;
    }
    player.seek(target);
  }

  void cycleLoopMode() {
    loopMode.value = switch (loopMode.value) {
      LoopMode.none => LoopMode.all,
      LoopMode.all => LoopMode.one,
      LoopMode.one => LoopMode.none,
    };
    _saveSession();
  }

  void toggleShuffle() {
    shuffleEnabled.value = !shuffleEnabled.value;
    if (shuffleEnabled.value) {
      _buildShuffleOrder(queueIndex.value);
    }
    _saveSession();
  }

  void _buildShuffleOrder(int currentIdx) {
    _shuffleOrder.clear();
    _shufflePos = 0;
    if (queue.isEmpty) return;

    final others = List<int>.generate(queue.length, (i) => i)
      ..remove(currentIdx)
      ..shuffle(_random);

    if (currentIdx >= 0 && currentIdx < queue.length) {
      _shuffleOrder.add(currentIdx);
    }
    _shuffleOrder.addAll(others);
  }

  void _rebuildShuffleOrderFromScratch() {
    final lastPlayed = _shuffleOrder.isNotEmpty
        ? _shuffleOrder.last
        : (queueIndex.value >= 0 ? queueIndex.value : 0);

    final indices = List<int>.generate(queue.length, (i) => i)
      ..remove(lastPlayed)
      ..shuffle(_random);

    _shuffleOrder
      ..clear()
      ..addAll(indices)
      ..add(lastPlayed);
    _shufflePos = 0;
  }

  SongFile? get currentSong =>
      queueIndex.value >= 0 && queueIndex.value < queue.length
          ? queue[queueIndex.value]
          : null;

  bool isCurrentSong(String path) => currentSong?.path == path;

  Future<void> _requestPermissions() async {
    await Permission.audio.request();
    await Permission.storage.request();
    await Permission.notification.request();
  }

  Future<List<Directory>> _getMusicDirs() async {
    final dirs = <Directory>[];
    try {
      final d =
          await getExternalStorageDirectories(type: StorageDirectory.music);
      if (d != null) dirs.addAll(d);
    } catch (_) {}
    try {
      final ext = await getExternalStorageDirectory();
      if (ext != null) {
        final parts = ext.path.split('/');
        final rootIdx = parts.indexOf('Android');
        if (rootIdx > 0) {
          final root = parts.sublist(0, rootIdx).join('/');
          dirs.add(Directory('$root/Music'));
          dirs.add(Directory('$root/Download'));
        }
      }
    } catch (_) {}
    try {
      final app = await getApplicationDocumentsDirectory();
      dirs.add(Directory('${app.path}/Music'));
    } catch (_) {}
    return dirs;
  }

  @override
  void onClose() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _eqInitSub?.cancel();
    _lifecycle?.dispose();
    _sleepTimer?.cancel();
    _searchDebounce?.cancel();
    if (_handler == null) player.dispose();
    super.onClose();
  }
}

List<List<String>> _scanDirsIsolate(List<String> dirPaths) {
  final results = <List<String>>[];
  for (final dirPath in dirPaths) {
    final dir = Directory(dirPath);
    if (!dir.existsSync()) continue;
    try {
      for (final entity in dir.listSync(recursive: true)) {
        if (entity is! File) continue;
        final ext = audioExtOf(entity.path);
        if (ext == null) continue;
        final slash = entity.path.lastIndexOf('/');
        final relativeDir = slash > dirPath.length
            ? entity.path.substring(dirPath.length, slash)
            : '';
        if (isNonMusicFolder(relativeDir)) continue;
        if (entity.lengthSync() < minSongBytes) continue;
        results.add(
            [stripAudioExt(entity.path.split('/').last), entity.path, ext]);
      }
    } catch (_) {}
  }
  return results;
}
