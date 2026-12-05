import 'package:flutter/material.dart';
import 'package:get/get.dart';
import '../../../core/models/download_record.dart';
import '../../../core/theme/app_theme.dart';
import '../services/downloader_service.dart';

class DownloadsScreen extends StatelessWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final svc = Get.find<DownloaderService>();

    return Scaffold(
      backgroundColor: AppTheme.background,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        title: const Text('DOWNLOADS',
            style: TextStyle(color: AppTheme.ink, fontWeight: FontWeight.bold)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_sharp, color: AppTheme.ink),
          onPressed: () => Get.back(),
        ),
        actions: [
          Obx(() => svc.downloadHistory.isNotEmpty
              ? PopupMenuButton<String>(
                  color: AppTheme.surface,
                  icon:
                      const Icon(Icons.more_vert_sharp, color: AppTheme.ink54),
                  onSelected: (val) {
                    if (val == 'clear') svc.clearHistory();
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                        value: 'clear',
                        child: Text('Clear all history',
                            style: TextStyle(color: AppTheme.accent))),
                  ],
                )
              : const SizedBox.shrink()),
        ],
      ),
      body: Obx(() {
        final active = svc.activeDownloads;
        final history = svc.downloadHistory;

        if (active.isEmpty && history.isEmpty) {
          return const Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.download_sharp, size: 64, color: AppTheme.ink12),
              SizedBox(height: 12),
              Text('No downloads yet',
                  style: TextStyle(color: AppTheme.ink30, fontSize: 15)),
              SizedBox(height: 6),
              Text('Search for music and tap Save',
                  style: TextStyle(color: AppTheme.ink24, fontSize: 13)),
            ]),
          );
        }

        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (active.isNotEmpty) ...[
              _sectionHeader('Active', active.length, color: AppTheme.primary),
              const SizedBox(height: 8),
              ...active.map((t) => _ActiveTile(task: t, svc: svc)),
              const SizedBox(height: 20),
            ],
            if (history.isNotEmpty) ...[
              _sectionHeader('Downloaded', history.length,
                  color: AppTheme.green),
              const SizedBox(height: 8),
              ...history.map((r) => _HistoryTile(record: r, svc: svc)),
            ],
          ],
        );
      }),
    );
  }

  Widget _sectionHeader(String title, int count, {required Color color}) {
    return Row(children: [
      Container(width: 10, height: 10, color: color),
      const SizedBox(width: 8),
      Text(title.toUpperCase(), style: AppTheme.label.copyWith(fontSize: 12)),
      const SizedBox(width: 8),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: AppTheme.ink, width: 2),
        ),
        child: Text('$count'.padLeft(2, '0'), style: AppTheme.label),
      ),
    ]);
  }
}

class _ActiveTile extends StatelessWidget {
  final DownloadTask task;
  final DownloaderService svc;
  const _ActiveTile({required this.task, required this.svc});

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final status = task.status.value;
      final isError = status == DownloadStatus.error;
      final isPaused = status == DownloadStatus.paused;
      final isActive = status == DownloadStatus.downloading ||
          status == DownloadStatus.connecting;

