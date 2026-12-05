import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/models/song_metadata.dart';
import '../../../core/services/metadata_service.dart';
import '../controllers/player_controller.dart';
import '../../playlist/controllers/playlist_controller.dart';
import '../../equalizer/screens/equalizer_screen.dart';
import '../../../lyrics/lyrics_store.dart';
import '../../../lyrics/screens/lyrics_sync_screen.dart';

class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});
  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PlayerController>();
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.keyboard_arrow_down_rounded,
              color: Colors.white70, size: 32),
          onPressed: () => Get.back(),
        ),
        actions: [
          Obx(() => IconButton(
                icon: Icon(Icons.bedtime_rounded,
                    color: ctrl.sleepTimerActive
                        ? AppTheme.primary
                        : Colors.white54),
                tooltip: 'Sleep timer',
                onPressed: () => _showSleepTimer(context, ctrl),
              )),
          IconButton(
            icon: const Icon(Icons.equalizer_rounded, color: Colors.white54),
            tooltip: 'Equalizer',
            onPressed: () => Get.to(() => const EqualizerScreen()),
          ),
          Obx(() => ctrl.currentSong != null
              ? IconButton(
                  icon: const Icon(Icons.playlist_add_rounded,
                      color: Colors.white54),
                  tooltip: 'Add to playlist',
                  onPressed: () =>
                      _showAddToPlaylist(context, ctrl.currentSong!.path),
                )
              : const SizedBox.shrink()),
        ],
        title: TabBar(
          controller: _tabCtrl,
          tabs: const [Tab(text: 'Now Playing'), Tab(text: 'Queue')],
          labelColor: AppTheme.primary,
          unselectedLabelColor: Colors.white38,
          indicatorColor: AppTheme.primary,
          indicatorSize: TabBarIndicatorSize.label,
          dividerColor: Colors.transparent,
        ),
      ),
      body: TabBarView(
        controller: _tabCtrl,
        children: [
          _PlayerTab(
              ctrl: ctrl,
              onAddToPlaylist: (p) => _showAddToPlaylist(context, p)),
          _QueueTab(ctrl: ctrl),
        ],
      ),
    );
  }

  void _showSleepTimer(BuildContext context, PlayerController ctrl) {
    ListTile option(String label, VoidCallback onTap, {IconData? icon}) {
      return ListTile(
        leading: Icon(icon ?? Icons.timer_outlined, color: Colors.white54),
        title: Text(label, style: const TextStyle(color: Colors.white)),
        onTap: () {
          onTap();
          Navigator.of(context).pop();
        },
      );
    }

    final until = ctrl.sleepAt.value;
    final status = ctrl.sleepAfterTrack.value
        ? 'Stops when this song ends'
        : until != null
            ? 'Stops in ${until.difference(DateTime.now()).inMinutes + 1} min'
            : 'Stop the music after a while';

    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (_) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(height: 16),
            const Text('Sleep timer',
                style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                    fontSize: 16)),
            const SizedBox(height: 4),
            Text(status,
                style: const TextStyle(color: Colors.white38, fontSize: 12)),
            const SizedBox(height: 8),
            for (final minutes in const [15, 30, 45, 60])
              option('$minutes minutes',
                  () => ctrl.setSleepTimer(Duration(minutes: minutes))),
            option('End of this song', ctrl.setSleepAfterTrack,
                icon: Icons.music_note_rounded),
            if (ctrl.sleepTimerActive)
              option('Turn off', () => ctrl.setSleepTimer(null),
                  icon: Icons.timer_off_outlined),
            const SizedBox(height: 8),
          ]),
        ),
      ),
    );
  }

  void _showAddToPlaylist(BuildContext context, String songPath) {
    final plCtrl = Get.find<PlaylistController>();
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      isScrollControlled: true,
      builder: (_) => Obx(() => SafeArea(
              child: SingleChildScrollView(
                  child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2))),
              const SizedBox(height: 16),
              const Text('Add to playlist',
                  style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                      fontSize: 16)),
              const SizedBox(height: 8),
              if (plCtrl.playlists.isEmpty)
                const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('No playlists yet.',
                        style: TextStyle(color: Colors.white38)))
              else
                ...plCtrl.playlists.map((pl) => ListTile(
                      leading: const Icon(Icons.playlist_play_rounded,
                          color: AppTheme.primary),
                      title: Text(pl.name,
                          style: const TextStyle(color: Colors.white)),
                      subtitle: Text('${pl.songPaths.length} songs',
                          style: const TextStyle(
                              color: Colors.white38, fontSize: 12)),
                      onTap: () {
                        plCtrl.addSongToPlaylist(pl.id, songPath);
                        Get.back();
                        Get.snackbar('Added', 'Song added to ${pl.name}',
                            backgroundColor: AppTheme.surface,
                            colorText: Colors.white,
                            duration: const Duration(seconds: 2),
                            snackPosition: SnackPosition.BOTTOM);
                      },
                    )),
              const SizedBox(height: 16),
            ],
          )))),
    );
  }
}

