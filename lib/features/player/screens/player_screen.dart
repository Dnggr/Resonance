import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cyber.dart';
import '../../equalizer/screens/equalizer_screen.dart';
import '../../library/screens/collection_screen.dart';
import '../../library/screens/fix_info_screen.dart';
import '../../library/screens/for_you_screen.dart';
import '../../library/song_widgets.dart';
import '../../playlist/screens/playlist_screen.dart';
import '../controllers/player_controller.dart';
import 'now_playing_screen.dart' show nowPlayingArtTag;

/// Library home: For You / Songs / Albums / Artists / Genres / Folders.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});
  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen>
    with SingleTickerProviderStateMixin {
  static const _tabs = ['For You', 'Songs', 'Albums', 'Artists', 'Genres', 'Folders'];
  late final TabController _tabCtrl = TabController(length: _tabs.length, vsync: this);
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  bool _searching = false;

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _toggleSearch(PlayerController ctrl) {
    setState(() => _searching = !_searching);
    if (_searching) {
      _tabCtrl.animateTo(_tabs.indexOf('Songs'));
      _searchFocus.requestFocus();
    } else {
      _searchCtrl.clear();
      ctrl.filterSongs('');
      _searchFocus.unfocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PlayerController>();
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          _header(ctrl),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            child: _searching ? _searchBar(ctrl) : const SizedBox(width: double.infinity),
          ),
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
                for (var i = 0; i < _tabs.length; i++)
                  Tab(
                    child: Row(children: [
                      Text('0${i + 1}',
                          style: AppTheme.label
                              .copyWith(color: AppTheme.primary, fontSize: 9)),
                      const SizedBox(width: 6),
                      Text(_tabs[i].toUpperCase()),
                    ]),
                  ),
              ],
            ),
          ),
          Expanded(
            child: Obx(() {
              if (ctrl.isLoading.value && ctrl.songs.isEmpty) {
                return const _Scanning();
              }
              if (ctrl.songs.isEmpty) return _Empty(ctrl: ctrl);
              // Tabs change by tapping the bar only: a sideways swipe on a
              // song row means play next / queue, never "next tab".
              return TabBarView(
                  controller: _tabCtrl,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                ForYouTab(ctrl: ctrl),
                _SongsTab(ctrl: ctrl),
                _AlbumsTab(ctrl: ctrl),
                _GroupTab(ctrl: ctrl, kind: CollectionKind.artist),
                _GroupTab(ctrl: ctrl, kind: CollectionKind.genre),
                _GroupTab(ctrl: ctrl, kind: CollectionKind.folder),
              ]);
            }),
          ),
          MiniPlayer(ctrl: ctrl),
        ]),
      ),
    );
  }

  Widget _header(PlayerController ctrl) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 8, 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 8, height: 8, color: AppTheme.primary),
              const SizedBox(width: 8),
              Text('RESONANCE // AUDIO',
                  style: AppTheme.label.copyWith(color: AppTheme.ink54, fontSize: 9)),
            ]),
            const SizedBox(height: 10),
            const Text('Library', style: AppTheme.display),
            const SizedBox(height: 8),
            Obx(() {
              final songs = ctrl.songs;
              final albums = songs.map(ctrl.albumOf).toSet().length;
              final artists = songs.map(ctrl.artistOf).toSet().length;
              final hidden = ctrl.hiddenCount.value;
              return Text(
                  '${songs.length.toString().padLeft(3, '0')} TRK · '
                  '${albums.toString().padLeft(2, '0')} ALB · '
                  '${artists.toString().padLeft(2, '0')} ART'
                  '${hidden > 0 ? ' · $hidden HID' : ''}',
                  style: AppTheme.label.copyWith(color: AppTheme.cyan, fontSize: 10));
            }),
          ]),
        ),
        IconButton(
          icon: Icon(_searching ? Icons.close_sharp : Icons.search_sharp),
          tooltip: 'Search',
          onPressed: () => _toggleSearch(ctrl),
        ),
        IconButton(
          icon: const Icon(Icons.tune_sharp),
          tooltip: 'Equalizer',
          onPressed: () => Get.to(() => const EqualizerScreen()),
        ),
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert_sharp),
          onSelected: (v) {
            switch (v) {
              case 'shuffle':
                ctrl.shuffleAll();
                openNowPlaying();
              case 'playlists':
                Get.to(() => const PlaylistScreen());
              case 'refresh':
                ctrl.loadSongs();
              case 'fix':
                openFixInfo();
              case 'hidden':
                _confirmUnhide(ctrl);
            }
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'shuffle', child: Text('Shuffle all')),
            const PopupMenuItem(value: 'playlists', child: Text('Playlists')),
            const PopupMenuItem(value: 'fix', child: Text('Fix song info')),
            const PopupMenuItem(value: 'refresh', child: Text('Rescan library')),
            if (ctrl.hiddenCount.value > 0)
              PopupMenuItem(
                  value: 'hidden',
                  child: Text('Show ${ctrl.hiddenCount.value} hidden')),
          ],
        ),
      ]),
    );
  }

  Widget _searchBar(PlayerController ctrl) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: TextField(
        controller: _searchCtrl,
        focusNode: _searchFocus,
        style: const TextStyle(color: AppTheme.ink, fontSize: 15),
        decoration: const InputDecoration(
          hintText: 'Title, artist or album',
          prefixIcon: Icon(Icons.search_sharp, color: AppTheme.primary, size: 20),
          contentPadding: EdgeInsets.symmetric(vertical: 12),
        ),
        onChanged: ctrl.filterSongs,
      ),
    );
  }

  void _confirmUnhide(PlayerController ctrl) {
    showDialog<void>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('SHOW HIDDEN FILES?'),
        content: Text(
            '${ctrl.hiddenCount.value} hidden files will return to the library.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(d).pop(), child: const Text('CANCEL')),
          ElevatedButton(
            onPressed: () {
              Navigator.of(d).pop();
              ctrl.unhideAll();
            },
            child: const Text('SHOW ALL'),
          ),
        ],
      ),
    );
  }
}

