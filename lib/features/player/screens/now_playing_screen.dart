import 'dart:io';
import 'dart:math';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:hive/hive.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/models/song_metadata.dart';
import '../../../core/services/audio_pulse.dart';
import '../../../core/services/library_service.dart';
import '../../../core/services/pulse_math.dart';
import '../../../core/services/metadata_service.dart';
import '../../../core/services/listening.dart';
import '../art_gestures.dart';
import '../../../core/widgets/cyber.dart';
import '../controllers/player_controller.dart';
import '../../equalizer/screens/equalizer_screen.dart';
import '../../library/screens/collection_screen.dart';
import '../../library/song_widgets.dart';
import '../../../lyrics/lyrics_store.dart';
import '../../../lyrics/screens/lyrics_sync_screen.dart';

/// Shared by the mini player art so it flies into Now Playing.
const nowPlayingArtTag = 'now-playing-art';

AudioPulse? get _pulse =>
    Get.isRegistered<AudioPulse>() ? Get.find<AudioPulse>() : null;

Box<dynamic>? get _settings =>
    Hive.isBoxOpen('settings') ? Hive.box<dynamic>('settings') : null;

/// Shown once before Android's microphone prompt.
Future<bool> _explainPulse(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialog) => AlertDialog(
      backgroundColor: AppTheme.surface,
      title: const Text('Live visualizer', style: TextStyle(color: AppTheme.ink)),
      content: const Text(
        'To make the wave move with the beat, Resonance listens to its own '
        'playback. Android calls this "record audio". Nothing is recorded or '
        'sent anywhere, and the microphone is never used.\n\n'
        'Without it the wave follows the song\'s loudness instead.',
        style: TextStyle(color: AppTheme.ink54, height: 1.4),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: const Text('Not now', style: TextStyle(color: AppTheme.ink38))),
        TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: const Text('Continue', style: TextStyle(color: AppTheme.primary))),
      ],
    ),
  );
  return ok ?? false;
}

class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key});
  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl = TabController(length: 3, vsync: this);

  @override
  void initState() {
    super.initState();
    _pulse?.attach();
  }

  @override
  void dispose() {
    _pulse?.detach();
    _tabCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PlayerController>();
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          _TopBar(ctrl: ctrl),
          Container(
            decoration: const BoxDecoration(
                border: Border(bottom: BorderSide(color: AppTheme.ink12))),
            child: TabBar(
              controller: _tabCtrl,
              isScrollable: true,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              indicatorSize: TabBarIndicatorSize.label,
              indicatorWeight: 2,
              tabs: [
                for (final (i, t) in const ['Player', 'Lyrics', 'Queue'].indexed)
                  Tab(
                    child: Row(children: [
                      Text('0${i + 1}',
                          style: AppTheme.label
                              .copyWith(color: AppTheme.primary, fontSize: 9)),
                      const SizedBox(width: 6),
                      Text(t.toUpperCase()),
                    ]),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Obx(() {
              final song = ctrl.currentSong;
              if (song == null) {
                return Center(
                    child: Text('NOTHING PLAYING',
                        style: AppTheme.label.copyWith(color: AppTheme.ink38)));
              }
              return TabBarView(controller: _tabCtrl, children: [
                _PlayerPage(ctrl: ctrl, song: song),
                _LyricsPage(key: ValueKey(song.path), ctrl: ctrl, song: song),
                _QueueTab(ctrl: ctrl),
              ]);
            }),
          ),
          _WaveSeekBar(ctrl: ctrl),
          const SizedBox(height: 10),
          _Controls(ctrl: ctrl),
          const SizedBox(height: 18),
        ]),
      ),
    );
  }
}

// ───────────────────────── top bar ─────────────────────────