class _PlayerTab extends StatefulWidget {
  final PlayerController ctrl;
  final Function(String) onAddToPlaylist;
  const _PlayerTab({required this.ctrl, required this.onAddToPlaylist});

  @override
  State<_PlayerTab> createState() => _PlayerTabState();
}

class _PlayerTabState extends State<_PlayerTab> {
  final PageController _pageCtrl = PageController();
  bool _showingLyrics = false;

  void _toggleLyrics() {
    _pageCtrl.animateToPage(_showingLyrics ? 0 : 1,
        duration: const Duration(milliseconds: 350), curve: Curves.easeInOut);
    setState(() => _showingLyrics = !_showingLyrics);
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      if (widget.ctrl.currentSong == null) {
        return const Center(
            child: Text('Nothing playing',
                style: TextStyle(color: Colors.white38)));
      }
      final song = widget.ctrl.currentSong!;
      SongMetadata? meta;
      try {
        meta = Get.find<MetadataService>().get(song.path);
      } catch (_) {}

      return Column(children: [
        Expanded(
          child: PageView(
            controller: _pageCtrl,
            onPageChanged: (i) => setState(() => _showingLyrics = i == 1),
            children: [
              _PlayerPage(
                  ctrl: widget.ctrl,
                  song: song,
                  meta: meta,
                  onAddToPlaylist: widget.onAddToPlaylist),
              _LyricsPage(
                  key: ValueKey(song.path), ctrl: widget.ctrl, song: song),
            ],
          ),
        ),
        _SeekBar(ctrl: widget.ctrl),
        const SizedBox(height: 4),
        _Controls(ctrl: widget.ctrl),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: _toggleLyrics,
          icon: Icon(
            _showingLyrics ? Icons.music_note_rounded : Icons.lyrics_rounded,
            size: 16,
            color: _showingLyrics ? AppTheme.primary : Colors.white38,
          ),
          label: Text(
            _showingLyrics ? 'Back to player' : 'Lyrics',
            style: TextStyle(
                color: _showingLyrics ? AppTheme.primary : Colors.white38,
                fontSize: 13),
          ),
        ),
        const SizedBox(height: 12),
      ]);
    });
  }
}