class _Scanning extends StatelessWidget {
  const _Scanning();
  @override
  Widget build(BuildContext context) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const SizedBox(
              width: 120, child: LinearProgressIndicator(minHeight: 2)),
          const SizedBox(height: 14),
          Text('SCANNING LIBRARY',
              style: AppTheme.label.copyWith(color: AppTheme.ink54)),
        ]),
      );
}

class _Empty extends StatelessWidget {
  final PlayerController ctrl;
  const _Empty({required this.ctrl});
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text('00', style: AppTheme.display.copyWith(color: AppTheme.primary, fontSize: 72)),
              const Text('No music found',
                  style: TextStyle(color: AppTheme.ink, fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              const Text('Put songs in the Music or Download folder, then rescan.',
                  style: TextStyle(color: AppTheme.ink54, fontSize: 14)),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: ctrl.loadSongs,
                icon: const Icon(Icons.refresh_sharp, size: 18),
                label: const Text('RESCAN'),
              ),
            ]),
      );
}

// ───────────────────────── Songs ─────────────────────────

class _SongsTab extends StatefulWidget {
  final PlayerController ctrl;
  const _SongsTab({required this.ctrl});
  @override
  State<_SongsTab> createState() => _SongsTabState();
}

class _SongsTabState extends State<_SongsTab>
    with AutomaticKeepAliveClientMixin {
  final ScrollController _scroll = ScrollController();

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  String _keyFor(SongFile s) {
    final c = widget.ctrl;
    return switch (c.sort.value) {
      SongSort.artist => c.artistOf(s),
      SongSort.album => c.albumOf(s),
      _ => c.titleOf(s),
    };
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ctrl = widget.ctrl;
    return Obx(() {
      final list = ctrl.filteredSongs.toList();
      final alpha = ctrl.searchQuery.value.isEmpty &&
          !ctrl.sortDescending.value &&
          {SongSort.title, SongSort.artist, SongSort.album}.contains(ctrl.sort.value);
      return Column(children: [
        _SortBar(ctrl: ctrl, count: list.length),
        Expanded(
          child: list.isEmpty
              ? Center(
                  child: Text('NO MATCHES',
                      style: AppTheme.label.copyWith(color: AppTheme.ink38)))
              : Row(children: [
                  Expanded(
                    child: ListView.builder(
                      controller: _scroll,
                      itemCount: list.length,
                      itemExtent: songTileExtent,
                      itemBuilder: (_, i) => SongTile(
                        song: list[i],
                        onTap: () {
                          FocusScope.of(context).unfocus();
                          ctrl.playSongFile(list[i]);
                          openNowPlaying();
                        },
                      ),
                    ),
                  ),
                  if (alpha && list.length > 30)
                    Padding(
                      padding: const EdgeInsets.only(right: 4, top: 6, bottom: 6),
                      child: AlphaScroller(
                          keys: list.map(_keyFor).toList(),
                          controller: _scroll,
                          itemExtent: songTileExtent),
                    ),
                ]),
        ),
      ]);
    });
  }
}