class _TopBar extends StatelessWidget {
  final PlayerController ctrl;
  const _TopBar({required this.ctrl});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
      child: Row(children: [
        IconButton(
          icon: const Icon(Icons.keyboard_arrow_down_sharp, size: 30),
          onPressed: () => closeScreen(context),
        ),
        Expanded(
          child: Obx(() => Column(children: [
                Text('NOW PLAYING',
                    style: AppTheme.label.copyWith(color: AppTheme.ink38, fontSize: 9)),
                const SizedBox(height: 2),
                Text(ctrl.queueSource.value.toUpperCase(),
                    style: AppTheme.label.copyWith(fontSize: 10),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ])),
        ),
        Obx(() => IconButton(
              icon: Icon(Icons.bedtime_sharp,
                  color: ctrl.sleepTimerActive ? AppTheme.primary : AppTheme.ink54),
              tooltip: 'Sleep timer',
              onPressed: () => _showSleepTimer(context, ctrl),
            )),
        IconButton(
          icon: const Icon(Icons.tune_sharp, color: AppTheme.ink54),
          tooltip: 'Equalizer',
          onPressed: () => Get.to(() => const EqualizerScreen()),
        ),
        IconButton(
          icon: const Icon(Icons.more_vert_sharp, color: AppTheme.ink54),
          onPressed: () {
            final song = ctrl.currentSong;
            if (song != null) _showMore(context, ctrl, song);
          },
        ),
      ]),
    );
  }

  void _showMore(BuildContext context, PlayerController ctrl, SongFile song) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SheetHeader(ctrl.titleOf(song), subtitle: ctrl.artistOf(song)),
              SheetAction(
                icon: Icons.speed_sharp,
                label: 'Audio engine',
                hint: 'Speed, pitch, crossfade, gapless',
                color: AppTheme.cyan,
                onTap: () {
                  Navigator.of(sheet).pop();
                  showEngineSheet(context);
                },
              ),
              SheetAction(
                icon: Icons.library_add_sharp,
                label: 'Add to playlist',
                onTap: () {
                  Navigator.of(sheet).pop();
                  showAddToPlaylist(context, song.path);
                },
              ),
              SheetAction(
                icon: Icons.edit_sharp,
                label: 'Edit song info',
                color: AppTheme.yellow,
                onTap: () {
                  Navigator.of(sheet).pop();
                  showModalBottomSheet(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => EditMetadataSheet(song: song),
                  );
                },
              ),
              const SizedBox(height: 8),
            ]),
      ),
    );
  }

  void _showSleepTimer(BuildContext context, PlayerController ctrl) {
    final until = ctrl.sleepAt.value;
    final status = ctrl.sleepAfterTrack.value
        ? 'Stops when this song ends'
        : until != null
            ? 'Stops in ${until.difference(DateTime.now()).inMinutes + 1} min'
            : 'Fade out and stop after a while';

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (sheet) {
        Widget option(String label, VoidCallback onTap, {IconData? icon}) =>
            SheetAction(
              icon: icon ?? Icons.timer_outlined,
              label: label,
              onTap: () {
                onTap();
                Navigator.of(sheet).pop();
              },
            );
        return SafeArea(
          child: SingleChildScrollView(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  SheetHeader('Sleep timer', subtitle: status),
                  for (final m in const [15, 30, 45, 60, 90])
                    option('$m minutes',
                        () => ctrl.setSleepTimer(Duration(minutes: m))),
                  option('End of this song', ctrl.setSleepAfterTrack,
                      icon: Icons.music_note_sharp),
                  if (ctrl.sleepTimerActive)
                    option('Turn off', () => ctrl.setSleepTimer(null),
                        icon: Icons.timer_off_outlined),
                  const SizedBox(height: 8),
                ]),
          ),
        );
      },
    );
  }
}

void showEngineSheet(BuildContext context) {
  final ctrl = Get.find<PlayerController>();
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (_) => SafeArea(
      child: Obx(() => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const SheetHeader('Audio engine',
                    subtitle: 'Applies to everything you play'),
                _EngineSlider(
                  index: '01',
                  label: 'Speed',
                  value: ctrl.speed.value,
                  min: 0.5,
                  max: 2.0,
                  display: '${ctrl.speed.value.toStringAsFixed(2)}x',
                  onChanged: ctrl.setSpeed,
                  onReset: () => ctrl.setSpeed(1),
                ),
                _EngineSlider(
                  index: '02',
                  label: 'Pitch',
                  value: ctrl.pitch.value,
                  min: 0.5,
                  max: 2.0,
                  display: '${ctrl.pitch.value.toStringAsFixed(2)}x',
                  onChanged: ctrl.setPitch,
                  onReset: () => ctrl.setPitch(1),
                ),
                _EngineSlider(
                  index: '03',
                  label: 'Crossfade',
                  value: ctrl.crossfadeSeconds.value.toDouble(),
                  min: 0,
                  max: 12,
                  divisions: 12,
                  display: ctrl.crossfadeSeconds.value == 0
                      ? 'OFF'
                      : '${ctrl.crossfadeSeconds.value}S',
                  onChanged: (v) => ctrl.setCrossfade(v.round()),
                  onReset: () => ctrl.setCrossfade(0),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 12, 4),
                  child: Row(children: [
                    Text('04', style: AppTheme.label.copyWith(color: AppTheme.primary)),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Gapless playback',
                                style: TextStyle(color: AppTheme.ink, fontSize: 15)),
                            Text('Preload the next song so albums flow without silence',
                                style: TextStyle(color: AppTheme.ink38, fontSize: 12)),
                          ]),
                    ),
                    Switch(value: ctrl.gapless.value, onChanged: ctrl.setGapless),
                  ]),
                ),
                const SizedBox(height: 16),
              ])),
    ),
  );
}

class _EngineSlider extends StatelessWidget {
  final String index;
  final String label;
  final double value;
  final double min;
  final double max;
  final int? divisions;
  final String display;
  final ValueChanged<double> onChanged;
  final VoidCallback onReset;
  const _EngineSlider({
    required this.index,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.display,
    required this.onChanged,
    required this.onReset,
    this.divisions,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 0),
      child: Column(children: [
        Row(children: [
          Text(index, style: AppTheme.label.copyWith(color: AppTheme.primary)),
          const SizedBox(width: 12),
          Expanded(
              child: Text(label,
                  style: const TextStyle(color: AppTheme.ink, fontSize: 15))),
          Text(display, style: AppTheme.label.copyWith(color: AppTheme.cyan)),
          IconButton(
              icon: const Icon(Icons.restart_alt_sharp, size: 18, color: AppTheme.ink38),
              onPressed: onReset),
        ]),
        Slider(
          value: value.clamp(min, max),
          min: min,
          max: max,
          divisions: divisions ?? ((max - min) * 20).round(),
          onChanged: onChanged,
        ),
      ]),
    );
  }
}

