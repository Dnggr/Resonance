import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/services/listening.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cyber.dart';
import '../../player/controllers/player_controller.dart';
import '../song_widgets.dart';

/// Songs for each of [kinds], resolved from the current library. The
/// library lookups are built once and shared by every list.
Map<SmartList, List<SongFile>> smartSongs(
    Iterable<SmartList> kinds, PlayerController ctrl, ListeningService svc) {
  final byPath = {for (final s in ctrl.songs) s.path: s};
  final paths = byPath.keys.toList();
  final pathSet = byPath.keys.toSet();
  final stats = svc.stats;
  final favorites = svc.favorites.toSet();
  final now = DateTime.now();
  return {
    for (final kind in kinds)
      kind: [
        for (final p in smartPaths(kind, stats, favorites, paths, now,
            librarySet: pathSet))
          byPath[p]!
      ],
  };
}

void _play(PlayerController ctrl, List<SongFile> songs, int index, String source) {
  ctrl.shuffleEnabled.value = false;
  ctrl.playList(songs, index, source);
  openNowPlaying();
}

void _shuffle(PlayerController ctrl, List<SongFile> songs, String source) {
  ctrl.shuffleAll(songs, source);
  openNowPlaying();
}

void openSmartList(SmartList kind) => Get.to(() => SmartListScreen(kind: kind));

/// First library tab: what you like and what you've been playing.
class ForYouTab extends StatelessWidget {
  final PlayerController ctrl;
  const ForYouTab({super.key, required this.ctrl});

  @override
  Widget build(BuildContext context) {
    final svc = Get.find<ListeningService>();
    return Obx(() {
      ctrl.songs.length;
      svc.favorites.length;
      final lists = smartSongs(SmartList.values, ctrl, svc);
      final fresh = lists[SmartList.recent]!.isEmpty && lists[SmartList.favorites]!.isEmpty;
      return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        if (fresh)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 4),
            child: Text('Play some music — this fills up as you listen.',
                style: AppTheme.label.copyWith(color: AppTheme.ink54)),
          ),
        for (final (i, kind) in SmartList.values.indexed)
          if (lists[kind]!.isNotEmpty)
            _Section(
              index: '0${i + 1}',
              kind: kind,
              songs: lists[kind]!,
              ctrl: ctrl,
              strip: kind == SmartList.recent || kind == SmartList.rediscover,
            ),
      ]);
    });
  }
}

class _Section extends StatelessWidget {
  final String index;
  final SmartList kind;
  final List<SongFile> songs;
  final PlayerController ctrl;
  final bool strip;
  const _Section({
    required this.index,
    required this.kind,
    required this.songs,
    required this.ctrl,
    required this.strip,
  });

  @override
  Widget build(BuildContext context) {
    final rows = songs.take(5).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 22, 8, 10),
        child: InkWell(
          onTap: () => openSmartList(kind),
          child: SectionLabel(index, '${kind.label} · ${songs.length}',
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                CyberKey(
                    icon: Icons.play_arrow_sharp,
                    size: 36,
                    tooltip: 'Play',
                    onTap: () => _play(ctrl, songs, 0, kind.label)),
                const SizedBox(width: 8),
                CyberKey(
                    icon: Icons.shuffle_sharp,
                    size: 36,
                    tooltip: 'Shuffle',
                    onTap: () => _shuffle(ctrl, songs, kind.label)),
                const Icon(Icons.chevron_right_sharp, color: AppTheme.ink38),
              ])),
        ),
      ),
      if (strip)
        SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 20),
            itemCount: songs.length,
            separatorBuilder: (_, __) => const SizedBox(width: 12),
            itemBuilder: (_, i) {
              final s = songs[i];
              return GestureDetector(
                onTap: () => _play(ctrl, songs, i, kind.label),
                onLongPress: () => showSongOptions(context, s),
                child: SizedBox(
                  width: 96,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    ArtThumb(path: s.path, size: 96, decodeWidth: 288, cutCorner: true),
                    const SizedBox(height: 6),
                    Text(ctrl.titleOf(s),
                        style: const TextStyle(
                            color: AppTheme.ink, fontSize: 12, fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    Text(ctrl.artistOf(s).toUpperCase(),
                        style: AppTheme.label.copyWith(color: AppTheme.ink54, fontSize: 9),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ]),
                ),
              );
            },
          ),
        )
      else
        for (final (i, s) in rows.indexed)
          SongTile(
            song: s,
            number: i + 1,
            detail: _detail(kind, ctrl, s),
            onTap: () => _play(ctrl, songs, i, kind.label),
          ),
    ]);
  }
}

String? _detail(SmartList kind, PlayerController ctrl, SongFile s) {
  if (kind != SmartList.mostPlayed) return null;
  final n = Get.find<ListeningService>().stats[s.path]?.count ?? 0;
  return '${ctrl.artistOf(s)} · $n ${n == 1 ? 'PLAY' : 'PLAYS'}';
}

/// The whole list behind a For You section.
class SmartListScreen extends StatelessWidget {
  final SmartList kind;
  const SmartListScreen({super.key, required this.kind});

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PlayerController>();
    final svc = Get.find<ListeningService>();
    return Scaffold(
      body: SafeArea(
        child: Obx(() {
          ctrl.songs.length;
          svc.favorites.length;
          final songs = smartSongs([kind], ctrl, svc)[kind]!;
          return CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Row(children: [
                  IconButton(icon: const Icon(Icons.arrow_back_sharp), onPressed: () => closeScreen(context)),
                  const Spacer(),
                  Text('FOR YOU', style: AppTheme.label.copyWith(color: AppTheme.primary)),
                  const SizedBox(width: 12),
                ]),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(kind.label, style: AppTheme.display.copyWith(fontSize: 30)),
                  const SizedBox(height: 6),
                  Text('${songs.length.toString().padLeft(2, '0')} TRACKS',
                      style: AppTheme.label.copyWith(color: AppTheme.cyan)),
                  const SizedBox(height: 16),
                  Row(children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: songs.isEmpty ? null : () => _play(ctrl, songs, 0, kind.label),
                        icon: const Icon(Icons.play_arrow_sharp, size: 18),
                        label: const Text('PLAY'),
                        style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14)),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: songs.isEmpty ? null : () => _shuffle(ctrl, songs, kind.label),
                        icon: const Icon(Icons.shuffle_sharp, size: 18),
                        label: const Text('SHUFFLE'),
                        style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 14)),
                      ),
                    ),
                  ]),
                ]),
              ),
            ),
            const SliverToBoxAdapter(child: Divider(height: 1, color: AppTheme.ink12)),
            if (songs.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text('Nothing here yet.',
                      style: AppTheme.label.copyWith(color: AppTheme.ink54)),
                ),
              ),
            SliverFixedExtentList(
              itemExtent: songTileExtent,
              delegate: SliverChildBuilderDelegate(
                (_, i) => SongTile(
                  song: songs[i],
                  number: i + 1,
                  detail: _detail(kind, ctrl, songs[i]),
                  onTap: () => _play(ctrl, songs, i, kind.label),
                ),
                childCount: songs.length,
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ]);
        }),
      ),
    );
  }
}