class _SortBar extends StatelessWidget {
  final PlayerController ctrl;
  final int count;
  const _SortBar({required this.ctrl, required this.count});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 40,
      padding: const EdgeInsets.only(left: 16, right: 4),
      decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: AppTheme.ink10))),
      child: Row(children: [
        Text('$count', style: AppTheme.label.copyWith(color: AppTheme.ink)),
        const SizedBox(width: 6),
        Text('ITEMS', style: AppTheme.label.copyWith(color: AppTheme.ink38)),
        const Spacer(),
        PopupMenuButton<SongSort>(
          onSelected: ctrl.setSort,
          itemBuilder: (_) => [
            for (final s in SongSort.values)
              PopupMenuItem(
                value: s,
                child: Row(children: [
                  Expanded(child: Text(s.label)),
                  if (ctrl.sort.value == s)
                    Icon(
                        ctrl.sortDescending.value
                            ? Icons.arrow_downward_sharp
                            : Icons.arrow_upward_sharp,
                        size: 16,
                        color: AppTheme.primary),
                ]),
              ),
          ],
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(children: [
              Text('SORT / ', style: AppTheme.label.copyWith(color: AppTheme.ink38)),
              Text(ctrl.sort.value.label.toUpperCase(),
                  style: AppTheme.label.copyWith(color: AppTheme.primary)),
              const SizedBox(width: 4),
              Icon(
                  ctrl.sortDescending.value
                      ? Icons.arrow_downward_sharp
                      : Icons.arrow_upward_sharp,
                  size: 14,
                  color: AppTheme.primary),
            ]),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.shuffle_sharp, size: 20),
          tooltip: 'Shuffle these',
          onPressed: () {
            ctrl.shuffleAll(ctrl.filteredSongs.toList());
            openNowPlaying();
          },
        ),
      ]),
    );
  }
}

// ───────────────────────── Albums ─────────────────────────

class _AlbumsTab extends StatefulWidget {
  final PlayerController ctrl;
  const _AlbumsTab({required this.ctrl});
  @override
  State<_AlbumsTab> createState() => _AlbumsTabState();
}

class _AlbumsTabState extends State<_AlbumsTab>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ctrl = widget.ctrl;
    return Obx(() {
      final groups = ctrl.groupBy(ctrl.albumOf).entries.toList();
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 2,
          mainAxisSpacing: 18,
          crossAxisSpacing: 14,
          childAspectRatio: 0.74,
        ),
        itemCount: groups.length,
        itemBuilder: (_, i) {
          final g = groups[i];
          final first = g.value.first;
          return GestureDetector(
            onTap: () => openCollection(CollectionKind.album, g.key),
            child: LayoutBuilder(builder: (_, box) {
              final w = box.maxWidth;
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Stack(children: [
                  ArtThumb(
                      path: first.path,
                      size: w,
                      decodeWidth: 384,
                      cutCorner: true,
                      icon: Icons.album_sharp),
                  Positioned(
                    left: 0,
                    bottom: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      color: AppTheme.background,
                      child: Text((i + 1).toString().padLeft(2, '0'),
                          style: AppTheme.label
                              .copyWith(color: AppTheme.primary, fontSize: 9)),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Text(g.key,
                    style: const TextStyle(
                        color: AppTheme.ink,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 2),
                Text('${ctrl.artistOf(first)} · ${g.value.length}'.toUpperCase(),
                    style: const TextStyle(
                        fontFamily: AppTheme.mono,
                        color: AppTheme.ink54,
                        fontSize: 9),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ]);
            }),
          );
        },
      );
    });
  }
}

// ───────────────────────── Artists / Genres / Folders ─────────────────────────

class _GroupTab extends StatefulWidget {
  final PlayerController ctrl;
  final CollectionKind kind;
  const _GroupTab({required this.ctrl, required this.kind});
  @override
  State<_GroupTab> createState() => _GroupTabState();
}

