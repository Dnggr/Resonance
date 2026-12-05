import 'dart:io';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/services/metadata_service.dart';
import '../controllers/player_controller.dart';
import 'now_playing_screen.dart';
import '../../playlist/screens/playlist_screen.dart';

class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});
  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  final TextEditingController _searchCtrl = TextEditingController();
  final LayerLink _layerLink = LayerLink();
  OverlayEntry? _suggestionOverlay;

  @override
  void dispose() {
    _removeSuggestions();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _removeSuggestions() {
    _suggestionOverlay?.remove();
    _suggestionOverlay = null;
  }

  void _showSuggestions(
      BuildContext context, PlayerController ctrl, List<String> suggestions) {
    _removeSuggestions();
    if (suggestions.isEmpty) return;

    _suggestionOverlay = OverlayEntry(
      builder: (_) => Positioned(
        width: MediaQuery.of(context).size.width - 32,
        child: CompositedTransformFollower(
          link: _layerLink,
          showWhenUnlinked: false,
          offset: const Offset(0, 52),
          child: Material(
            color: Colors.transparent,
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(4),
                border: Border.all(color: AppTheme.ink, width: 2),
                boxShadow: const [
                  BoxShadow(color: AppTheme.ink, offset: Offset(3, 3))
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: suggestions
                    .map((s) => InkWell(
                          onTap: () {
                            _searchCtrl.text = s;
                            _searchCtrl.selection = TextSelection.fromPosition(
                                TextPosition(offset: s.length));
                            ctrl.filterSongs(s);
                            _removeSuggestions();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 12),
                            child: Row(children: [
                              const Icon(Icons.search_sharp,
                                  color: AppTheme.ink38, size: 16),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(s,
                                    style: const TextStyle(
                                        color: AppTheme.ink, fontSize: 14),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                              ),
                              const Icon(Icons.north_west_sharp,
                                  color: AppTheme.ink24, size: 14),
                            ]),
                          ),
                        ))
                    .toList(),
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(_suggestionOverlay!);
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PlayerController>();
    return Scaffold(
      backgroundColor: AppTheme.background,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(ctrl),
            _buildSearchBar(context, ctrl),
            const SizedBox(height: 4),
            Expanded(child: _buildSongList(context, ctrl)),
            _MiniPlayer(ctrl: ctrl),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(PlayerController ctrl) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 12, 10),
      child: Row(children: [
        Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('LIBRARY',
                style: TextStyle(
                    fontFamily: AppTheme.mono,
                    color: AppTheme.ink,
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -1)),
            Obx(() {
              final hidden = ctrl.hiddenCount.value;
              final count = ctrl.songs.length.toString().padLeft(3, '0');
              return GestureDetector(
                onTap: hidden == 0 ? null : () => _confirmUnhide(ctrl),
                child: Text(
                    hidden == 0
                        ? '$count TRACKS'
                        : '$count TRACKS · $hidden HIDDEN',
                    style: AppTheme.label.copyWith(color: AppTheme.ink54)),
              );
            }),
          ]),
        ),
        IconButton(
          icon: const Icon(Icons.shuffle_sharp, color: AppTheme.ink),
          tooltip: 'Shuffle all',
          onPressed: ctrl.shuffleAll,
        ),
        IconButton(
          icon: const Icon(Icons.playlist_play_sharp, color: AppTheme.ink),
          tooltip: 'Playlists',
          onPressed: () => Get.to(() => const PlaylistScreen()),
        ),
        IconButton(
          icon: const Icon(Icons.refresh_sharp, color: AppTheme.ink),
          onPressed: ctrl.loadSongs,
        ),
      ]),
    );
  }

  void _confirmUnhide(PlayerController ctrl) {
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Show hidden files?'),
        content: Text(
            '${ctrl.hiddenCount.value} hidden files will return to the library.',
            style: const TextStyle(color: AppTheme.ink70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('CANCEL'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              ctrl.unhideAll();
            },
            child: const Text('SHOW ALL'),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context, PlayerController ctrl) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: CompositedTransformTarget(
        link: _layerLink,
        child: TextField(
          controller: _searchCtrl,
          style: const TextStyle(color: AppTheme.ink, fontSize: 14),
          decoration: InputDecoration(
            hintText: 'Search songs...',
            hintStyle: const TextStyle(color: AppTheme.ink30),
            prefixIcon:
                const Icon(Icons.search_sharp, color: AppTheme.ink38, size: 20),
            suffixIcon: Obx(() => ctrl.searchQuery.value.isNotEmpty
                ? IconButton(
                    icon: const Icon(Icons.clear,
                        color: AppTheme.ink38, size: 18),
                    onPressed: () {
                      _searchCtrl.clear();
                      ctrl.filterSongs('');
                      _removeSuggestions();
                    },
                  )
                : const SizedBox.shrink()),
            filled: true,
            fillColor: AppTheme.surface,
            border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
                borderSide: AppTheme.line),
            focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(4),
                borderSide:
                    const BorderSide(color: AppTheme.primary, width: 3)),
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
          ),
          onChanged: (q) {
            ctrl.filterSongs(q);
            final suggestions = ctrl.getSearchSuggestions(q);
            if (suggestions.isNotEmpty && q.trim().isNotEmpty) {
              _showSuggestions(context, ctrl, suggestions);
            } else {
              _removeSuggestions();
            }
          },
          onSubmitted: (_) => _removeSuggestions(),
          onTapOutside: (_) => _removeSuggestions(),
        ),
      ),
    );
  }

  Widget _buildSongList(BuildContext context, PlayerController ctrl) {
    return Obx(() {
      if (ctrl.isLoading.value) {
        return const Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(color: AppTheme.primary),
            SizedBox(height: 16),
            Text('Scanning library...',
                style: TextStyle(color: AppTheme.ink38)),
          ]),
        );
      }
      if (ctrl.filteredSongs.isEmpty) {
        return Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(
                ctrl.songs.isEmpty
                    ? Icons.library_music_sharp
                    : Icons.search_off_sharp,
                size: 56,
                color: AppTheme.ink12),
            const SizedBox(height: 12),
            Text(ctrl.songs.isEmpty ? 'No music found' : 'No results',
                style: const TextStyle(color: AppTheme.ink54, fontSize: 16)),
            if (ctrl.songs.isEmpty) ...[
              const SizedBox(height: 6),
              const Text('Copy songs to the Music or Download folder',
                  style: TextStyle(color: AppTheme.ink30, fontSize: 13)),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: ctrl.loadSongs,
                icon: const Icon(Icons.refresh_sharp, size: 18),
                label: const Text('Retry'),
                style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: AppTheme.ink),
              ),
            ],
          ]),
        );
      }

      return ListView.builder(
        itemCount: ctrl.filteredSongs.length,
        itemExtent: 72,
        addRepaintBoundaries: true,
        addAutomaticKeepAlives: false,
        padding: const EdgeInsets.only(bottom: 8),
        itemBuilder: (_, i) {
          final song = ctrl.filteredSongs[i];

          return RepaintBoundary(
            child: Obx(() {
              final artPath = _artPath(song.path);
              final hasArt = artPath != null && File(artPath).existsSync();
              final isCurrent = ctrl.isCurrentSong(song.path);

              return InkWell(
                onTap: () async {
                  _removeSuggestions();
                  await ctrl.playSongFile(song);
                  Get.to(() => const NowPlayingScreen(),
                      transition: Transition.downToUp);
                },
                onLongPress: () => _showSongOptions(context, ctrl, song, i),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: isCurrent ? AppTheme.primary : Colors.transparent,
                    border: const Border(
                      bottom: BorderSide(color: AppTheme.ink12, width: 1),
                    ),
                  ),
                  child: Row(children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppTheme.surface,
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(color: AppTheme.ink, width: 2),
                        image: hasArt
                            ? DecorationImage(
                                image: ResizeImage(FileImage(File(artPath)),
                                    width: 132),
                                fit: BoxFit.cover)
                            : null,
                      ),
                      child: hasArt
                          ? null
                          : isCurrent && ctrl.isPlaying.value
                              ? const Icon(Icons.equalizer_sharp,
                                  color: AppTheme.ink, size: 20)
                              : Icon(_iconForExt(song.ext),
                                  color:
                                      isCurrent ? AppTheme.ink : AppTheme.ink30,
                                  size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(_displayTitle(song),
                              style: TextStyle(
                                color: AppTheme.ink,
                                fontWeight: isCurrent
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                                fontSize: 14,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 2),
                          Text(_displaySubtitle(song).toUpperCase(),
                              style: TextStyle(
                                  fontFamily: AppTheme.mono,
                                  color:
                                      isCurrent ? AppTheme.ink : AppTheme.ink54,
                                  fontSize: 10),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                        ],
                      ),
                    ),
                    if (isCurrent)
                      const Icon(Icons.volume_up_sharp,
                          color: AppTheme.ink, size: 16),
                  ]),
                ),
              );
            }),
          );
        },
      );
    });
  }

  String? _artPath(String path) {
    try {
      return Get.find<MetadataService>().artImagePath(path);
    } catch (_) {
      return null;
    }
  }

  String _displayTitle(SongFile song) {
    try {
      final svc = Get.find<MetadataService>();
      return svc.displayTitle(song.path, song.name);
    } catch (_) {
      return song.name;
    }
  }

  String _displaySubtitle(SongFile song) {
    try {
      final svc = Get.find<MetadataService>();
      final artist = svc.displayArtist(song.path);
      if (artist != 'Unknown Artist') return artist;
    } catch (_) {}
    return song.ext.toUpperCase();
  }

  void _showSongOptions(
      BuildContext context, PlayerController ctrl, SongFile song, int index) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: AppTheme.sheetShape,
      builder: (_) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 8),
          Container(
              width: 36,
              height: 4,
              decoration: BoxDecoration(
                  color: AppTheme.ink24,
                  borderRadius: BorderRadius.circular(2))),
          const SizedBox(height: 12),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(song.name,
                style: const TextStyle(
                    color: AppTheme.ink,
                    fontWeight: FontWeight.bold,
                    fontSize: 15),
                maxLines: 1,
                overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(height: 16),
          ListTile(
            leading: const Icon(Icons.edit_sharp, color: AppTheme.primary),
            title: const Text('Edit Song Info',
                style: TextStyle(color: AppTheme.ink)),
            subtitle: const Text('Change title, artist, album & art',
                style: TextStyle(color: AppTheme.ink38, fontSize: 12)),
            onTap: () {
              Get.back();
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (_) => EditMetadataSheet(song: song),
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.queue_play_next_sharp,
                color: AppTheme.primary),
            title:
                const Text('Play Next', style: TextStyle(color: AppTheme.ink)),
            subtitle: const Text('Insert after current song',
                style: TextStyle(color: AppTheme.ink38, fontSize: 12)),
            onTap: () {
              Get.back();
              ctrl.addToPlayNext(song);
            },
          ),
          if (!ctrl.isCurrentSong(song.path))
            ListTile(
              leading: const Icon(Icons.visibility_off_sharp,
                  color: AppTheme.primary),
              title: const Text('Hide from Library',
                  style: TextStyle(color: AppTheme.ink)),
              subtitle: const Text('Not a song? Remove it from the list',
                  style: TextStyle(color: AppTheme.ink38, fontSize: 12)),
              onTap: () {
                Get.back();
                ctrl.hideSong(song);
              },
            ),
          const SizedBox(height: 16),
        ],
      ),
    );
  }

  IconData _iconForExt(String ext) {
    return switch (ext.toLowerCase()) {
      'mp3' => Icons.music_note_sharp,
      'flac' => Icons.high_quality_sharp,
      'm4a' => Icons.audiotrack_sharp,
      'weba' || 'opus' || 'ogg' => Icons.graphic_eq_sharp,
      _ => Icons.audio_file_sharp,
    };
  }
}

