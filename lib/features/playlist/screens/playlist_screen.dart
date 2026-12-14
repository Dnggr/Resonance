import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/services/metadata_service.dart';
import '../../../core/utils/audio_files.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cyber.dart' show closeScreen;
import '../controllers/playlist_controller.dart';
import '../../player/controllers/player_controller.dart';
import '../../player/screens/now_playing_screen.dart';

class PlaylistScreen extends StatelessWidget {
  const PlaylistScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final plCtrl = Get.find<PlaylistController>();
    final playerCtrl = Get.find<PlayerController>();
    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        title: const Text('PLAYLISTS',
            style: TextStyle(color: AppTheme.ink, fontWeight: FontWeight.bold)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_sharp, color: AppTheme.ink),
          onPressed: () => closeScreen(context),
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.add_sharp, color: AppTheme.primary),
            onPressed: () => _showCreateDialog(context, plCtrl),
          ),
        ],
      ),
      body: Obx(() {
        if (plCtrl.playlists.isEmpty) {
          return Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.queue_music_sharp,
                  size: 64, color: AppTheme.ink12),
              const SizedBox(height: 12),
              const Text('No playlists yet',
                  style: TextStyle(color: AppTheme.ink54, fontSize: 16)),
              const SizedBox(height: 6),
              const Text('Tap + to create one',
                  style: TextStyle(color: AppTheme.ink30, fontSize: 13)),
              const SizedBox(height: 20),
              ElevatedButton.icon(
                onPressed: () => _showCreateDialog(context, plCtrl),
                icon: const Icon(Icons.add_sharp),
                label: const Text('New Playlist'),
                style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primary,
                    foregroundColor: AppTheme.onPrimary),
              ),
            ]),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: plCtrl.playlists.length,
          itemBuilder: (_, i) {
            final pl = plCtrl.playlists[i];
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              decoration: AppTheme.brutal(),
              child: ListTile(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                leading: Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: AppTheme.surfaceHi,
                    border: Border.all(color: AppTheme.primary),
                  ),
                  child: const Icon(Icons.queue_music_sharp,
                      color: AppTheme.primary, size: 24),
                ),
                title: Text(pl.name,
                    style: const TextStyle(
                        color: AppTheme.ink,
                        fontWeight: FontWeight.w600,
                        fontSize: 15)),
                subtitle: Text(
                    '${pl.songPaths.length.toString().padLeft(2, '0')} TRACKS',
                    style: AppTheme.label
                        .copyWith(color: AppTheme.ink54, fontSize: 10)),
                onTap: () async {
                  if (pl.songPaths.isEmpty) {
                    Get.snackbar(
                      'Empty playlist',
                      'Add songs to "${pl.name}" first',
                      backgroundColor: AppTheme.surfaceHi,
                      colorText: AppTheme.ink,
                      borderColor: AppTheme.ink,
                      borderWidth: 2,
                      borderRadius: 4,
                      snackPosition: SnackPosition.BOTTOM,
                    );
                    return;
                  }

                  final allSongs = pl.songPaths.map((path) {
                    final name = stripAudioExt(path.split('/').last);
                    final ext = path.split('.').last.toLowerCase();
                    return SongFile(path: path, name: name, ext: ext);
                  }).toList();

                  await playerCtrl.playFromPlaylist(allSongs, 0, pl.name);
                  Get.to(() => const NowPlayingScreen(),
                      transition: Transition.downToUp);
                },
                trailing: PopupMenuButton<String>(
                  color: AppTheme.surface,
                  shape: AppTheme.boxShape,
                  icon:
                      const Icon(Icons.more_vert_sharp, color: AppTheme.ink38),
                  onSelected: (val) {
                    if (val == 'rename') {
                      _showRenameDialog(context, plCtrl, pl.id, pl.name);
                    }
                    if (val == 'view') {
                      Get.to(() => PlaylistDetailScreen(playlistId: pl.id));
                    }
                    if (val == 'delete') plCtrl.deletePlaylist(pl.id);
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                        value: 'view',
                        child: Text('View songs',
                            style: TextStyle(color: AppTheme.ink))),
                    const PopupMenuItem(
                        value: 'rename',
                        child: Text('Rename',
                            style: TextStyle(color: AppTheme.ink))),
                    const PopupMenuItem(
                        value: 'delete',
                        child: Text('Delete',
                            style: TextStyle(color: AppTheme.accent))),
                  ],
                ),
              ),
            );
          },
        );
      }),
    );
  }

  void _showCreateDialog(BuildContext context, PlaylistController plCtrl) {
    final tc = TextEditingController();
    showDialog(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title:
            const Text('New Playlist', style: TextStyle(color: AppTheme.ink)),
        content: TextField(
          controller: tc,
          style: const TextStyle(color: AppTheme.ink),
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Playlist name',
            hintStyle: TextStyle(color: AppTheme.ink30),
            enabledBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: AppTheme.ink24)),
            focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: AppTheme.primary, width: 3)),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: const Text('Cancel',
                  style: TextStyle(color: AppTheme.ink38))),
          TextButton(
            onPressed: () {
              if (tc.text.trim().isNotEmpty) {
                plCtrl.createPlaylist(tc.text.trim());
                Navigator.of(dialog).pop();
              }
            },
            child: const Text('Create', style: TextStyle(color: AppTheme.ink)),
          ),
        ],
      ),
    );
  }

  void _showRenameDialog(BuildContext context, PlaylistController plCtrl,
      String id, String current) {
    final tc = TextEditingController(text: current);
    showDialog(
      context: context,
      builder: (dialog) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('Rename', style: TextStyle(color: AppTheme.ink)),
        content: TextField(
          controller: tc,
          style: const TextStyle(color: AppTheme.ink),
          autofocus: true,
          decoration: const InputDecoration(
            enabledBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: AppTheme.ink24)),
            focusedBorder: UnderlineInputBorder(
                borderSide: BorderSide(color: AppTheme.primary, width: 3)),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialog).pop(),
              child: const Text('Cancel',
                  style: TextStyle(color: AppTheme.ink38))),
          TextButton(
            onPressed: () {
              if (tc.text.trim().isNotEmpty) {
                plCtrl.renamePlaylist(id, tc.text.trim());
                Navigator.of(dialog).pop();
              }
            },
            child: const Text('Save', style: TextStyle(color: AppTheme.ink)),
          ),
        ],
      ),
    );
  }
}