// ───────────────────────── player page ─────────────────────────

class _PlayerPage extends StatefulWidget {
  final PlayerController ctrl;
  final SongFile song;
  const _PlayerPage({required this.ctrl, required this.song});

  @override
  State<_PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<_PlayerPage> {
  double _dx = 0;
  double _dy = 0;
  Offset? _tapAt;
  ArtZone? _flash;
  bool _flashFavorite = false;
  int _flashId = 0;
  bool _showPulse = _settings?.get('np.visualizer') == true;

  Future<void> _togglePulse() async {
    Haptics.tap();
    final show = !_showPulse;
    setState(() => _showPulse = show);
    _settings?.put('np.visualizer', show);
    if (show) {
      await _pulse?.ensurePermission(
          () async => mounted ? _explainPulse(context) : null);
    }
  }

  Widget _art(String path, double artSize) {
    final art = ArtThumb(
      key: ValueKey(path),
      path: path,
      size: artSize,
      decodeWidth: 720,
      cutCorner: true,
    );
    final pulse = _pulse;
    if (!_showPulse || pulse == null) return art;
    return SizedBox(
      key: ValueKey('pulse $path'),
      width: artSize,
      height: artSize,
      child: ClipPath(
        clipper: const ShapeBorderClipper(
            shape: BeveledRectangleBorder(
                borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(18), bottomRight: Radius.circular(18)))),
        child: Stack(fit: StackFit.expand, children: [
          const ColoredBox(color: AppTheme.background),
          Opacity(opacity: 0.22, child: art),
          RepaintBoundary(
            child: CustomPaint(painter: _ScopePainter(pulse.frame)),
          ),
          Positioned(
            left: 26,
            top: 14,
            child: Obx(() => Text(pulse.live.value ? 'LIVE' : 'PULSE',
                style: AppTheme.label.copyWith(
                    color: pulse.live.value ? AppTheme.cyan : AppTheme.ink38,
                    fontSize: 10))),
          ),
        ]),
      ),
    );
  }

  void _onDoubleTap(double width) {
    final at = _tapAt;
    if (at == null) return;
    final ctrl = widget.ctrl;
    final zone = artZoneAt(at.dx, width);
    Haptics.tap();
    if (zone == ArtZone.favorite) {
      _flashFavorite = Get.find<ListeningService>().toggleFavorite(widget.song.path);
    } else {
      ctrl.seekTo(nudge(ctrl.position.value, ctrl.duration.value, zone));
    }
    setState(() {
      _flash = zone;
      _flashId++;
    });
  }