class _PlayerPage extends StatelessWidget {
  final PlayerController ctrl;
  final SongFile song;
  final SongMetadata? meta;
  final Function(String) onAddToPlaylist;
  const _PlayerPage(
      {required this.ctrl,
      required this.song,
      required this.meta,
      required this.onAddToPlaylist});

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(40, 16, 40, 8),
          child: Center(
            child: AspectRatio(
                aspectRatio: 1, child: _AlbumArtWidget(song: song, meta: meta)),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Row(children: [
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                meta?.customTitle?.isNotEmpty == true
                    ? meta!.customTitle!
                    : song.name,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 4),
              Text(
                meta?.customArtist?.isNotEmpty == true
                    ? meta!.customArtist!
                    : 'Unknown Artist',
                style: const TextStyle(color: Colors.white60, fontSize: 14),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                meta?.customAlbum?.isNotEmpty == true
                    ? meta!.customAlbum!
                    : song.ext.toUpperCase(),
                style: const TextStyle(color: Colors.white38, fontSize: 12),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ]),
          ),
          IconButton(
            icon:
                const Icon(Icons.edit_rounded, color: Colors.white30, size: 20),
            onPressed: () => showModalBottomSheet(
              context: context,
              isScrollControlled: true,
              backgroundColor: Colors.transparent,
              builder: (_) => EditMetadataSheet(song: song),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 16),
    ]);
  }
}

class _AlbumArtWidget extends StatelessWidget {
  final SongFile song;
  final SongMetadata? meta;
  const _AlbumArtWidget({required this.song, required this.meta});

  @override
  Widget build(BuildContext context) {
    final artPath = meta?.artImagePath;
    final hasArt = artPath != null && File(artPath).existsSync();
    return GestureDetector(
      onLongPress: () => showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => EditMetadataSheet(song: song),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 300),
        child: Container(
          key: ValueKey(artPath ?? 'placeholder'),
          clipBehavior: Clip.hardEdge,
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(24),
            border: Border.all(
                color: hasArt
                    ? Colors.white12
                    : AppTheme.primary.withValues(alpha: 0.3)),
            boxShadow: [
              BoxShadow(
                  color: AppTheme.primary.withValues(alpha: hasArt ? 0.1 : 0.2),
                  blurRadius: 40,
                  offset: const Offset(0, 8))
            ],
          ),
          child: hasArt
              ? Image.file(File(artPath),
                  cacheWidth: 720,
                  fit: BoxFit.cover,
                  width: double.infinity,
                  height: double.infinity)
              : Center(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.music_note_rounded,
                      color: AppTheme.primary, size: 80),
                  const SizedBox(height: 8),
                  Text('Long-press to add art',
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.2),
                          fontSize: 11)),
                ])),
        ),
      ),
    );
  }
}

enum _LyricsState { idle, fetching, loaded, notFound, error }

class _LyricsPage extends StatefulWidget {
  final PlayerController ctrl;
  final SongFile song;
  const _LyricsPage({super.key, required this.ctrl, required this.song});

  @override
  State<_LyricsPage> createState() => _LyricsPageState();
}

class _LyricsPageState extends State<_LyricsPage> {
  List<LrcLine> _lines = [];
  List<GlobalKey> _lineKeys = [];
  String? _plainText;
  _LyricsState _state = _LyricsState.idle;
  int _loadToken = 0;
  int? _scrolledToIdx;
  final ScrollController _scrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final token = ++_loadToken;
    final song = widget.song;
    setState(() {
      _state = _LyricsState.fetching;
      _lines = [];
      _lineKeys = [];
      _plainText = null;
      _scrolledToIdx = null;
    });

