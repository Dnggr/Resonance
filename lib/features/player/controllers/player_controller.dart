import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:just_audio/just_audio.dart' hide LoopMode;
import 'package:just_audio/just_audio.dart' as ja show LoopMode;
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/audio_handler.dart';
import '../../../core/services/library_service.dart';
import '../../../core/services/metadata_service.dart';
import '../../../core/services/audio_pulse.dart';
import '../../../core/services/listening.dart';
import '../../equalizer/controllers/equalizer_controller.dart';
import '../../playlist/controllers/playlist_controller.dart';
import '../../../core/utils/audio_files.dart';

class SongFile {
  final String path;
  final String name;
  final String ext;
  const SongFile({required this.path, required this.name, required this.ext});

  String get folder {
    final slash = path.lastIndexOf('/');
    return slash > 0 ? path.substring(0, slash) : '/';
  }

  @override
  bool operator ==(Object other) => other is SongFile && other.path == path;
  @override
  int get hashCode => path.hashCode;
}

enum LoopMode { none, one, all }

enum SongSort { title, artist, album, dateAdded, duration }

extension SongSortLabel on SongSort {
  String get label => switch (this) {
        SongSort.title => 'Title',
        SongSort.artist => 'Artist',
        SongSort.album => 'Album',
        SongSort.dateAdded => 'Date added',
        SongSort.duration => 'Duration',
      };
}