  Widget _flashOverlay(double artSize) {
    final zone = _flash;
    if (zone == null) return const SizedBox.shrink();
    final Widget mark = zone == ArtZone.favorite
        ? Icon(_flashFavorite ? Icons.favorite_sharp : Icons.heart_broken_sharp,
            color: AppTheme.primary, size: artSize * 0.32)
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            color: AppTheme.background.withValues(alpha: 0.7),
            child: Text(zone == ArtZone.back ? '−10' : '+10',
                style: AppTheme.label.copyWith(color: AppTheme.cyan, fontSize: 22)),
          );
    return Positioned.fill(
      child: IgnorePointer(
        child: TweenAnimationBuilder<double>(
          key: ValueKey(_flashId),
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: 650),
          curve: Curves.easeOut,
          builder: (_, t, child) => Opacity(
            opacity: (1 - t).clamp(0.0, 1.0),
            child: Transform.scale(scale: 0.7 + 0.5 * t, child: child),
          ),
          child: Align(
            alignment: switch (zone) {
              ArtZone.back => const Alignment(-0.7, 0),
              ArtZone.forward => const Alignment(0.7, 0),
              ArtZone.favorite => Alignment.center,
            },
            child: mark,
          ),
        ),
      ),
    );
  }

  void _onDragEnd(DragEndDetails d, double width) {
    final v = d.primaryVelocity ?? 0;
    if (_dx < -width * 0.25 || v < -600) {
      Haptics.tick();
      widget.ctrl.playNext();
    } else if (_dx > width * 0.25 || v > 600) {
      Haptics.tick();
      widget.ctrl.playPrev();
    }
    setState(() => _dx = 0);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    final song = widget.song;
    return Obx(() {
      final title = ctrl.titleOf(song);
      final artist = ctrl.artistOf(song);
      final album = ctrl.albumOf(song);
      final pos = ctrl.queueIndex.value + 1;
      final tags = ctrl.tagsOf(song);
      return LayoutBuilder(builder: (_, box) {
        final artSize = min(box.maxWidth - 64, box.maxHeight - 130).clamp(120.0, 520.0);
        return Column(children: [
          const SizedBox(height: 14),
          Expanded(
            child: Center(
              child: GestureDetector(
                onHorizontalDragUpdate: (d) => setState(() => _dx += d.delta.dx),
                onHorizontalDragEnd: (d) => _onDragEnd(d, box.maxWidth),
                onVerticalDragStart: (_) => _dy = 0,
                onVerticalDragUpdate: (d) => _dy += d.delta.dy,
                onVerticalDragEnd: (d) {
                  if (shouldCloseOnSwipe(
                      distance: _dy, velocity: d.primaryVelocity ?? 0)) {
                    Haptics.tick();
                    closeScreen(context);
                  }
                },
                onTap: _togglePulse,
                onDoubleTapDown: (d) => _tapAt = d.localPosition,
                onDoubleTap: () => _onDoubleTap(artSize),
                onLongPress: () => showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => EditMetadataSheet(song: song),
                ),
                child: AnimatedContainer(
                  duration: Duration(milliseconds: _dx == 0 ? 220 : 0),
                  curve: Curves.easeOut,
                  transform: Matrix4.translationValues(_dx, 0, 0)
                    ..rotateZ(_dx / 4000),
                  child: Stack(clipBehavior: Clip.none, children: [
                    Positioned(
                      left: 8,
                      top: 8,
                      child: Container(
                        width: artSize,
                        height: artSize,
                        decoration: ShapeDecoration(
                          shape: AppTheme.cutShape(
                              border: AppTheme.primary.withValues(alpha: 0.6),
                              corner: 18),
                        ),
                      ),
                    ),
                    Hero(
                      tag: nowPlayingArtTag,
                      child: AnimatedSwitcher(
                        duration: const Duration(milliseconds: 250),
                        child: _art(song.path, artSize),
                      ),
                    ),
                    _flashOverlay(artSize),
                  ]),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    '${pos.toString().padLeft(2, '0')}/${ctrl.queue.length.toString().padLeft(2, '0')}'
                    '  ·  ${song.ext.toUpperCase()}'
                    '${tags != null && tags.year > 0 ? '  ·  ${tags.year}' : ''}'
                    '${ctrl.speed.value != 1 ? '  ·  ${ctrl.speed.value.toStringAsFixed(2)}X' : ''}',
                    style: AppTheme.label.copyWith(color: AppTheme.cyan, fontSize: 10),
                  ),
                  const SizedBox(height: 6),
                  Text(title,
                      style: const TextStyle(
                          color: AppTheme.ink,
                          fontSize: 26,
                          height: 1.05,
                          letterSpacing: -0.8,
                          fontWeight: FontWeight.w700),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis),
                  const SizedBox(height: 6),
                  GestureDetector(
                    onTap: artist == 'Unknown Artist'
                        ? null
                        : () => openCollection(CollectionKind.artist, artist),
                    child: Text(artist.toUpperCase(),
                        style: AppTheme.label.copyWith(color: AppTheme.primary, fontSize: 12),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ),
                  const SizedBox(height: 2),
                  GestureDetector(
                    onTap: album == 'Unknown Album'
                        ? null
                        : () => openCollection(CollectionKind.album, album),
                    child: Text(album,
                        style: const TextStyle(
                            fontFamily: AppTheme.mono, color: AppTheme.ink54, fontSize: 11),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ),
                ]),
              ),
              Obx(() {
                final listening = Get.find<ListeningService>();
                final fav = listening.favorites.contains(song.path);
                return IconButton(
                  tooltip: fav ? 'Remove from favorites' : 'Add to favorites',
                  icon: Icon(fav ? Icons.favorite_sharp : Icons.favorite_border_sharp,
                      color: fav ? AppTheme.primary : AppTheme.ink54),
                  onPressed: () {
                    Haptics.thud();
                    listening.toggleFavorite(song.path);
                  },
                );
              }),
              IconButton(
                icon: const Icon(Icons.library_add_sharp, color: AppTheme.ink54),
                onPressed: () => showAddToPlaylist(context, song.path),
              ),
            ]),
          ),
          const SizedBox(height: 12),
        ]);
      });
    });
  }
}

// ───────────────────────── waveform seek bar ─────────────────────────

class _WaveSeekBar extends StatefulWidget {
  final PlayerController ctrl;
  const _WaveSeekBar({required this.ctrl});
  @override
  State<_WaveSeekBar> createState() => _WaveSeekBarState();
}

class _WaveSeekBarState extends State<_WaveSeekBar> {
  double? _drag;
  String? _path;
  Future<List<int>?>? _wave;