    try {
      var content = await readLocalLyrics(song.path);
      if (content == null) {
        String title = song.name;
        String? artist;
        final m = Get.find<MetadataService>().get(song.path);
        if (m?.customTitle?.isNotEmpty == true) title = m!.customTitle!;
        if (m?.customArtist?.isNotEmpty == true) artist = m!.customArtist!;
        final d = widget.ctrl.duration.value;

        content = await fetchLyrics(
            title: title,
            artist: artist,
            durationSeconds: d.inSeconds > 0 ? d.inSeconds : null);
        if (content != null && content.trim().isNotEmpty) {
          try {
            await saveLyrics(song.path, content);
          } catch (_) {}
        }
      }
      if (!mounted || token != _loadToken) return;

      if (content == null || content.trim().isEmpty) {
        setState(() => _state = _LyricsState.notFound);
        return;
      }

      final parsed = parseLrc(content);
      final text = content.trim();
      setState(() {
        if (parsed.isNotEmpty) {
          _lines = parsed;
          _lineKeys = List.generate(parsed.length, (_) => GlobalKey());
        } else {
          _plainText = text;
        }
        _state = _LyricsState.loaded;
      });
    } catch (_) {
      if (!mounted || token != _loadToken) return;
      setState(() => _state = _LyricsState.error);
    }
  }

  int _activeIdx(Duration pos) {
    int active = -1;
    for (int i = 0; i < _lines.length; i++) {
      if (_lines[i].time > pos) break;
      active = i;
    }
    return active;
  }

  void _autoScroll(int idx) {
    if (!mounted || idx < 0 || idx >= _lineKeys.length) return;
    final lineContext = _lineKeys[idx].currentContext;
    if (lineContext != null) {
      Scrollable.ensureVisible(lineContext,
          alignment: 0.5,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut);
      return;
    }
    if (!_scrollCtrl.hasClients) return;
    final position = _scrollCtrl.position;
    if (!position.hasContentDimensions) return;
    final estimate = (idx * 56.0) - (position.viewportDimension / 2) + 28;
    _scrollCtrl.jumpTo(estimate.clamp(0.0, position.maxScrollExtent));
    _scrolledToIdx = null;
  }

  Future<void> _openSyncStudio() async {
    await Get.to(() => LyricsSyncScreen(song: widget.song));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final currentSong = widget.ctrl.currentSong;
      if (currentSong == null || currentSong.path != widget.song.path) {
        return const Center(
            child: CircularProgressIndicator(color: AppTheme.primary));
      }

      if (_state == _LyricsState.idle || _state == _LyricsState.fetching) {
        return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          const CircularProgressIndicator(color: AppTheme.primary),
          const SizedBox(height: 20),
          Text(
              _state == _LyricsState.fetching
                  ? 'Finding lyrics...'
                  : 'Loading...',
              style: const TextStyle(color: Colors.white38, fontSize: 14)),
        ]));
      }

      if (_state == _LyricsState.notFound) {
        return Center(
            child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lyrics_rounded, color: Colors.white12, size: 64),
            const SizedBox(height: 16),
            const Text('No lyrics found',
                style: TextStyle(
                    color: Colors.white38,
                    fontSize: 18,
                    fontWeight: FontWeight.w600)),
            const SizedBox(height: 10),
            const Text(
                'Couldn\'t find lyrics online.\nSync them in the Sync Studio.',
                style:
                    TextStyle(color: Colors.white24, fontSize: 13, height: 1.6),
                textAlign: TextAlign.center),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _openSyncStudio,
              icon: const Icon(Icons.tune_rounded, size: 16),
              label: const Text('Open Sync Studio'),
              style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10))),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded,
                  size: 16, color: AppTheme.primary),
              label: const Text('Try again',
                  style: TextStyle(color: AppTheme.primary)),
              style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: AppTheme.primary)),
            ),
          ]),
        ));
      }

      if (_state == _LyricsState.error) {
        return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.wifi_off_rounded, color: Colors.white24, size: 56),
          const SizedBox(height: 16),
          const Text('Couldn\'t load lyrics',
              style: TextStyle(color: Colors.white38, fontSize: 16)),
          const SizedBox(height: 20),
          OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded,
                size: 16, color: AppTheme.primary),
            label:
                const Text('Retry', style: TextStyle(color: AppTheme.primary)),
            style: OutlinedButton.styleFrom(
                side: const BorderSide(color: AppTheme.primary)),
          ),
        ]));
      }

      if (_lines.isEmpty && _plainText != null) {
        return SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: Text(_plainText!,
              style: const TextStyle(
                  color: Colors.white70, fontSize: 16, height: 1.8)),
        );
      }

      final pos = widget.ctrl.position.value;
      final activeIdx = _activeIdx(pos);
      if (activeIdx != _scrolledToIdx) {
        _scrolledToIdx = activeIdx;
        WidgetsBinding.instance
            .addPostFrameCallback((_) => _autoScroll(activeIdx));
      }

      return ListView.builder(
        controller: _scrollCtrl,
        padding: EdgeInsets.symmetric(
            horizontal: 24, vertical: MediaQuery.of(context).size.height * 0.3),
        itemCount: _lines.length,
        itemBuilder: (_, i) {
          final isActive = i == activeIdx;
          final isPast = i < activeIdx;
          return GestureDetector(
            key: _lineKeys[i],
            onTap: () => widget.ctrl.seekTo(_lines[i].time),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
              child: Text(
                _lines[i].text.isEmpty ? '♪' : _lines[i].text,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: isActive ? 22 : 16,
                  fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                  color: isActive
                      ? Colors.white
                      : isPast
                          ? Colors.white24
                          : Colors.white54,
                  height: 1.4,
                ),
              ),
            ),
          );
        },
      );
    });
  }
}