class _MiniPlayer extends StatefulWidget {
  final PlayerController ctrl;
  const _MiniPlayer({required this.ctrl});

  @override
  State<_MiniPlayer> createState() => _MiniPlayerState();
}

class _MiniPlayerState extends State<_MiniPlayer> {
  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final ctrl = widget.ctrl;
      if (ctrl.currentSong == null) return const SizedBox.shrink();
      final song = ctrl.currentSong!;

      String displayTitle = song.name;
      String displayArtist = '';
      String? artPath;
      try {
        final svc = Get.find<MetadataService>();
        displayTitle = svc.displayTitle(song.path, song.name);
        final a = svc.displayArtist(song.path);
        if (a != 'Unknown Artist') displayArtist = a;
        artPath = svc.artImagePath(song.path);
      } catch (_) {}
      final hasArt = artPath != null && File(artPath).existsSync();

      return GestureDetector(
        onTap: () => Get.to(() => const NowPlayingScreen(),
            transition: Transition.downToUp),
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          decoration: AppTheme.brutal(shadow: 4),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                    color: AppTheme.yellow,
                    borderRadius: BorderRadius.circular(4),
                    border: Border.all(color: AppTheme.ink, width: 2),
                    image: hasArt
                        ? DecorationImage(
                            image: ResizeImage(FileImage(File(artPath)),
                                width: 114),
                            fit: BoxFit.cover)
                        : null),
                child: hasArt
                    ? null
                    : const Icon(Icons.music_note_sharp,
                        color: AppTheme.ink, size: 18),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(displayTitle,
                          style: const TextStyle(
                              color: AppTheme.ink,
                              fontWeight: FontWeight.w600,
                              fontSize: 13),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      Text(
                        (displayArtist.isNotEmpty
                                ? displayArtist
                                : ctrl.queueSource.value)
                            .toUpperCase(),
                        style: const TextStyle(
                            fontFamily: AppTheme.mono,
                            color: AppTheme.ink54,
                            fontSize: 10),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ]),
              ),
              IconButton(
                  icon: const Icon(Icons.skip_previous_sharp,
                      color: AppTheme.ink70),
                  onPressed: ctrl.playPrev,
                  iconSize: 20,
                  padding: EdgeInsets.zero),
              Container(
                width: 36,
                height: 36,
                decoration: AppTheme.brutal(color: AppTheme.primary, shadow: 2),
                child: IconButton(
                  icon: Icon(
                      ctrl.isPlaying.value
                          ? Icons.pause_sharp
                          : Icons.play_arrow_sharp,
                      color: AppTheme.ink),
                  onPressed: ctrl.togglePlay,
                  iconSize: 20,
                  padding: EdgeInsets.zero,
                ),
              ),
              IconButton(
                  icon:
                      const Icon(Icons.skip_next_sharp, color: AppTheme.ink70),
                  onPressed: ctrl.playNext,
                  iconSize: 20,
                  padding: EdgeInsets.zero),
            ]),
            const SizedBox(height: 6),
            _MiniSeekBar(ctrl: ctrl),
          ]),
        ),
      );
    });
  }
}