  void _ensureWave(String path) {
    if (_path == path) return;
    _path = path;
    _wave = Get.isRegistered<LibraryService>()
        ? Get.find<LibraryService>().waveform(path)
        : Future.value(null);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    return Obx(() {
      final song = ctrl.currentSong;
      if (song == null) return const SizedBox(height: 70);
      _ensureWave(song.path);
      final total = ctrl.duration.value.inMilliseconds;
      final live = total <= 0 ? 0.0 : ctrl.position.value.inMilliseconds / total;
      final progress = (_drag ?? live).clamp(0.0, 1.0);
      final shown = _drag != null
          ? Duration(milliseconds: (total * _drag!).round())
          : ctrl.position.value;

      void seekFrom(double dx, double width) =>
          setState(() => _drag = (dx / width).clamp(0.0, 1.0));

      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(children: [
          LayoutBuilder(builder: (_, box) {
            final w = box.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: total > 0
                  ? (d) {
                      Haptics.tick();
                      seekFrom(d.localPosition.dx, w);
                    }
                  : null,
              onHorizontalDragUpdate: total > 0 ? (d) => seekFrom(d.localPosition.dx, w) : null,
              onHorizontalDragEnd: total > 0
                  ? (_) {
                      final d = _drag;
                      if (d != null) {
                        Haptics.tick();
                        ctrl.seekTo(Duration(milliseconds: (total * d).round()));
                      }
                      setState(() => _drag = null);
                    }
                  : null,
              onTapUp: total > 0
                  ? (d) {
                      Haptics.tick();
                      ctrl.seekTo(Duration(
                          milliseconds: (total * (d.localPosition.dx / w).clamp(0.0, 1.0)).round()));
                    }
                  : null,
              child: FutureBuilder<List<int>?>(
                future: _wave,
                builder: (_, snap) => SizedBox(
                  height: 48,
                  width: w,
                  child: RepaintBoundary(
                    child: CustomPaint(
                      painter: _WavePainter(
                        peaks: snap.data,
                        progress: progress,
                        dragging: _drag != null,
                        pulse: _pulse?.frame,
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
          const SizedBox(height: 6),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(fmtDuration(shown),
                style: AppTheme.label.copyWith(
                    color: _drag != null ? AppTheme.primary : AppTheme.ink)),
            Text('-${fmtDuration(Duration(milliseconds: max(0, total - shown.inMilliseconds)))}',
                style: AppTheme.label.copyWith(color: AppTheme.ink38)),
          ]),
        ]),
      );
    });
  }
}

class _WavePainter extends CustomPainter {
  final List<int>? peaks;
  final double progress;
  final bool dragging;
  final ValueListenable<PulseFrame>? pulse;
  _WavePainter(
      {required this.peaks, required this.progress, required this.dragging, this.pulse})
      : super(repaint: pulse);

  static final _played = Paint()..color = AppTheme.primary;
  static final _rest = Paint()..color = AppTheme.ink24;

  @override
  void paint(Canvas canvas, Size size) {
    final data = peaks;
    final bars = data?.length ?? 64;
    final slot = size.width / bars;
    final barW = max(1.5, slot * 0.55);
    final mid = size.height / 2;
    final playedPaint = _played;
    final restPaint = _rest;
    final cut = progress * size.width;
    final head = (progress * bars).floor();
    final bands = dragging ? const <double>[] : (pulse?.value.bands ?? const <double>[]);

    for (var i = 0; i < bars; i++) {
      final level = data == null ? 0.18 : (0.08 + 0.92 * data[i] / 100);
      final h = min(size.height, max(2.0, level * size.height * bounce(i, head, bands)));
      final x = i * slot + (slot - barW) / 2;
      final rect = Rect.fromLTWH(x, mid - h / 2, barW, h);
      canvas.drawRect(rect, x + barW <= cut ? playedPaint : restPaint);
    }
    canvas.drawRect(
        Rect.fromLTWH(cut - 1, 0, 2, size.height),
        Paint()
          ..color = dragging ? AppTheme.yellow : AppTheme.ink
          ..maskFilter = const MaskFilter.blur(BlurStyle.solid, 3));
  }

  @override
  bool shouldRepaint(covariant _WavePainter old) =>
      old.progress != progress ||
      old.peaks != peaks ||
      old.dragging != dragging ||
      old.pulse != pulse;
}

/// The art's visualizer: a glowing oscilloscope line over spectrum bars.
class _ScopePainter extends CustomPainter {
  final ValueListenable<PulseFrame> pulse;
  _ScopePainter(this.pulse) : super(repaint: pulse);

  static final _bar = Paint()..color = AppTheme.primary.withValues(alpha: 0.28);
  static final _glow = Paint()
    ..color = AppTheme.primary.withValues(alpha: 0.55)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 6
    ..strokeJoin = StrokeJoin.round
    ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
  static final _line = Paint()
    ..color = AppTheme.primary
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2
    ..strokeJoin = StrokeJoin.round;
  static final _axis = Paint()
    ..color = AppTheme.ink.withValues(alpha: 0.08)
    ..strokeWidth = 1;

  @override
  void paint(Canvas canvas, Size size) {
    final f = pulse.value;
    final mid = size.height / 2;
    canvas.drawLine(Offset(0, mid), Offset(size.width, mid), _axis);

    // Spectrum: mirrored bars behind the line.
    final n = f.bands.length;
    final slot = size.width / n;
    for (var i = 0; i < n; i++) {
      final h = f.bands[i] * size.height * 0.42;
      if (h < 1) continue;
      canvas.drawRect(
          Rect.fromLTWH(i * slot + slot * 0.2, mid - h, slot * 0.6, h * 2), _bar);
    }

    // Oscilloscope line.
    final w = f.wave;
    if (w.length < 2) return;
    final amp = size.height * 0.34;
    final path = Path()..moveTo(0, mid - w[0] * amp);
    for (var i = 1; i < w.length; i++) {
      path.lineTo(size.width * i / (w.length - 1), mid - w[i] * amp);
    }
    canvas.drawPath(path, _glow);
    canvas.drawPath(path, _line);
  }

  @override
  bool shouldRepaint(covariant _ScopePainter old) => old.pulse != pulse;
}

// ───────────────────────── transport ─────────────────────────

class _Controls extends StatelessWidget {
  final PlayerController ctrl;
  const _Controls({required this.ctrl});

  @override
  Widget build(BuildContext context) {
    return Obx(() => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            CyberKey(
              icon: Icons.shuffle_sharp,
              active: ctrl.shuffleEnabled.value,
              onTap: ctrl.toggleShuffle,
            ),
            CyberKey(icon: Icons.skip_previous_sharp, size: 54, onTap: ctrl.playPrev),
            CyberKey(
              icon: ctrl.isPlaying.value ? Icons.pause_sharp : Icons.play_arrow_sharp,
              size: 74,
              primary: true,
              onTap: ctrl.togglePlay,
            ),
            CyberKey(icon: Icons.skip_next_sharp, size: 54, onTap: ctrl.playNext),
            CyberKey(
              icon: ctrl.loopMode.value == LoopMode.one
                  ? Icons.repeat_one_sharp
                  : Icons.repeat_sharp,
              active: ctrl.loopMode.value != LoopMode.none,
              onTap: ctrl.cycleLoopMode,
            ),
          ]),
        ));
  }
}

// ───────────────────────── lyrics ─────────────────────────

enum _LyricsState { idle, fetching, loaded, notFound, error }

class _LyricsPage extends StatefulWidget {
  final PlayerController ctrl;
  final SongFile song;
  const _LyricsPage({super.key, required this.ctrl, required this.song});