class _SeekBar extends StatefulWidget {
  final PlayerController ctrl;
  const _SeekBar({required this.ctrl});
  @override
  State<_SeekBar> createState() => _SeekBarState();
}

class _SeekBarState extends State<_SeekBar> {
  double? _drag;
  String _fmt(Duration d) =>
      '${d.inMinutes.remainder(60).toString().padLeft(2, '0')}:${d.inSeconds.remainder(60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final dur = widget.ctrl.duration.value.inSeconds.toDouble();
      final pos = _drag ?? widget.ctrl.position.value.inSeconds.toDouble();
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(children: [
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
              overlayShape: SliderComponentShape.noOverlay,
              activeTrackColor: AppTheme.primary,
              inactiveTrackColor: Colors.white12,
              thumbColor: AppTheme.primary,
            ),
            child: Slider(
              value: pos.clamp(0, dur <= 0 ? 1 : dur),
              max: dur <= 0 ? 1 : dur,
              onChangeStart: (v) => setState(() => _drag = v),
              onChanged: dur > 0 ? (v) => setState(() => _drag = v) : null,
              onChangeEnd: (v) {
                widget.ctrl.seek(v);
                setState(() => _drag = null);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                      _fmt(_drag != null
                          ? Duration(seconds: _drag!.toInt())
                          : widget.ctrl.position.value),
                      style:
                          const TextStyle(color: Colors.white38, fontSize: 12)),
                  Text(_fmt(widget.ctrl.duration.value),
                      style:
                          const TextStyle(color: Colors.white38, fontSize: 12)),
                ]),
          ),
        ]),
      );
    });
  }
}

class _Controls extends StatelessWidget {
  final PlayerController ctrl;
  const _Controls({required this.ctrl});

  @override
  Widget build(BuildContext context) {
    return Obx(() => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child:
              Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            IconButton(
              icon: Icon(Icons.shuffle_rounded,
                  color: ctrl.shuffleEnabled.value
                      ? AppTheme.primary
                      : Colors.white38,
                  size: 24),
              onPressed: ctrl.toggleShuffle,
            ),
            IconButton(
                icon: const Icon(Icons.skip_previous_rounded,
                    color: Colors.white, size: 36),
                onPressed: ctrl.playPrev),
            Container(
              width: 68,
              height: 68,
              decoration: BoxDecoration(
                  color: AppTheme.primary,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                        color: AppTheme.primary.withValues(alpha: 0.4),
                        blurRadius: 20,
                        spreadRadius: 2)
                  ]),
              child: IconButton(
                icon: Icon(
                    ctrl.isPlaying.value
                        ? Icons.pause_rounded
                        : Icons.play_arrow_rounded,
                    color: Colors.white,
                    size: 36),
                onPressed: ctrl.togglePlay,
                padding: EdgeInsets.zero,
              ),
            ),
            IconButton(
                icon: const Icon(Icons.skip_next_rounded,
                    color: Colors.white, size: 36),
                onPressed: ctrl.playNext),
            IconButton(
              icon: Icon(
                  ctrl.loopMode.value == LoopMode.one
                      ? Icons.repeat_one_rounded
                      : Icons.repeat_rounded,
                  color: ctrl.loopMode.value != LoopMode.none
                      ? AppTheme.primary
                      : Colors.white38,
                  size: 24),
              onPressed: ctrl.cycleLoopMode,
            ),
          ]),
        ));
  }
}