class PlaylistDetailScreen extends StatelessWidget {
  final String playlistId;
  const PlaylistDetailScreen({super.key, required this.playlistId});

  @override
  Widget build(BuildContext context) {
    final plCtrl = Get.find<PlaylistController>();
    final playerCtrl = Get.find<PlayerController>();

    return Obx(() {
      final pl = plCtrl.playlists.firstWhereOrNull((p) => p.id == playlistId);
      if (pl == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) Navigator.of(context).maybePop();
        });
        return const SizedBox.shrink();
      }
      return Scaffold(
        backgroundColor: AppTheme.background,
        appBar: AppBar(
          backgroundColor: AppTheme.surface,
          title: Text(pl.name,
              style: const TextStyle(
                  color: AppTheme.ink, fontWeight: FontWeight.bold)),
          leading: IconButton(
            icon:
                const Icon(Icons.arrow_back_ios_new_sharp, color: AppTheme.ink),
            onPressed: () => closeScreen(context),
          ),
        ),
        body: pl.songPaths.isEmpty
            ? const Center(
                child: Text('No songs in this playlist',
                    style: TextStyle(color: AppTheme.ink38)))
            : ListView.builder(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: pl.songPaths.length,
                itemBuilder: (_, i) {
                  final path = pl.songPaths[i];
                  final name = stripAudioExt(path.split('/').last);
                  final ext = path.split('.').last.toLowerCase();
                  final meta = Get.find<MetadataService>();
                  final artist = meta.displayArtist(path);

                  return ListTile(
                    contentPadding:
                        const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    leading: const Icon(Icons.music_note_sharp,
                        color: AppTheme.ink30, size: 20),
                    title: Text(meta.displayTitle(path, name),
                        style:
                            const TextStyle(color: AppTheme.ink, fontSize: 14),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    subtitle: Text(
                        artist == 'Unknown Artist'
                            ? ext.toUpperCase()
                            : '$artist · ${ext.toUpperCase()}',
                        style: const TextStyle(
                            color: AppTheme.ink30, fontSize: 11)),
                    onTap: () async {
                      final allSongs = pl.songPaths.map((p) {
                        final n = stripAudioExt(p.split('/').last);
                        final e = p.split('.').last.toLowerCase();
                        return SongFile(path: p, name: n, ext: e);
                      }).toList();

                      await playerCtrl.playFromPlaylist(allSongs, i, pl.name);
                      Get.to(() => const NowPlayingScreen(),
                          transition: Transition.downToUp);
                    },
                    trailing: IconButton(
                      icon: const Icon(Icons.remove_circle_outline_sharp,
                          color: AppTheme.ink24, size: 20),
                      onPressed: () =>
                          plCtrl.removeSongFromPlaylist(playlistId, path),
                    ),
                  );
                },
              ),
      );
    });
  }
}