  @override
  State<_LyricsPage> createState() => _LyricsPageState();
}

class _LyricsPageState extends State<_LyricsPage>
    with AutomaticKeepAliveClientMixin {
  List<LrcLine> _lines = [];
  List<GlobalKey> _lineKeys = [];
  String? _plainText;
  _LyricsState _state = _LyricsState.idle;
  int _loadToken = 0;
  int? _scrolledToIdx;
  final ScrollController _scrollCtrl = ScrollController();

  @override
  bool get wantKeepAlive => true;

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
        final title = widget.ctrl.titleOf(song);
        final artist = widget.ctrl.artistOf(song);
        final d = widget.ctrl.duration.value;
        content = await fetchLyrics(
            title: title,
            artist: artist == 'Unknown Artist' ? null : artist,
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
          alignment: 0.4,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut);
      return;
    }
    if (!_scrollCtrl.hasClients) return;
    final position = _scrollCtrl.position;
    if (!position.hasContentDimensions) return;
    final estimate = (idx * 52.0) - (position.viewportDimension / 2) + 26;
    _scrollCtrl.jumpTo(estimate.clamp(0.0, position.maxScrollExtent));
    _scrolledToIdx = null;
  }

  Future<void> _openSyncStudio() async {
    await Get.to(() => LyricsSyncScreen(song: widget.song));
    if (mounted) _load();
  }

  Widget _message(String big, String small, List<Widget> actions) => Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(big, style: AppTheme.display.copyWith(fontSize: 30)),
              const SizedBox(height: 8),
              Text(small, style: const TextStyle(color: AppTheme.ink54, fontSize: 14)),
              const SizedBox(height: 20),
              Wrap(spacing: 10, runSpacing: 10, children: actions),
            ]),
      );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Obx(() {
      final currentSong = widget.ctrl.currentSong;
      if (currentSong == null || currentSong.path != widget.song.path) {
        return const SizedBox.shrink();
      }

      if (_state == _LyricsState.idle || _state == _LyricsState.fetching) {
        return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const SizedBox(width: 100, child: LinearProgressIndicator(minHeight: 2)),
            const SizedBox(height: 12),
            Text('SEARCHING LYRICS',
                style: AppTheme.label.copyWith(color: AppTheme.ink38)),
          ]),
        );
      }

      if (_state == _LyricsState.notFound) {
        return _message('No lyrics.', 'Nothing found online. Sync your own in the studio.', [
          ElevatedButton.icon(
            onPressed: _openSyncStudio,
            icon: const Icon(Icons.tune_sharp, size: 16),
            label: const Text('SYNC STUDIO'),
          ),
          OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_sharp, size: 16),
            label: const Text('RETRY'),
          ),
        ]);
      }

      if (_state == _LyricsState.error) {
        return _message('Offline.', 'Could not reach the lyrics service.', [
          OutlinedButton.icon(
            onPressed: _load,
            icon: const Icon(Icons.refresh_sharp, size: 16),
            label: const Text('RETRY'),
          ),
        ]);
      }

      if (_lines.isEmpty && _plainText != null) {
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 24),
          child: Text(_plainText!,
              style: const TextStyle(color: AppTheme.ink70, fontSize: 17, height: 1.7)),
        );
      }

      final pos = widget.ctrl.position.value;
      final activeIdx = _activeIdx(pos);
      if (activeIdx != _scrolledToIdx) {
        _scrolledToIdx = activeIdx;
        WidgetsBinding.instance.addPostFrameCallback((_) => _autoScroll(activeIdx));
      }

      return ListView.builder(
        controller: _scrollCtrl,
        padding: EdgeInsets.fromLTRB(
            24, MediaQuery.of(context).size.height * 0.15, 24,
            MediaQuery.of(context).size.height * 0.25),
        itemCount: _lines.length,
        itemBuilder: (_, i) {
          final isActive = i == activeIdx;
          final isPast = i < activeIdx;
          return GestureDetector(
            key: _lineKeys[i],
            onTap: () => widget.ctrl.seekTo(_lines[i].time),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              margin: const EdgeInsets.symmetric(vertical: 3),
              padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
              decoration: BoxDecoration(
                border: Border(
                    left: BorderSide(
                        color: isActive ? AppTheme.primary : Colors.transparent,
                        width: 2)),
              ),
              child: Text(
                _lines[i].text.isEmpty ? '·  ·  ·' : _lines[i].text,
                style: TextStyle(
                  fontSize: isActive ? 24 : 19,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: isActive
                      ? AppTheme.ink
                      : isPast
                          ? AppTheme.ink24
                          : AppTheme.ink54,
                  height: 1.25,
                  shadows: isActive
                      ? [Shadow(color: AppTheme.primary.withValues(alpha: 0.6), blurRadius: 16)]
                      : null,
                ),
              ),
            ),
          );
        },
      );
    });
  }
}

