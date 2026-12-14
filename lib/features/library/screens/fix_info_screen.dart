import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/services/auto_info.dart';
import '../../../core/services/itunes.dart';
import '../../../core/services/metadata_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/cyber.dart';
import '../../player/controllers/player_controller.dart';

List<SongRef> _library(PlayerController ctrl) =>
    [for (final s in ctrl.songs) (path: s.path, name: s.name)];

void openFixInfo() => Get.to(() => const FixInfoScreen());

/// Finds artwork, titles, artists, albums and genres online for the library.
class FixInfoScreen extends StatelessWidget {
  const FixInfoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final ctrl = Get.find<PlayerController>();
    final svc = Get.find<AutoInfoService>();
    return Scaffold(
      body: SafeArea(
        child: Obx(() {
          final running = svc.running.value;
          final total = svc.total.value;
          final done = svc.done.value;
          final review = svc.reviewPaths.toList();
          ctrl.songs.length;
          Get.find<MetadataService>().revision.value;
          final todo = running
              ? 0
              : ctrl.songs.where((s) => svc.needsLookup(s.path, s.name)).length;
          final applied = svc.appliedCount;
          final unmatched = ctrl.songs
              .where((s) => svc.entry(s.path)?['state'] == 'none')
              .length;
          return CustomScrollView(slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: Row(children: [
                  IconButton(
                      icon: const Icon(Icons.arrow_back_sharp),
                      onPressed: () => closeScreen(context)),
                  const Spacer(),
                  Text('LIBRARY', style: AppTheme.label.copyWith(color: AppTheme.primary)),
                  const SizedBox(width: 12),
                ]),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Fix song info', style: AppTheme.display.copyWith(fontSize: 30)),
                  const SizedBox(height: 8),
                  Text(
                      'Finds artwork, title, artist, album and genre online for songs '
                      'with messy names. Sure matches are applied; others wait below '
                      'for you. Your own edits are never changed.',
                      style: AppTheme.label.copyWith(color: AppTheme.ink54, height: 1.5)),
                  const SizedBox(height: 18),
                  if (running) ...[
                    LinearProgressIndicator(
                      value: total == 0 ? null : done / total,
                      color: AppTheme.primary,
                      backgroundColor: AppTheme.ink12,
                      minHeight: 3,
                    ),
                    const SizedBox(height: 8),
                    Row(children: [
                      Text('${done.toString().padLeft(2, '0')} / $total',
                          style: AppTheme.label.copyWith(color: AppTheme.cyan)),
                      const Spacer(),
                      OutlinedButton(onPressed: svc.stop, child: const Text('STOP')),
                    ]),
                  ] else
                    ElevatedButton.icon(
                      onPressed: todo == 0 ? null : () => svc.fixAll(_library(ctrl)),
                      icon: const Icon(Icons.auto_fix_high_sharp, size: 18),
                      label: Text(todo == 0 ? 'NOTHING TO FIX' : 'FIX $todo SONGS'),
                      style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14)),
                    ),
                  if (svc.message.value.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(svc.message.value.toUpperCase(),
                        style: AppTheme.label.copyWith(color: AppTheme.yellow)),
                  ],
                  if (!running && (unmatched > 0 || applied > 0)) ...[
                    const SizedBox(height: 10),
                    Wrap(spacing: 10, runSpacing: 8, children: [
                      if (unmatched > 0)
                        OutlinedButton(
                          onPressed: () => svc.retryUnmatched(_library(ctrl)),
                          child: Text('RETRY $unmatched UNMATCHED'),
                        ),
                      if (applied > 0)
                        OutlinedButton(
                          onPressed: () => _confirmUndoAll(context, svc, applied),
                          child: Text('UNDO ALL ($applied)'),
                        ),
                    ]),
                  ],
                ]),
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: SectionLabel('01', 'To review · ${review.length}'),
              ),
            ),
            if (review.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                  child: Text('Nothing waiting.',
                      style: AppTheme.label.copyWith(color: AppTheme.ink38)),
                ),
              ),
            SliverList.builder(
              itemCount: review.length,
              itemBuilder: (_, i) {
                final path = review[i];
                final e = svc.entry(path);
                if (e == null) return const SizedBox.shrink();
                final song = ctrl.songs.firstWhereOrNull((s) => s.path == path);
                return SuggestionCard(
                  current: song == null ? path.split('/').last : song.name,
                  match: InfoMatch(
                    title: e['title'] as String? ?? '',
                    artist: e['artist'] as String? ?? '',
                    album: e['album'] as String?,
                    genre: e['genre'] as String?,
                    artUrl: e['artUrl'] as String?,
                  ),
                  onAccept: () {
                    Haptics.thud();
                    svc.accept(path);
                  },
                  onSkip: () => svc.skip(path),
                );
              },
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ]);
        }),
      ),
    );
  }

  void _confirmUndoAll(BuildContext context, AutoInfoService svc, int n) {
    showDialog(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Undo all auto-fixes?'),
        content: Text('$n songs go back to their file names and tags. '
            'Your own edits stay.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(dialog).pop(), child: const Text('Cancel')),
          TextButton(
            onPressed: () {
              Navigator.of(dialog).pop();
              svc.undoAll();
            },
            child: const Text('Undo all'),
          ),
        ],
      ),
    );
  }
}

