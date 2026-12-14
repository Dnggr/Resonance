import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cyber.dart';
import '../../player/controllers/player_controller.dart';
import '../song_widgets.dart';

enum CollectionKind { album, artist, genre, folder }

extension CollectionKindLabel on CollectionKind {
  String get label => switch (this) {
        CollectionKind.album => 'Album',
        CollectionKind.artist => 'Artist',
        CollectionKind.genre => 'Genre',
        CollectionKind.folder => 'Folder',
      };

  String keyOf(PlayerController c, SongFile s) => switch (this) {
        CollectionKind.album => c.albumOf(s),
        CollectionKind.artist => c.artistOf(s),
        CollectionKind.genre => c.genreOf(s),
        CollectionKind.folder => s.folder,
      };
}

void openCollection(CollectionKind kind, String key) =>
    Get.to(() => CollectionScreen(kind: kind, keyValue: key));

String folderName(String path) {
  final parts = path.split('/').where((p) => p.isNotEmpty).toList();
  return parts.isEmpty ? '/' : parts.last;
}

class CollectionScreen extends StatelessWidget {
  final CollectionKind kind;
  final String keyValue;
  const CollectionScreen({super.key, required this.kind, required this.keyValue});

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PlayerController>();
    return Scaffold(
      body: SafeArea(
        child: Obx(() {
          final raw = ctrl.songs.where((s) => kind.keyOf(ctrl, s) == keyValue);
          final songs = kind == CollectionKind.album
              ? ctrl.albumOrder(raw)
              : ctrl.sorted(raw, by: SongSort.title, desc: false);
          final title = kind == CollectionKind.folder ? folderName(keyValue) : keyValue;
          final totalMs = songs.fold<int>(
              0, (sum, s) => sum + (ctrl.tagsOf(s)?.durationMs ?? 0));
          final subtitle = switch (kind) {
            CollectionKind.album => songs.isEmpty ? '' : ctrl.artistOf(songs.first),
            CollectionKind.artist =>
              '${songs.map(ctrl.albumOf).toSet().length} albums',
            CollectionKind.folder => keyValue,
            CollectionKind.genre => '',
          };

          return CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Row(children: [
                  IconButton(
                      icon: const Icon(Icons.arrow_back_sharp),
                      onPressed: () => closeScreen(context)),
                  const Spacer(),
                  Text(kind.label.toUpperCase(),
                      style: AppTheme.label.copyWith(color: AppTheme.primary)),
                  const SizedBox(width: 12),
                ]),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                  if (songs.isNotEmpty &&
                      (kind == CollectionKind.album || kind == CollectionKind.artist)) ...[
                    ArtThumb(
                        path: songs.first.path,
                        size: 128,
                        decodeWidth: 384,
                        cutCorner: true,
                        icon: kind == CollectionKind.album
                            ? Icons.album_sharp
                            : Icons.person_sharp),
                    const SizedBox(width: 16),
                  ],
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title,
                              style: AppTheme.display.copyWith(fontSize: 30),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis),
                          if (subtitle.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(subtitle.toUpperCase(),
                                style: AppTheme.label
                                    .copyWith(color: AppTheme.ink54, fontSize: 10),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis),
                          ],
                          const SizedBox(height: 6),
                          Text(
                              '${songs.length.toString().padLeft(2, '0')} TRACKS'
                              '${totalMs > 0 ? ' · ${fmtDuration(Duration(milliseconds: totalMs))}' : ''}',
                              style: AppTheme.label.copyWith(color: AppTheme.cyan)),
                        ]),
                  ),
                ]),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                child: Row(children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: songs.isEmpty
                          ? null
                          : () {
                              ctrl.shuffleEnabled.value = false;
                              ctrl.playList(songs, 0, title);
                              openNowPlaying();
                            },
                      icon: const Icon(Icons.play_arrow_sharp, size: 18),
                      label: const Text('PLAY'),
                      style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14)),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: songs.isEmpty
                          ? null
                          : () {
                              ctrl.shuffleAll(songs, title);
                              openNowPlaying();
                            },
                      icon: const Icon(Icons.shuffle_sharp, size: 18),
                      label: const Text('SHUFFLE'),
                      style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14)),
                    ),
                  ),
                ]),
              ),
            ),
            const SliverToBoxAdapter(
                child: Divider(height: 1, color: AppTheme.ink12)),
            SliverFixedExtentList(
              itemExtent: songTileExtent,
              delegate: SliverChildBuilderDelegate(
                (_, i) {
                  final s = songs[i];
                  final trackNo = ctrl.tagsOf(s)?.track ?? 0;
                  return SongTile(
                    song: s,
                    number: kind == CollectionKind.album && trackNo > 0
                        ? trackNo
                        : i + 1,
                    showArt: kind != CollectionKind.album,
                    detail: kind == CollectionKind.artist ? ctrl.albumOf(s) : null,
                    onTap: () {
                      ctrl.playList(songs, i, title);
                      openNowPlaying();
                    },
                  );
                },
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