const _widgetChannel = MethodChannel('com.resonance/widget');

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

  final Rx<SongSort> sort = SongSort.title.obs;
  final RxBool sortDescending = false.obs;

  // Engine
  final RxInt crossfadeSeconds = 0.obs;
  final RxBool gapless = true.obs;
  final RxDouble speed = 1.0.obs;
  final RxDouble pitch = 1.0.obs;

  final List<int> _shuffleOrder = [];
  int _shufflePos = 0;
  final Random _random = Random();

  List<int> get shuffleOrder => List.unmodifiable(_shuffleOrder);
  int get shufflePos => _shufflePos;

  DateTime _lastPositionUpdate = DateTime.now();
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  AppLifecycleListener? _lifecycle;
  Timer? _searchDebounce;
  int _playToken = 0;

  ConcatenatingAudioSource? _playlist;
  String? _nextPath;
  bool _advancing = false;

  Timer? _fadeTimer;
  bool _fadingOut = false;

  Duration? _pendingStart;
  DateTime _lastSessionSave = DateTime.now();
  Timer? _sleepTimer;
  final Rxn<DateTime> sleepAt = Rxn<DateTime>();
  final RxBool sleepAfterTrack = false.obs;

  String _widgetState = '';

  Box<dynamic>? get _settings =>
      Hive.isBoxOpen('settings') ? Hive.box<dynamic>('settings') : null;

  final Set<String> _hidden = {};
  final RxInt hiddenCount = 0.obs;

  ListeningService? get _listening =>
      Get.isRegistered<ListeningService>() ? Get.find<ListeningService>() : null;
  final PlayCounter _playCounter = PlayCounter();
  AudioPulse? get _pulse =>
      Get.isRegistered<AudioPulse>() ? Get.find<AudioPulse>() : null;
  Worker? _metaWorker;

  MetadataService? get _meta =>
      Get.isRegistered<MetadataService>() ? Get.find<MetadataService>() : null;

  LibraryService? get _lib =>
      Get.isRegistered<LibraryService>() ? Get.find<LibraryService>() : null;

  // ───────────────────────── lifecycle ─────────────────────────

  @override
  void onInit() {
    super.onInit();
    _restoreEngine();
    _subscriptions.addAll([
      player.positionStream.listen(_onPosition),
      player.durationStream.listen((d) => duration.value = d ?? Duration.zero),
      player.playingStream.listen((p) {
        isPlaying.value = p;
        _pulse?.setPlaying(p);
        if (!p) _saveSession();
        _updateWidget();
      }),
      player.processingStateStream.listen((s) {
        if (s == ProcessingState.completed) _onTrackComplete();
      }),
      player.currentIndexStream.listen(_onSourceIndex),
      player.androidAudioSessionIdStream.listen((id) {
        if (id != null) {
          _initEqualizer(id);
          _pulse?.setSession(id);
        }
      }),
    ]);

    _pulse?.position = () => player.position;

    // Song info changed (an edit or an auto-fix): refresh the notification
    // and home widget if it's the playing song.
    final meta = _meta;
    if (meta != null) {
      _metaWorker = debounce(meta.revision, (_) => refreshCurrentSongNotification(),
          time: const Duration(milliseconds: 400));
    }

    _loadHidden();
    loadSongs().then((_) => _restoreSession());
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (!isLoading.value) refreshLibrary();
      },
      onPause: _saveSession,
    );
  }

  @override
  void onClose() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _metaWorker?.dispose();
    _lifecycle?.dispose();
    _sleepTimer?.cancel();
    _searchDebounce?.cancel();
    _fadeTimer?.cancel();
    if (_handler == null) player.dispose();
    super.onClose();
  }

  // ───────────────────────── engine settings ─────────────────────────

  void _restoreEngine() {
    final saved = _settings?.get('engine');
    if (saved is Map) {
      final cf = saved['crossfade'];
      final sp = saved['speed'];
      final pi = saved['pitch'];
      if (cf is int) crossfadeSeconds.value = cf.clamp(0, 12);
      if (sp is double) speed.value = sp.clamp(0.5, 2.0);
      if (pi is double) pitch.value = pi.clamp(0.5, 2.0);
      gapless.value = saved['gapless'] != false;
    }
    final s = _settings?.get('library.sort');
    if (s is int && s >= 0 && s < SongSort.values.length) {
      sort.value = SongSort.values[s];
    }
    sortDescending.value = _settings?.get('library.sortDesc') == true;
    if (speed.value != 1.0) player.setSpeed(speed.value);
    if (pitch.value != 1.0) _safePitch(pitch.value);
  }

  void _saveEngine() {
    _settings?.put('engine', {
      'crossfade': crossfadeSeconds.value,
      'speed': speed.value,
      'pitch': pitch.value,
      'gapless': gapless.value,
    });
  }

  void setCrossfade(int seconds) {
    crossfadeSeconds.value = seconds.clamp(0, 12);
    if (crossfadeSeconds.value == 0) _setVolumeNow(1);
    _saveEngine();
  }

  void setGapless(bool on) {
    gapless.value = on;
    _saveEngine();
    _refreshNext();
  }

  void setSpeed(double value) {
    speed.value = (value * 20).round() / 20;
    player.setSpeed(speed.value);
    _saveEngine();
  }

  void setPitch(double value) {
    pitch.value = (value * 20).round() / 20;
    _safePitch(pitch.value);
    _saveEngine();
  }

  void _safePitch(double v) {
    try {
      player.setPitch(v);
    } catch (e) {
      debugPrint('Pitch not supported: $e');
    }
  }

  // ───────────────────────── hidden / sort ─────────────────────────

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
    await refreshLibrary(force: true);
  }

  void setSort(SongSort mode) {
    if (sort.value == mode) {
      sortDescending.value = !sortDescending.value;
    } else {
      sort.value = mode;
      sortDescending.value = mode == SongSort.dateAdded;
    }
    _settings?.put('library.sort', sort.value.index);
    _settings?.put('library.sortDesc', sortDescending.value);
    songs.assignAll(sorted(songs));
    _applyFilter();
  }

  String titleOf(SongFile s) => _meta?.displayTitle(s.path, s.name) ?? s.name;
  String artistOf(SongFile s) => _meta?.displayArtist(s.path) ?? 'Unknown Artist';
  String albumOf(SongFile s) => _meta?.displayAlbum(s.path) ?? 'Unknown Album';
  String genreOf(SongFile s) => _meta?.displayGenre(s.path) ?? 'Unknown Genre';
  TrackTags? tagsOf(SongFile s) => _lib?.tags(s.path);

  List<SongFile> sorted(Iterable<SongFile> list, {SongSort? by, bool? desc}) {
    final mode = by ?? sort.value;
    final reverse = desc ?? sortDescending.value;
    String low(String v) => v.toLowerCase();
    int cmp(SongFile a, SongFile b) {
      final r = switch (mode) {
        SongSort.title => low(titleOf(a)).compareTo(low(titleOf(b))),
        SongSort.artist => low(artistOf(a)).compareTo(low(artistOf(b))),
        SongSort.album => low(albumOf(a)).compareTo(low(albumOf(b))),
        SongSort.dateAdded => (tagsOf(a)?.dateAdded ?? 0)
            .compareTo(tagsOf(b)?.dateAdded ?? 0),
        SongSort.duration => (tagsOf(a)?.durationMs ?? 0)
            .compareTo(tagsOf(b)?.durationMs ?? 0),
      };
      return r != 0 ? r : low(titleOf(a)).compareTo(low(titleOf(b)));
    }

    final out = list.toList()..sort(cmp);
    return reverse ? out.reversed.toList() : out;
  }

  /// Album order: disc track number, then title.
  List<SongFile> albumOrder(Iterable<SongFile> list) {
    final out = list.toList()
      ..sort((a, b) {
        final ta = tagsOf(a)?.track ?? 0;
        final tb = tagsOf(b)?.track ?? 0;
        if (ta != tb) return ta.compareTo(tb);
        return titleOf(a).toLowerCase().compareTo(titleOf(b).toLowerCase());
      });
    return out;
  }

  Map<String, List<SongFile>> groupBy(String Function(SongFile) key) {
    final map = <String, List<SongFile>>{};
    for (final s in songs) {
      map.putIfAbsent(key(s), () => []).add(s);
    }
    final keys = map.keys.toList()
      ..sort((a, b) {
        final ua = a.startsWith('Unknown');
        final ub = b.startsWith('Unknown');
        if (ua != ub) return ua ? 1 : -1;
        return a.toLowerCase().compareTo(b.toLowerCase());
      });
    return {for (final k in keys) k: map[k]!};
  }

  // ───────────────────────── session ─────────────────────────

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
      _updateWidget();
    } catch (e) {
      debugPrint('Session restore failed (non-fatal): $e');
    }
  }

  // ───────────────────────── sleep / shuffle all ─────────────────────────

  void setSleepTimer(Duration? after) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    final wasAfterTrack = sleepAfterTrack.value;
    sleepAfterTrack.value = false;
    if (wasAfterTrack) _refreshNext();
    if (after == null) {
      sleepAt.value = null;
      return;
    }
    sleepAt.value = DateTime.now().add(after);
    _sleepTimer = Timer(after, () {
      sleepAt.value = null;
      _fadeTo(0, const Duration(seconds: 4), then: () {
        player.pause();
        _setVolumeNow(1);
      });
    });
  }

  void setSleepAfterTrack() {
    setSleepTimer(null);
    sleepAfterTrack.value = true;
    _refreshNext();
  }

  bool get sleepTimerActive => sleepAt.value != null || sleepAfterTrack.value;

  void shuffleAll([List<SongFile>? from, String source = 'Library']) {
    final pool = from ?? songs;
    if (pool.isEmpty) return;
    shuffleEnabled.value = true;
    final start = pool[_random.nextInt(pool.length)];
    playList(pool, pool.indexOf(start), source);
  }

  // ───────────────────────── library scan ─────────────────────────

  Future<List<SongFile>> _scanLibrary() async {
    final dirs = await _getMusicDirs();
    final found =
        await compute(_scanDirsIsolate, dirs.map((d) => d.path).toList());
    final seen = <String>{};
    return found
        .where((e) => !_hidden.contains(e[1]) && seen.add(e[1]))
        .map((e) => SongFile(path: e[1], name: e[0], ext: e[2]))
        .toList();
  }

  bool _matches(SongFile song, String q) {
    if (song.name.toLowerCase().contains(q)) return true;
    return titleOf(song).toLowerCase().contains(q) ||
        artistOf(song).toLowerCase().contains(q) ||
        albumOf(song).toLowerCase().contains(q);
  }

  void _applyFilter() {
    final q = searchQuery.value.trim().toLowerCase();
    filteredSongs
        .assignAll(q.isEmpty ? songs : songs.where((s) => _matches(s, q)));
  }

  Future<void> refreshLibrary({bool force = false}) async {
    try {
      final scanned = await _scanLibrary();
      final known = songs.map((s) => s.path).toSet();
      final same = scanned.length == songs.length &&
          scanned.every((s) => known.contains(s.path));
      if (same && !force) return;
      await _lib?.refreshTags();
      songs.assignAll(sorted(scanned));
      _applyFilter();
      unawaited(_pruneAfterScan(scanned));
      if (Get.isRegistered<PlaylistController>() && await _hasLibraryAccess()) {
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
    _searchDebounce = Timer(const Duration(milliseconds: 250), _applyFilter);
  }

  List<String> getSearchSuggestions(String query) {
    final q = query.trim().toLowerCase();
    if (q.length < 2) return [];
    return songs
        .where((s) => _matches(s, q))
        .map(titleOf)
        .toSet()
        .take(6)
        .toList();
  }

  Future<void> loadSongs() async {
    isLoading.value = true;
    error.value = '';
    try {
      await _requestPermissions();
      final scanned = await _scanLibrary();
      await _lib?.refreshTags();
      songs.assignAll(sorted(scanned));
      _applyFilter();
      unawaited(_pruneAfterScan(scanned));
    } catch (e) {
      error.value = 'Could not load songs: $e';
    } finally {
      isLoading.value = false;
    }
  }

  // ───────────────────────── queue entry points ─────────────────────────

  Future<void> playSongFile(SongFile song) async {
    final list = List<SongFile>.from(filteredSongs.isNotEmpty ? filteredSongs : songs);
    var start = list.indexWhere((s) => s.path == song.path);
    if (start < 0) {
      list.insert(0, song);
      start = 0;
    }
    await playList(list, start, 'Library');
  }

  Future<void> playList(List<SongFile> list, int startIndex, String source) async {
    if (list.isEmpty) return;
    final safeStart = startIndex.clamp(0, list.length - 1);
    queue.assignAll(list);
    queueSource.value = source;
    queueIndex.value = safeStart;
    _buildShuffleOrder(safeStart);
    _saveQueue();
    await _playCurrentQueueItem();
  }

  Future<void> playFromPlaylist(
          List<SongFile> playlistSongs, int startIndex, String playlistName) =>
      playList(playlistSongs, startIndex, playlistName);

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
    _refreshNext();
  }

  void addToPlayNext(SongFile song) {
    if (queue.isEmpty) {
      playList([song], 0, 'Library');
      return;
    }
    final currentPath = currentSong?.path;
    if (song.path == currentPath) {
      _toast('NOW PLAYING', titleOf(song));
      return;
    }

    final newQueue = queue.where((s) => s.path != song.path).toList();
    final currentIdx = newQueue.indexWhere((s) => s.path == currentPath);
    newQueue.insert(currentIdx + 1, song);
    _updateQueue(newQueue, playNextPath: song.path);
    _toast('UP NEXT', titleOf(song));
  }

  void addToQueueEnd(SongFile song) {
    if (queue.isEmpty) {
      playList([song], 0, 'Library');
      return;
    }
    if (queue.any((s) => s.path == song.path)) {
      _toast('ALREADY QUEUED', titleOf(song));
      return;
    }
    _updateQueue([...queue, song]);
    _toast('QUEUED', titleOf(song));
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

  void clearUpcoming() {
    final current = currentSong;
    if (current == null) return;
    _updateQueue([current]);
  }

  void _toast(String title, String body) {
    if (Get.context == null) return;
    Get.snackbar(title, body,
        backgroundColor: AppTheme.surfaceHi,
        colorText: AppTheme.ink,
        borderColor: AppTheme.primary,
        borderWidth: 1,
        borderRadius: 0,
        duration: const Duration(seconds: 2),
        snackPosition: SnackPosition.BOTTOM);
  }

  // ───────────────────────── playback engine ─────────────────────────

  MediaItem _mediaItemFor(SongFile song, {String? art}) {
    final custom = _meta?.artImagePath(song.path);
    final artPath =
        custom != null && File(custom).existsSync() ? custom : art;
    return MediaItem(
      id: song.path,
      title: titleOf(song),
      artist: artistOf(song),
      album: albumOf(song),
      artUri: artPath != null ? Uri.file(artPath) : null,
    );
  }

  Future<void> _publishNowPlaying(SongFile song) async {
    unawaited(_pulse?.setSong(song.path));
    final handler = _handler;
    handler?.setCurrent(_mediaItemFor(song));
    _updateWidget();
    final art = await _lib?.artwork(song.path);
    if (art != null && currentSong?.path == song.path) {
      handler?.setCurrent(_mediaItemFor(song, art: art));
      _updateWidget(art: art);
    }
  }

  AudioSource _source(SongFile song) =>
      AudioSource.file(song.path, tag: song.path);

  /// What plays after the current song when it ends on its own.
  SongFile? _peekNext() {
    if (queue.isEmpty || !gapless.value) return null;
    if (sleepAfterTrack.value || loopMode.value == LoopMode.one) return null;
    if (shuffleEnabled.value) {
      if (_shufflePos < _shuffleOrder.length - 1) {
        final i = _shuffleOrder[_shufflePos + 1];
        return i < queue.length ? queue[i] : null;
      }
      return null;
    }
    final i = queueIndex.value;
    if (i < queue.length - 1) return queue[i + 1];
    if (loopMode.value == LoopMode.all && queue.length > 1) return queue[0];
    return null;
  }

  Future<void> _playCurrentQueueItem({Duration? startAt}) async {
    final song = currentSong;
    if (song == null) return;
    final token = ++_playToken;
    _pendingStart = null;
    _cancelFade();
    _setVolumeNow(1);
    position.value = startAt ?? Duration.zero;
    _playCounter.reset(
        resumed: resumedPath(song.path, startAt, duration.value));

    final next = _peekNext();
    _nextPath = next?.path;
    final playlist = ConcatenatingAudioSource(
      useLazyPreparation: true,
      children: [_source(song), if (next != null) _source(next)],
    );
    _playlist = playlist;
    unawaited(_publishNowPlaying(song));

    try {
      await player.setAudioSource(playlist,
          initialIndex: 0, initialPosition: startAt);
      if (token != _playToken) return;
      await player.setLoopMode(
          loopMode.value == LoopMode.one ? ja.LoopMode.one : ja.LoopMode.off);
      unawaited(player.play());
      error.value = '';
      _saveSession();
    } on PlayerInterruptedException {
      return;
    } catch (e) {
      debugPrint('Playback error: $e');
      if (token != _playToken) return;
      error.value = 'Cannot play: ${song.name}';
      _toast('PLAYBACK ERROR', error.value);
    }
  }

  /// Re-aligns the preloaded "next" slot after queue / mode changes.
  Future<void> _refreshNext() async {
    final playlist = _playlist;
    if (playlist == null || _pendingStart != null) return;
    final want = _peekNext();
    if (want?.path == _nextPath) return;
    try {
      if ((player.currentIndex ?? 0) != 0) return;
      if (playlist.length > 1) await playlist.removeRange(1, playlist.length);
      _nextPath = null;
      if (want != null && identical(playlist, _playlist)) {
        await playlist.add(_source(want));
        _nextPath = want.path;
      }
    } catch (e) {
      debugPrint('Next-slot refresh failed (non-fatal): $e');
    }
  }

  /// Player rolled into the preloaded song without a gap.
  Future<void> _onSourceIndex(int? index) async {
    final playlist = _playlist;
    if (index == null || index == 0 || playlist == null || _advancing) return;
    _advancing = true;
    try {
      final expected = _nextPath;
      _advancePointer();
      final song = currentSong;
      if (song == null || song.path != expected) {
        await _playCurrentQueueItem();
        return;
      }
      _nextPath = null;
      position.value = Duration.zero;
      _playCounter.reset();
      unawaited(_publishNowPlaying(song));
      _saveSession();
      _fadeIn();
      if (identical(playlist, _playlist) && playlist.length > 1) {
        await playlist.removeAt(0);
      }
      await _refreshNext();
    } catch (e) {
      debugPrint('Gapless advance failed: $e');
    } finally {
      _advancing = false;
    }
  }

  void _advancePointer() {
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
  }

  // ── fades ──

  void _onPosition(Duration p) {
    if (_pendingStart != null) return;
    final playing = currentSong;
    // currentSong flips on a skip before the new source loads; only credit
    // the song whose audio is actually producing this position.
    if (playing != null &&
        player.currentIndex == 0 &&
        player.sequenceState?.currentSource?.tag == playing.path) {
      final counted = _playCounter.onPosition(
          playing.path, p, player.duration ?? Duration.zero);
      if (counted != null) _listening?.recordPlay(counted);
    }
    final now = DateTime.now();
    if (now.difference(_lastPositionUpdate).inMilliseconds >= 200) {
      position.value = p;
      _lastPositionUpdate = now;
    }
    if (now.difference(_lastSessionSave).inSeconds >= 15) _saveSession();

    final fade = crossfadeSeconds.value;
    if (fade <= 0) return;
    final total = player.duration;
    if (total == null || total.inSeconds < fade * 3) return;
    final remaining = total - p;
    final window = Duration(seconds: fade);
    final hasNext = loopMode.value != LoopMode.one &&
        !sleepAfterTrack.value &&
        (_nextPath != null || _hasNextInOrder || loopMode.value == LoopMode.all);
    if (!_fadingOut && hasNext && player.playing && remaining <= window &&
        remaining > Duration.zero) {
      _fadingOut = true;
      _fadeTo(0, remaining);
    } else if (_fadingOut && remaining > window + const Duration(seconds: 1)) {
      _fadingOut = false;
      _cancelFade();
      _setVolumeNow(1);
    }
  }

  void _fadeIn() {
    _fadingOut = false;
    final fade = crossfadeSeconds.value;
    if (fade <= 0) {
      _setVolumeNow(1);
      return;
    }
    _setVolumeNow(0);
    _fadeTo(1, Duration(seconds: fade));
  }

  void _fadeTo(double target, Duration over, {VoidCallback? then}) {
    _cancelFade();
    final start = player.volume;
    final steps = max(1, over.inMilliseconds ~/ 50);
    var i = 0;
    _fadeTimer = Timer.periodic(const Duration(milliseconds: 50), (t) {
      i++;
      final v = start + (target - start) * (i / steps);
      player.setVolume(v.clamp(0.0, 1.0));
      if (i >= steps) {
        t.cancel();
        then?.call();
      }
    });
  }

  void _cancelFade() {
    _fadeTimer?.cancel();
    _fadeTimer = null;
  }

  void _setVolumeNow(double v) {
    if (player.volume != v) player.setVolume(v);
  }

  // ── equalizer / widget ──

  Future<void> _initEqualizer(int sessionId) async {
    try {
      if (!Get.isRegistered<EqualizerController>()) return;
      await Get.find<EqualizerController>().init(sessionId);
    } catch (e) {
      debugPrint('EQ init error (non-fatal): $e');
    }
  }

  void refreshCurrentSongNotification() {
    final song = currentSong;
    if (song != null) _publishNowPlaying(song);
  }

  Future<void> _updateWidget({String? art}) async {
    if (kIsWeb || !Platform.isAndroid) return;
    final song = currentSong;
    final custom = song == null ? null : _meta?.artImagePath(song.path);
    final artPath = custom != null && File(custom).existsSync()
        ? custom
        : art ?? (song == null ? null : await _lib?.artwork(song.path));
    final args = {
      'title': song == null ? 'Nothing playing' : titleOf(song),
      'artist': song == null ? 'Tap to open' : artistOf(song),
      'playing': player.playing,
      'art': artPath,
    };
    final key = args.toString();
    if (key == _widgetState) return;
    _widgetState = key;
    try {
      await _widgetChannel.invokeMethod('update', args);
    } catch (_) {}
  }

  // ───────────────────────── transport ─────────────────────────

  bool get _hasNextInOrder => shuffleEnabled.value
      ? _shufflePos < _shuffleOrder.length - 1
      : queueIndex.value < queue.length - 1;

  void _onTrackComplete() {
    if (_advancing) return;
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
      _advancePointer();
      _playCurrentQueueItem().then((_) => _fadeIn());
    } else {
      _stopAtEndOfQueue();
    }
  }

  Future<void> _stopAtEndOfQueue() async {
    await player.pause();
    await player.seek(Duration.zero);
    _setVolumeNow(1);
    position.value = Duration.zero;
  }

  void playNext() {
    if (queue.isEmpty) return;
    _advancePointer();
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
      if (player.processingState == ProcessingState.idle &&
          currentSong != null) {
        _playCurrentQueueItem(startAt: position.value);
        return;
      }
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
    player.setLoopMode(
        loopMode.value == LoopMode.one ? ja.LoopMode.one : ja.LoopMode.off);
    _saveSession();
    _refreshNext();
  }

  void toggleShuffle() {
    shuffleEnabled.value = !shuffleEnabled.value;
    if (shuffleEnabled.value) _buildShuffleOrder(queueIndex.value);
    _saveSession();
    _refreshNext();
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

  /// Songs that would play next, in order (for the queue screen).
  List<SongFile> get upNext {
    if (queue.isEmpty) return const [];
    if (shuffleEnabled.value && _shuffleOrder.isNotEmpty) {
      return [
        for (var i = _shufflePos + 1; i < _shuffleOrder.length; i++)
          if (_shuffleOrder[i] < queue.length) queue[_shuffleOrder[i]]
      ];
    }
    return queue.sublist(min(queueIndex.value + 1, queue.length));
  }

  // ───────────────────────── storage ─────────────────────────

  /// Without storage permission Android hides music files from the app, so
  /// they look deleted. Never forget anything unless access is granted.
  Future<bool> _hasLibraryAccess() async =>
      await Permission.audio.isGranted || await Permission.storage.isGranted;

  Future<void> _pruneAfterScan(List<SongFile> scanned) async {
    try {
      if (!await _hasLibraryAccess()) return;
      final paths = scanned.map((s) => s.path).toSet();
      await _listening?.pruneMissing(paths);
      await _lib?.waveCache?.dropExcept(paths);
    } catch (e) {
      debugPrint('Prune after scan failed (non-fatal): $e');
    }
  }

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
