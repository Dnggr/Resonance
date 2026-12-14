import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../core/services/auto_info.dart';
import '../../core/services/listening.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/cyber.dart';
import '../player/controllers/player_controller.dart';
import '../player/screens/now_playing_screen.dart';
import '../playlist/controllers/playlist_controller.dart';
import 'screens/collection_screen.dart';
import 'screens/fix_info_screen.dart';

const songTileExtent = 64.0;

/// One song row. Index column on the left (Swiss), neon bar when playing.
class SongTile extends StatelessWidget {
  final SongFile song;
  final int? number;
  final bool showArt;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final String? detail;
  const SongTile({
    super.key,
    required this.song,
    required this.onTap,
    this.onLongPress,
    this.number,
    this.showArt = true,
    this.detail,
  });

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PlayerController>();
    final listening = Get.find<ListeningService>();
    return Obx(() {
      final current = ctrl.isCurrentSong(song.path);
      final favorite = listening.favorites.contains(song.path);
      final title = ctrl.titleOf(song);
      final artist = ctrl.artistOf(song);
      final tags = ctrl.tagsOf(song);
      final dur = tags != null && tags.durationMs > 0
          ? fmtDuration(Duration(milliseconds: tags.durationMs))
          : song.ext.toUpperCase();
      return SwipeActions(
        id: '${song.path}#$number',
        onRight: () => ctrl.addToPlayNext(song),
        onLeft: () => ctrl.addToQueueEnd(song),
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress ?? () => showSongOptions(context, song),
          child: Container(
            height: songTileExtent,
            padding: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(
              color: current ? AppTheme.primary.withValues(alpha: 0.08) : null,
              border: const Border(bottom: BorderSide(color: AppTheme.ink10)),
            ),
            child: Row(children: [
              Container(
                  width: 3,
                  height: double.infinity,
                  color: current ? AppTheme.primary : Colors.transparent),
              if (number != null)
                SizedBox(
                  width: 44,
                  child: Center(
                    child: current && ctrl.isPlaying.value
                        ? const Icon(Icons.graphic_eq_sharp,
                            color: AppTheme.primary, size: 18)
                        : Text(number!.toString().padLeft(2, '0'),
                            style: AppTheme.label.copyWith(
                                color: current
                                    ? AppTheme.primary
                                    : AppTheme.ink38)),
                  ),
                )
              else
                const SizedBox(width: 13),
              if (showArt) ...[
                ArtThumb(path: song.path, size: 44, active: current),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(title,
                        style: TextStyle(
                            color: current ? AppTheme.primary : AppTheme.ink,
                            fontWeight: FontWeight.w600,
                            fontSize: 15,
                            letterSpacing: -0.2),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 3),
                    Text((detail ?? artist).toUpperCase(),
                        style: const TextStyle(
                            fontFamily: AppTheme.mono,
                            color: AppTheme.ink54,
                            fontSize: 10,
                            letterSpacing: 0.6),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (favorite) ...[
                const Icon(Icons.favorite_sharp,
                    color: AppTheme.primary, size: 12),
                const SizedBox(width: 6),
              ],
              Text(dur,
                  style: AppTheme.label.copyWith(
                      color: AppTheme.ink38, fontSize: 10, letterSpacing: 0.5)),
              const SizedBox(width: 4),
            ]),
          ),
        ),
      );
    });
  }
}

void openNowPlaying() =>
    Get.to(() => const NowPlayingScreen(), transition: Transition.downToUp);