      return Container(
        margin: const EdgeInsets.only(bottom: 10),
        decoration: AppTheme.brutal(),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: Image.network(task.thumbnail,
                    width: 46,
                    height: 46,
                    fit: BoxFit.cover,
                    cacheWidth: 138,
                    errorBuilder: (_, __, ___) => Container(
                        width: 46,
                        height: 46,
                        color: AppTheme.ink10,
                        child: const Icon(Icons.music_note,
                            color: AppTheme.ink30, size: 18))),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(task.title,
                          style: const TextStyle(
                              color: AppTheme.ink,
                              fontSize: 13,
                              fontWeight: FontWeight.w600),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                      Text(task.author,
                          style: const TextStyle(
                              color: AppTheme.ink38, fontSize: 11),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ]),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                decoration: BoxDecoration(
                  color: AppTheme.background,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: AppTheme.ink, width: 2),
                ),
                child: Text(task.formatLabel,
                    style: AppTheme.label.copyWith(fontSize: 10)),
              ),
            ]),
            if (isActive || isPaused) ...[
              const SizedBox(height: 10),
              LinearProgressIndicator(
                value: task.progress.value,
                backgroundColor: AppTheme.ink10,
                valueColor: AlwaysStoppedAnimation<Color>(
                    isPaused ? AppTheme.amber : AppTheme.primary),
                borderRadius: BorderRadius.circular(3),
                minHeight: 3,
              ),
              const SizedBox(height: 6),
            ],
            Row(children: [
              _statusIcon(status),
              const SizedBox(width: 6),
              Expanded(
                child: Text(task.statusLabel.value,
                    style: TextStyle(
                      color: isError
                          ? AppTheme.accent
                          : isPaused
                              ? AppTheme.amber
                              : AppTheme.ink54,
                      fontSize: 11,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
              if (isActive && task.progress.value > 0)
                Text('${(task.progress.value * 100).toStringAsFixed(0)}%',
                    style: const TextStyle(
                        color: AppTheme.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.bold)),
              if (isActive)
                _actionBtn('Pause', AppTheme.ink54, () => svc.pauseTask(task)),
              if (isPaused)
                _actionBtn(
                    'Resume', AppTheme.primary, () => svc.resumeTask(task),
                    borderColor: AppTheme.primary),
              if (isError)
                _actionBtn('Retry', AppTheme.accent, () => svc.retryTask(task),
                    borderColor: AppTheme.accent),
              ...[
                const SizedBox(width: 6),
                GestureDetector(
                  onTap: () => svc.cancelTask(task),
                  child: const Icon(Icons.close_sharp,
                      color: AppTheme.ink24, size: 18),
                ),
              ]
            ]),
          ]),
        ),
      );
    });
  }

  Widget _actionBtn(String label, Color color, VoidCallback onTap,
      {Color? borderColor}) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(left: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: AppTheme.brutal(
            color: borderColor == null ? AppTheme.surface : AppTheme.primary,
            shadow: 2),
        child: Text(label.toUpperCase(), style: AppTheme.label),
      ),
    );
  }

  Widget _statusIcon(DownloadStatus s) {
    return switch (s) {
      DownloadStatus.connecting => const SizedBox(
          width: 12,
          height: 12,
          child: CircularProgressIndicator(
              strokeWidth: 1.5, color: AppTheme.ink38)),
      DownloadStatus.downloading => const SizedBox(
          width: 12,
          height: 12,
          child: CircularProgressIndicator(
              strokeWidth: 1.5, color: AppTheme.primary)),
      DownloadStatus.paused => const Icon(Icons.pause_circle_outline_sharp,
          color: AppTheme.amber, size: 13),
      DownloadStatus.done =>
        const Icon(Icons.check_circle_sharp, color: AppTheme.green, size: 13),
      DownloadStatus.error =>
        const Icon(Icons.error_sharp, color: AppTheme.accent, size: 13),
      _ => const Icon(Icons.schedule_sharp, color: AppTheme.ink24, size: 13),
    };
  }
}

class _HistoryTile extends StatelessWidget {
  final DownloadRecord record;
  final DownloaderService svc;
  const _HistoryTile({required this.record, required this.svc});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: AppTheme.brutal(),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Image.network(record.thumbnail,
              width: 46,
              height: 46,
              fit: BoxFit.cover,
              cacheWidth: 138,
              errorBuilder: (_, __, ___) => Container(
                  width: 46,
                  height: 46,
                  color: AppTheme.ink10,
                  child: const Icon(Icons.music_note,
                      color: AppTheme.ink30, size: 18))),
        ),
        title: Text(record.title,
            style: const TextStyle(
                color: AppTheme.ink, fontSize: 13, fontWeight: FontWeight.w600),
            maxLines: 1,
            overflow: TextOverflow.ellipsis),
        subtitle: Text(
            '${record.author} · ${record.format} · ${_fmtDate(record.downloadedAt)}',
            style: const TextStyle(color: AppTheme.ink38, fontSize: 11)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.check_circle_sharp, color: AppTheme.green, size: 14),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: () => _confirmDelete(context, svc, record),
            child: const Icon(Icons.delete_outline_sharp,
                color: AppTheme.ink24, size: 20),
          ),
        ]),
      ),
    );
  }

  void _confirmDelete(
      BuildContext context, DownloaderService svc, DownloadRecord record) {
    showDialog(
      context: context,
      builder: (_) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('Delete download?',
            style: TextStyle(color: AppTheme.ink)),
        content: Text('This will remove "${record.title}" from your device.',
            style: const TextStyle(color: AppTheme.ink54)),
        actions: [
          TextButton(
              onPressed: () => Get.back(),
              child: const Text('Cancel',
                  style: TextStyle(color: AppTheme.ink38))),
          TextButton(
              onPressed: () {
                Get.back();
                svc.deleteHistoryRecord(record);
              },
              child: const Text('Delete',
                  style: TextStyle(color: AppTheme.accent))),
        ],
      ),
    );
  }

  String _fmtDate(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inDays == 0) return 'Today';
    if (diff.inDays == 1) return 'Yesterday';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return '${dt.day}/${dt.month}/${dt.year}';
  }
}