class _QueueTab extends StatefulWidget {
  final PlayerController ctrl;
  const _QueueTab({required this.ctrl});

  @override
  State<_QueueTab> createState() => _QueueTabState();
}

class _QueueTabState extends State<_QueueTab> {
  final ScrollController _scrollCtrl = ScrollController();
  String? _scrolledFor;

  @override
  void dispose() {
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToCurrentSong(int idx) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollCtrl.hasClients) return;
      if (!_scrollCtrl.position.hasContentDimensions) return;
      const itemHeight = 68.0;
      final target = (idx * itemHeight) -
          (_scrollCtrl.position.viewportDimension / 2) +
          (itemHeight / 2);
      _scrollCtrl.animateTo(
        target.clamp(0, _scrollCtrl.position.maxScrollExtent),
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final ctrl = widget.ctrl;
      if (ctrl.queue.isEmpty) {
        return const Center(
            child: Text('Queue is empty',
                style: TextStyle(color: Colors.white38)));
      }

      final isShuffle = ctrl.shuffleEnabled.value;
      final currentQueueIdx = ctrl.queueIndex.value;
      final currentSong =
          currentQueueIdx >= 0 && currentQueueIdx < ctrl.queue.length
              ? ctrl.queue[currentQueueIdx]
              : null;

      final List<({SongFile song, int queueIdx, bool isPlayed})> displayList;

      if (isShuffle && ctrl.shuffleOrder.isNotEmpty) {
        final order = ctrl.shuffleOrder;
        final pos = ctrl.shufflePos;
        displayList = [
          if (pos < order.length && order[pos] < ctrl.queue.length)
            (
              song: ctrl.queue[order[pos]],
              queueIdx: order[pos],
              isPlayed: false
            ),
          for (int i = pos + 1; i < order.length; i++)
            if (order[i] < ctrl.queue.length)
              (song: ctrl.queue[order[i]], queueIdx: order[i], isPlayed: false),
          for (int i = pos - 1; i >= 0; i--)
            if (order[i] < ctrl.queue.length)
              (song: ctrl.queue[order[i]], queueIdx: order[i], isPlayed: true),
        ];
      } else {
        displayList = [
          for (int i = 0; i < ctrl.queue.length; i++)
            (song: ctrl.queue[i], queueIdx: i, isPlayed: i < currentQueueIdx),
        ];
      }

      final displayCurrentIdx =
          isShuffle && ctrl.shuffleOrder.isNotEmpty ? 0 : currentQueueIdx;
      final scrollTarget = '${currentSong?.path}|$isShuffle';
      if (scrollTarget != _scrolledFor) {
        _scrolledFor = scrollTarget;
        _scrollToCurrentSong(displayCurrentIdx);
      }

      return Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
          child: Row(children: [
            Flexible(
              child: Text(
                '${ctrl.queue.length} songs · ${ctrl.queueSource.value}'
                '${isShuffle ? ' · Shuffle' : ''}',
                style: const TextStyle(color: Colors.white54, fontSize: 13),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            ),
            const SizedBox(width: 8),
            if (!isShuffle)
              const Text('Hold to reorder',
                  style: TextStyle(color: Colors.white24, fontSize: 12)),
          ]),
        ),
        Expanded(
          child: isShuffle
              ? ListView.builder(
                  controller: _scrollCtrl,
                  itemCount: displayList.length,
                  itemExtent: 68,
                  itemBuilder: (_, i) {
                    final entry = displayList[i];
                    final isCurrent = i == 0 && ctrl.shuffleOrder.isNotEmpty;
                    return _queueTile(
                      song: entry.song,
                      displayIndex: i,
                      queueIdx: entry.queueIdx,
                      isCurrent: isCurrent,
                      isPlayed: entry.isPlayed,
                      ctrl: ctrl,
                    );
                  },
                )
              : ReorderableListView.builder(
                  scrollController: _scrollCtrl,
                  itemCount: displayList.length,
                  onReorder: ctrl.reorderQueue,
                  proxyDecorator: (child, _, __) =>
                      Material(color: Colors.transparent, child: child),
                  itemBuilder: (_, i) {
                    final entry = displayList[i];
                    final isCurrent = entry.queueIdx == currentQueueIdx;
                    return _queueTile(
                      key: ValueKey(entry.song.path + i.toString()),
                      song: entry.song,
                      displayIndex: i,
                      queueIdx: entry.queueIdx,
                      isCurrent: isCurrent,
                      isPlayed: entry.isPlayed,
                      ctrl: ctrl,
                    );
                  },
                ),
        ),
      ]);
    });
  }

  Widget _queueTile({
    Key? key,
    required SongFile song,
    required int displayIndex,
    required int queueIdx,
    required bool isCurrent,
    required bool isPlayed,
    required PlayerController ctrl,
  }) {
    final meta = Get.find<MetadataService>();
    final artist = meta.displayArtist(song.path);
    return SizedBox(
      key: key ?? ValueKey(song.path + displayIndex.toString()),
      height: 68,
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
        leading: Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: isCurrent
                ? AppTheme.primary.withValues(alpha: 0.2)
                : isPlayed
                    ? Colors.white.withValues(alpha: 0.03)
                    : Colors.white.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Obx(() => isCurrent && ctrl.isPlaying.value
              ? const Icon(Icons.equalizer_rounded,
                  color: AppTheme.primary, size: 16)
              : Center(
                  child: Text('${displayIndex + 1}',
                      style: TextStyle(
                          color: isCurrent
                              ? AppTheme.primary
                              : isPlayed
                                  ? Colors.white12
                                  : Colors.white30,
                          fontSize: 12,
                          fontWeight: FontWeight.bold)))),
        ),
        title: Text(meta.displayTitle(song.path, song.name),
            style: TextStyle(
              color: isCurrent
                  ? AppTheme.primary
                  : isPlayed
                      ? Colors.white24
                      : Colors.white,
              fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
              fontSize: 13,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis),
        subtitle: Text(
            artist == 'Unknown Artist' ? song.ext.toUpperCase() : artist,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: isPlayed ? Colors.white12 : Colors.white24,
                fontSize: 11)),
        trailing: isCurrent
            ? const Icon(Icons.volume_up_rounded,
                color: AppTheme.primary, size: 16)
            : IconButton(
                icon: const Icon(Icons.close_rounded,
                    color: Colors.white24, size: 18),
                onPressed: () => ctrl.removeFromQueue(queueIdx),
                padding: EdgeInsets.zero,
              ),
        onTap: () => ctrl.playByQueueIndex(queueIdx),
      ),
    );
  }
}