void showSongOptions(BuildContext context, SongFile song) {
  final ctrl = Get.find<PlayerController>();
  final album = ctrl.albumOf(song);
  final artist = ctrl.artistOf(song);
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SheetHeader(ctrl.titleOf(song), subtitle: '$artist · $album'),
              Builder(builder: (_) {
                final listening = Get.find<ListeningService>();
                final fav = listening.isFavorite(song.path);
                return SheetAction(
                  icon:
                      fav ? Icons.favorite_sharp : Icons.favorite_border_sharp,
                  label: fav ? 'Remove from favorites' : 'Add to favorites',
                  onTap: () {
                    Navigator.of(sheet).pop();
                    Haptics.thud();
                    listening.toggleFavorite(song.path);
                  },
                );
              }),
              SheetAction(
                icon: Icons.queue_play_next_sharp,
                label: 'Play next',
                onTap: () {
                  Navigator.of(sheet).pop();
                  ctrl.addToPlayNext(song);
                },
              ),
              SheetAction(
                icon: Icons.playlist_add_sharp,
                label: 'Add to queue',
                onTap: () {
                  Navigator.of(sheet).pop();
                  ctrl.addToQueueEnd(song);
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
              if (album != 'Unknown Album')
                SheetAction(
                  icon: Icons.album_sharp,
                  label: 'Go to album',
                  hint: album,
                  color: AppTheme.cyan,
                  onTap: () {
                    Navigator.of(sheet).pop();
                    openCollection(CollectionKind.album, album);
                  },
                ),
              if (artist != 'Unknown Artist')
                SheetAction(
                  icon: Icons.person_sharp,
                  label: 'Go to artist',
                  hint: artist,
                  color: AppTheme.cyan,
                  onTap: () {
                    Navigator.of(sheet).pop();
                    openCollection(CollectionKind.artist, artist);
                  },
                ),
              SheetAction(
                icon: Icons.travel_explore_sharp,
                label: 'Find info online',
                hint: 'Artwork, title, artist, album, genre',
                color: AppTheme.yellow,
                onTap: () {
                  Navigator.of(sheet).pop();
                  showFindInfo(context, song);
                },
              ),
              if (Get.find<AutoInfoService>().entry(song.path)?['state'] == 'applied')
                SheetAction(
                  icon: Icons.undo_sharp,
                  label: 'Undo auto-fix',
                  hint: 'Back to the file name and tags',
                  color: AppTheme.ink54,
                  onTap: () {
                    Navigator.of(sheet).pop();
                    Get.find<AutoInfoService>().undo(song.path);
                  },
                ),
              SheetAction(
                icon: Icons.edit_sharp,
                label: 'Edit song info',
                hint: 'Title, artist, album and artwork',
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
              if (!ctrl.isCurrentSong(song.path))
                SheetAction(
                  icon: Icons.visibility_off_sharp,
                  label: 'Hide from library',
                  hint: 'Not a song? Remove it from the list',
                  color: AppTheme.ink54,
                  onTap: () {
                    Navigator.of(sheet).pop();
                    ctrl.hideSong(song);
                  },
                ),
              const SizedBox(height: 8),
            ]),
      ),
    ),
  );
}

void showAddToPlaylist(BuildContext context, String songPath) {
  final plCtrl = Get.find<PlaylistController>();
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => Obx(() => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                const SheetHeader('Add to playlist'),
                SheetAction(
                  icon: Icons.add_sharp,
                  label: 'New playlist',
                  color: AppTheme.yellow,
                  onTap: () async {
                    Navigator.of(sheet).pop();
                    final name =
                        await promptText(context, 'New playlist', 'Name');
                    if (name == null) return;
                    plCtrl.createPlaylist(name);
                    final matches =
                        plCtrl.playlists.where((p) => p.name == name);
                    final created = matches.isEmpty ? null : matches.last;
                    if (created != null) {
                      plCtrl.addSongToPlaylist(created.id, songPath);
                    }
                  },
                ),
                ...plCtrl.playlists.map((pl) => SheetAction(
                      icon: Icons.queue_music_sharp,
                      label: pl.name,
                      hint: '${pl.songPaths.length} songs',
                      onTap: () {
                        plCtrl.addSongToPlaylist(pl.id, songPath);
                        Navigator.of(sheet).pop();
                        Get.snackbar('ADDED', pl.name,
                            duration: const Duration(seconds: 2),
                            snackPosition: SnackPosition.BOTTOM);
                      },
                    )),
                const SizedBox(height: 8),
              ],
            ),
          ),
        )),
  );
}

Future<String?> promptText(BuildContext context, String title, String hint,
    {String initial = ''}) {
  final c = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: Text(title.toUpperCase()),
      content: TextField(
        controller: c,
        autofocus: true,
        style: const TextStyle(color: AppTheme.ink),
        decoration: InputDecoration(hintText: hint),
        onSubmitted: (v) =>
            Navigator.of(d).pop(v.trim().isEmpty ? null : v.trim()),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(d).pop(),
            child: const Text('CANCEL')),
        ElevatedButton(
            onPressed: () => Navigator.of(d)
                .pop(c.text.trim().isEmpty ? null : c.text.trim()),
            child: const Text('SAVE')),
      ],
    ),
  );
}