// ───────────────────────── queue ─────────────────────────

class _QueueTab extends StatelessWidget {
  final PlayerController ctrl;
  const _QueueTab({required this.ctrl});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final current = ctrl.currentSong;
      if (current == null) return const SizedBox.shrink();
      final shuffle = ctrl.shuffleEnabled.value;
      final upNext = ctrl.upNext;
      final currentIdx = ctrl.queueIndex.value;

      return Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 8, 8),
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('UP NEXT · ${upNext.length.toString().padLeft(2, '0')}',
                    style: AppTheme.label),
                const SizedBox(height: 2),
                Text(
                    shuffle
                        ? 'SHUFFLE ON · TURN OFF TO REORDER'
                        : 'HOLD AND DRAG TO REORDER · SWIPE TO REMOVE',
                    style: AppTheme.label.copyWith(color: AppTheme.ink38, fontSize: 9)),
              ]),
            ),
            if (upNext.isNotEmpty)
              TextButton(onPressed: ctrl.clearUpcoming, child: const Text('CLEAR')),
          ]),
        ),
        _QueueRow(ctrl: ctrl, song: current, number: 0, current: true, onTap: () {}),
        Expanded(
          child: shuffle
              ? ListView.builder(
                  itemCount: upNext.length,
                  itemExtent: 60,
                  itemBuilder: (_, i) => _QueueRow(
                    ctrl: ctrl,
                    song: upNext[i],
                    number: i + 1,
                    onTap: () => ctrl.playByQueueIndex(
                        ctrl.queue.indexWhere((s) => s.path == upNext[i].path)),
                  ),
                )
              : ReorderableListView.builder(
                  itemCount: upNext.length,
                  buildDefaultDragHandles: false,
                  onReorder: (from, to) =>
                      ctrl.reorderQueue(currentIdx + 1 + from, currentIdx + 1 + to),
                  proxyDecorator: (child, _, __) => Material(
                      color: AppTheme.surfaceHi,
                      child: DecoratedBox(
                          decoration: BoxDecoration(
                              border: Border.all(color: AppTheme.primary)),
                          child: child)),
                  itemBuilder: (_, i) {
                    final song = upNext[i];
                    final qIdx = currentIdx + 1 + i;
                    return Dismissible(
                      key: ValueKey('q-${song.path}'),
                      direction: DismissDirection.endToStart,
                      background: Container(
                        color: AppTheme.primary.withValues(alpha: 0.2),
                        alignment: Alignment.centerRight,
                        padding: const EdgeInsets.only(right: 20),
                        child: const Icon(Icons.close_sharp, color: AppTheme.primary),
                      ),
                      onDismissed: (_) => ctrl.removeFromQueue(qIdx),
                      child: _QueueRow(
                        ctrl: ctrl,
                        song: song,
                        number: i + 1,
                        onTap: () => ctrl.playByQueueIndex(qIdx),
                        handle: ReorderableDragStartListener(
                          index: i,
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 12, vertical: 18),
                            child: Icon(Icons.drag_handle_sharp, color: AppTheme.ink38),
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ]);
    });
  }
}