class _GroupTabState extends State<_GroupTab>
    with AutomaticKeepAliveClientMixin {
  static const _extent = 68.0;
  final ScrollController _scroll = ScrollController();

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ctrl = widget.ctrl;
    final kind = widget.kind;
    return Obx(() {
      final groups =
          ctrl.groupBy((s) => kind.keyOf(ctrl, s)).entries.toList();
      if (kind == CollectionKind.folder) {
        groups.sort((a, b) => folderName(a.key)
            .toLowerCase()
            .compareTo(folderName(b.key).toLowerCase()));
      }
      final names = groups
          .map((g) => kind == CollectionKind.folder ? folderName(g.key) : g.key)
          .toList();
      return Row(children: [
        Expanded(
          child: ListView.builder(
            controller: _scroll,
            itemExtent: _extent,
            itemCount: groups.length,
            itemBuilder: (_, i) {
              final g = groups[i];
              final albums = kind == CollectionKind.artist
                  ? g.value.map(ctrl.albumOf).toSet().length
                  : 0;
              return InkWell(
                onTap: () => openCollection(kind, g.key),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  decoration: const BoxDecoration(
                      border: Border(bottom: BorderSide(color: AppTheme.ink10))),
                  child: Row(children: [
                    SizedBox(
                      width: 36,
                      child: Text((i + 1).toString().padLeft(2, '0'),
                          style: AppTheme.label.copyWith(color: AppTheme.primary)),
                    ),
                    if (kind == CollectionKind.artist) ...[
                      ArtThumb(
                          path: g.value.first.path,
                          size: 44,
                          icon: Icons.person_sharp),
                      const SizedBox(width: 12),
                    ] else ...[
                      Icon(
                          kind == CollectionKind.folder
                              ? Icons.folder_open_sharp
                              : Icons.graphic_eq_sharp,
                          color: AppTheme.ink54,
                          size: 20),
                      const SizedBox(width: 14),
                    ],
                    Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Text(names[i],
                                style: const TextStyle(
                                    color: AppTheme.ink,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                            const SizedBox(height: 3),
                            Text(
                                kind == CollectionKind.folder
                                    ? g.key
                                    : kind == CollectionKind.artist
                                        ? '$albums ALBUMS'
                                        : 'GENRE',
                                style: const TextStyle(
                                    fontFamily: AppTheme.mono,
                                    color: AppTheme.ink38,
                                    fontSize: 9),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis),
                          ]),
                    ),
                    Text(g.value.length.toString().padLeft(2, '0'),
                        style: AppTheme.label.copyWith(color: AppTheme.cyan)),
                    const SizedBox(width: 4),
                    const Icon(Icons.chevron_right_sharp,
                        color: AppTheme.ink24, size: 18),
                  ]),
                ),
              );
            },
          ),
        ),
        if (groups.length > 30)
          Padding(
            padding: const EdgeInsets.only(right: 4, top: 6, bottom: 6),
            child: AlphaScroller(keys: names, controller: _scroll, itemExtent: _extent),
          ),
      ]);
    });
  }
}

// ───────────────────────── Mini player ─────────────────────────

class MiniPlayer extends StatelessWidget {
  final PlayerController ctrl;
  const MiniPlayer({super.key, required this.ctrl});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final song = ctrl.currentSong;
      if (song == null) return const SizedBox.shrink();
      final total = ctrl.duration.value.inMilliseconds;
      final progress =
          total <= 0 ? 0.0 : (ctrl.position.value.inMilliseconds / total).clamp(0.0, 1.0);
      return GestureDetector(
        onTap: openNowPlaying,
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) < -300) {
            Haptics.tick();
            openNowPlaying();
          }
        },
        onHorizontalDragEnd: (d) {
          final v = d.primaryVelocity ?? 0;
          if (v < -300) {
            Haptics.tick();
            ctrl.playNext();
          }
          if (v > 300) {
            Haptics.tick();
            ctrl.playPrev();
          }
        },
        child: Container(
          decoration: const BoxDecoration(
            color: AppTheme.surface,
            border: Border(top: BorderSide(color: AppTheme.ink12)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: progress,
                child: Container(
                  height: 2,
                  decoration: BoxDecoration(color: AppTheme.primary, boxShadow: [
                    BoxShadow(color: AppTheme.primary.withValues(alpha: 0.6), blurRadius: 6)
                  ]),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
              child: Row(children: [
                Hero(
                  tag: nowPlayingArtTag,
                  child: ArtThumb(path: song.path, size: 44, active: true),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(ctrl.titleOf(song),
                            style: const TextStyle(
                                color: AppTheme.ink,
                                fontWeight: FontWeight.w700,
                                fontSize: 14),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 2),
                        Text(ctrl.artistOf(song).toUpperCase(),
                            style: const TextStyle(
                                fontFamily: AppTheme.mono,
                                color: AppTheme.ink54,
                                fontSize: 10),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                      ]),
                ),
                CyberKey(
                  icon: ctrl.isPlaying.value
                      ? Icons.pause_sharp
                      : Icons.play_arrow_sharp,
                  primary: true,
                  size: 42,
                  onTap: ctrl.togglePlay,
                ),
                IconButton(
                  icon: const Icon(Icons.skip_next_sharp),
                  onPressed: () {
                    Haptics.tap();
                    ctrl.playNext();
                  },
                ),
              ]),
            ),
          ]),
        ),
      );
    });
  }
}