/// A found match next to the song's current name, with Accept / Skip.
class SuggestionCard extends StatelessWidget {
  final String current;
  final InfoMatch match;
  final VoidCallback onAccept;
  final VoidCallback onSkip;
  const SuggestionCard({
    super.key,
    required this.current,
    required this.match,
    required this.onAccept,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    final url = match.artUrl;
    final details = [match.album, match.genre].whereType<String>().join(' · ');
    return Container(
      margin: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      padding: const EdgeInsets.all(12),
      decoration: ShapeDecoration(
        color: AppTheme.surface,
        shape: AppTheme.cutShape(border: AppTheme.ink12, corner: 10),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('NOW: $current',
            style: AppTheme.label.copyWith(color: AppTheme.ink38, fontSize: 9),
            maxLines: 1,
            overflow: TextOverflow.ellipsis),
        const SizedBox(height: 10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(
            width: 76,
            height: 76,
            child: url == null
                ? const ColoredBox(
                    color: AppTheme.ink10,
                    child: Icon(Icons.music_note_sharp, color: AppTheme.ink38))
                : Image.network(url,
                    fit: BoxFit.cover,
                    cacheWidth: 228,
                    errorBuilder: (_, __, ___) => const ColoredBox(
                        color: AppTheme.ink10,
                        child: Icon(Icons.music_note_sharp, color: AppTheme.ink38))),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(match.title,
                  style: const TextStyle(
                      color: AppTheme.ink, fontSize: 15, fontWeight: FontWeight.w700),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis),
              const SizedBox(height: 3),
              Text(match.artist.toUpperCase(),
                  style: AppTheme.label.copyWith(color: AppTheme.primary, fontSize: 11),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis),
              if (details.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(details,
                    style: AppTheme.label.copyWith(color: AppTheme.ink54, fontSize: 10),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis),
              ],
            ]),
          ),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: OutlinedButton(onPressed: onSkip, child: const Text('SKIP')),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: ElevatedButton(onPressed: onAccept, child: const Text('ACCEPT')),
          ),
        ]),
      ]),
    );
  }
}

/// "Find info online" for one song: looks it up and offers the match.
void showFindInfo(BuildContext context, SongFile song) {
  final svc = Get.find<AutoInfoService>();
  final lookup = svc.lookupOne(song.path, song.name);
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SheetHeader('Find info online', subtitle: song.name),
        FutureBuilder<InfoMatch?>(
          future: lookup,
          builder: (_, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator(color: AppTheme.primary)),
              );
            }
            final m = snap.data;
            if (snap.hasError || m == null) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                child: Text(
                    snap.hasError ? snap.error.toString() : 'No match found.',
                    style: AppTheme.label.copyWith(color: AppTheme.ink54)),
              );
            }
            return Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 12),
              child: SuggestionCard(
                current: song.name,
                match: m,
                onAccept: () {
                  Navigator.of(sheet).pop();
                  Haptics.thud();
                  svc.applyMatch(song.path, m);
                },
                onSkip: () => Navigator.of(sheet).pop(),
              ),
            );
          },
        ),
      ]),
    ),
  );
}