class _MiniSeekBar extends StatefulWidget {
  final PlayerController ctrl;
  const _MiniSeekBar({required this.ctrl});

  @override
  State<_MiniSeekBar> createState() => _MiniSeekBarState();
}

class _MiniSeekBarState extends State<_MiniSeekBar> {
  double? _dragValue;

  @override
  Widget build(BuildContext context) {
    return SliderTheme(
      data: SliderTheme.of(context).copyWith(
        trackHeight: 4,
        thumbShape: const FaderThumbShape(width: 8, height: 14),
        overlayShape: SliderComponentShape.noOverlay,
        activeTrackColor: AppTheme.primary,
        inactiveTrackColor: AppTheme.ink12,
        thumbColor: AppTheme.surface,
      ),
      child: Obx(() {
        final ctrl = widget.ctrl;
        final dur = ctrl.duration.value.inSeconds.toDouble();
        final max = dur <= 0 ? 1.0 : dur;
        final pos = _dragValue ?? ctrl.position.value.inSeconds.toDouble();
        return Slider(
          value: pos.clamp(0, max),
          max: max,
          onChangeStart: (v) => setState(() => _dragValue = v),
          onChanged: dur > 0 ? (v) => setState(() => _dragValue = v) : null,
          onChangeEnd: (v) {
            ctrl.seek(v);
            setState(() => _dragValue = null);
          },
        );
      }),
    );
  }
}