class _QueueRow extends StatelessWidget {
  final PlayerController ctrl;
  final SongFile song;
  final int number;
  final bool current;
  final VoidCallback onTap;
  final Widget? handle;
  const _QueueRow({
    required this.ctrl,
    required this.song,
    required this.number,
    required this.onTap,
    this.current = false,
    this.handle,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 60,
        decoration: BoxDecoration(
          color: current ? AppTheme.primary.withValues(alpha: 0.1) : null,
          border: const Border(bottom: BorderSide(color: AppTheme.ink10)),
        ),
        child: Row(children: [
          Container(width: 3, color: current ? AppTheme.primary : Colors.transparent),
          SizedBox(
            width: 44,
            child: Center(
              child: current
                  ? const Icon(Icons.graphic_eq_sharp, color: AppTheme.primary, size: 18)
                  : Text(number.toString().padLeft(2, '0'),
                      style: AppTheme.label.copyWith(color: AppTheme.ink38)),
            ),
          ),
          ArtThumb(path: song.path, size: 40, active: current),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(ctrl.titleOf(song),
                      style: TextStyle(
                          color: current ? AppTheme.primary : AppTheme.ink,
                          fontWeight: FontWeight.w600,
                          fontSize: 14),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                  Text(ctrl.artistOf(song).toUpperCase(),
                      style: const TextStyle(
                          fontFamily: AppTheme.mono, color: AppTheme.ink38, fontSize: 9),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                ]),
          ),
          handle ?? const SizedBox(width: 12),
        ]),
      ),
    );
  }
}

// ───────────────────────── edit metadata ─────────────────────────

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
  late TextEditingController _genreCtrl;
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
    _genreCtrl = TextEditingController(text: meta?.genre ?? '');
    _artPath = meta?.artImagePath;
    _savedArtPath = _artPath;
  }

  @override
  void dispose() {
    if (_artPath != _savedArtPath) _deleteOwnArt(_artPath);
    _titleCtrl.dispose();
    _artistCtrl.dispose();
    _albumCtrl.dispose();
    _genreCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickArt() async {
    try {
      final xfile = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (xfile == null) return;
      final appDir = await getApplicationDocumentsDirectory();
      final dest = '${appDir.path}/art_${DateTime.now().microsecondsSinceEpoch}.jpg';
      await File(xfile.path).copy(dest);
      final replaced = _artPath;
      if (replaced != _savedArtPath) _deleteOwnArt(replaced);
      if (!mounted) return;
      setState(() => _artPath = dest);
    } catch (e) {
      Get.snackbar('ERROR', 'Could not pick image: $e');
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
      String? v(TextEditingController c) => c.text.trim().isNotEmpty ? c.text.trim() : null;
      await Get.find<MetadataService>().save(SongMetadata(
        filePath: widget.song.path,
        customTitle: v(_titleCtrl),
        customArtist: v(_artistCtrl),
        customAlbum: v(_albumCtrl),
        artImagePath: _artPath,
        genre: v(_genreCtrl),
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
    final ctrl = Get.find<PlayerController>();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              const SheetHeader('Edit song info',
                  subtitle: 'Blank fields fall back to the file tags'),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    GestureDetector(
                      onTap: _pickArt,
                      child: hasArt
                          ? Image.file(File(_artPath!),
                              width: 88, height: 88, cacheWidth: 264, fit: BoxFit.cover)
                          : ArtThumb(
                              path: widget.song.path,
                              size: 88,
                              decodeWidth: 264,
                              icon: Icons.add_photo_alternate_sharp),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('ARTWORK', style: AppTheme.label.copyWith(color: AppTheme.primary)),
                        const SizedBox(height: 4),
                        const Text('Tap to pick an image from your gallery',
                            style: TextStyle(color: AppTheme.ink54, fontSize: 12)),
                        if (hasArt)
                          TextButton(
                            onPressed: () => setState(() {
                              if (_artPath != _savedArtPath) _deleteOwnArt(_artPath);
                              _artPath = null;
                            }),
                            style: TextButton.styleFrom(padding: EdgeInsets.zero),
                            child: const Text('USE FILE ARTWORK'),
                          ),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 18),
                  _field(_titleCtrl, 'Title', ctrl.titleOf(widget.song)),
                  const SizedBox(height: 10),
                  _field(_artistCtrl, 'Artist', ctrl.artistOf(widget.song)),
                  const SizedBox(height: 10),
                  _field(_albumCtrl, 'Album', ctrl.albumOf(widget.song)),
                  const SizedBox(height: 10),
                  _field(_genreCtrl, 'Genre', ctrl.genreOf(widget.song)),
                  const SizedBox(height: 20),
                  ElevatedButton(
                    onPressed: _saving ? null : _save,
                    style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 16)),
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: AppTheme.onPrimary))
                        : const Text('SAVE'),
                  ),
                ]),
              ),
            ]),
      ),
    );
  }

  Widget _field(TextEditingController c, String label, String hint) => TextField(
        controller: c,
        style: const TextStyle(color: AppTheme.ink, fontSize: 15),
        decoration: InputDecoration(
          labelText: label.toUpperCase(),
          labelStyle: AppTheme.label.copyWith(color: AppTheme.ink54),
          hintText: hint,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        ),
      );
}