class EditMetadataSheet extends StatefulWidget {
  final SongFile song;
  const EditMetadataSheet({super.key, required this.song});

  @override
  State<EditMetadataSheet> createState() => _EditMetadataSheetState();
}

class _EditMetadataSheetState extends State<EditMetadataSheet> {
  late TextEditingController _titleCtrl;
  late TextEditingController _artistCtrl;
  late TextEditingController _albumCtrl;
  String? _artPath;
  String? _savedArtPath;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    SongMetadata? meta;
    try {
      meta = Get.find<MetadataService>().get(widget.song.path);
    } catch (_) {}
    _titleCtrl = TextEditingController(text: meta?.customTitle ?? '');
    _artistCtrl = TextEditingController(text: meta?.customArtist ?? '');
    _albumCtrl = TextEditingController(text: meta?.customAlbum ?? '');
    _artPath = meta?.artImagePath;
    _savedArtPath = _artPath;
  }

  @override
  void dispose() {
    if (_artPath != _savedArtPath) _deleteOwnArt(_artPath);
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _albumCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickArt() async {
    try {
      final xfile = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (xfile == null) return;
      final appDir = await getApplicationDocumentsDirectory();
      final dest =
          '${appDir.path}/art_${DateTime.now().microsecondsSinceEpoch}.jpg';
      await File(xfile.path).copy(dest);
      final replaced = _artPath;
      if (replaced != _savedArtPath) _deleteOwnArt(replaced);
      if (!mounted) return;
      setState(() => _artPath = dest);
    } catch (e) {
      Get.snackbar('Error', 'Could not pick image: $e',
          backgroundColor: AppTheme.surface, colorText: Colors.white);
    }
  }

  void _deleteOwnArt(String? path) {
    if (path == null || !path.split('/').last.startsWith('art_')) return;
    try {
      final file = File(path);
      FileImage(file).evict();
      if (file.existsSync()) file.deleteSync();
    } catch (_) {}
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final svc = Get.find<MetadataService>();
      await svc.save(SongMetadata(
        filePath: widget.song.path,
        customTitle:
            _titleCtrl.text.trim().isNotEmpty ? _titleCtrl.text.trim() : null,
        customArtist:
            _artistCtrl.text.trim().isNotEmpty ? _artistCtrl.text.trim() : null,
        customAlbum:
            _albumCtrl.text.trim().isNotEmpty ? _albumCtrl.text.trim() : null,
        artImagePath: _artPath,
      ));
      if (_savedArtPath != _artPath) _deleteOwnArt(_savedArtPath);
      _savedArtPath = _artPath;
      Get.find<PlayerController>().refreshCurrentSongNotification();
      if (mounted) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasArt = _artPath != null && File(_artPath!).existsSync();
    return Container(
      decoration: const BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
          left: 20,
          right: 20,
          top: 12),
      child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
                color: Colors.white24, borderRadius: BorderRadius.circular(2))),
        const SizedBox(height: 16),
        const Text('Edit Song Info',
            style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 16)),
        const SizedBox(height: 16),
        GestureDetector(
          onTap: _pickArt,
          child: Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: AppTheme.primary.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border:
                  Border.all(color: AppTheme.primary.withValues(alpha: 0.4)),
              image: hasArt
                  ? DecorationImage(
                      image:
                          ResizeImage(FileImage(File(_artPath!)), width: 240),
                      fit: BoxFit.cover)
                  : null,
            ),
            child: hasArt
                ? null
                : const Icon(Icons.add_photo_alternate_rounded,
                    color: AppTheme.primary, size: 30),
          ),
        ),
        const SizedBox(height: 4),
        Text('Tap to change artwork',
            style: TextStyle(
                color: Colors.white.withValues(alpha: 0.3), fontSize: 11)),
        const SizedBox(height: 16),
        _field(_titleCtrl, 'Title', widget.song.name),
        const SizedBox(height: 10),
        _field(_artistCtrl, 'Artist', 'Unknown Artist'),
        const SizedBox(height: 10),
        _field(_albumCtrl, 'Album', widget.song.ext.toUpperCase()),
        const SizedBox(height: 20),
        SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: _saving ? null : _save,
            style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12))),
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white))
                : const Text('Save', style: TextStyle(fontSize: 15)),
          ),
        ),
      ])),
    );
  }

  Widget _field(TextEditingController c, String label, String hint) =>
      TextField(
        controller: c,
        style: const TextStyle(color: Colors.white, fontSize: 14),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: Colors.white54, fontSize: 13),
          hintText: hint,
          hintStyle: const TextStyle(color: Colors.white24, fontSize: 13),
          filled: true,
          fillColor: AppTheme.background,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Colors.white12)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Colors.white12)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide:
                  const BorderSide(color: AppTheme.primary, width: 1.5)),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        ),
      );
}
