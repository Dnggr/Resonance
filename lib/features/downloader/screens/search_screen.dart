import 'dart:async';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:just_audio/just_audio.dart';
import '../../../core/theme/app_theme.dart';
import '../services/downloader_service.dart';
import '../../player/controllers/player_controller.dart';
import 'downloads_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});
  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final DownloaderService _svc = Get.find<DownloaderService>();
  final TextEditingController _ctrl = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final LayerLink _layerLink = LayerLink();
  OverlayEntry? _suggestionOverlay;

  AudioPlayer? _preview;
  String? _previewingId;
  bool _previewLoading = false;
  int _previewToken = 0;

  @override
  void dispose() {
    _removeSuggestions();
    _ctrl.dispose();
    _focusNode.dispose();
    _previewToken++;
    _preview?.dispose();
    super.dispose();
  }

  void _removeSuggestions() {
    _suggestionOverlay?.remove();
    _suggestionOverlay = null;
  }

  void _showSuggestions(List<String> suggestions) {
    _removeSuggestions();
    if (suggestions.isEmpty) return;

    _suggestionOverlay = OverlayEntry(
      builder: (_) => Positioned(
        width: MediaQuery.of(context).size.width - 32,
        child: CompositedTransformFollower(
          link: _layerLink,
          showWhenUnlinked: false,
          offset: const Offset(0, 56),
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
                          borderRadius: BorderRadius.circular(4),
                          onTap: () {
                            _ctrl.text = s;
                            _removeSuggestions();
                            _focusNode.unfocus();
                            _svc.searchMusic(s);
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

  Future<void> _stopPreview() async {
    final player = _preview;
    _preview = null;
    if (player == null) return;
    try {
      await player.stop();
    } catch (_) {}
    await player.dispose();
  }

  void _clearPreviewState() {
    if (!mounted) return;
    setState(() {
      _previewingId = null;
      _previewLoading = false;
    });
  }

  Future<void> _togglePreview(String videoId) async {
    final token = ++_previewToken;
    final wasPlayingThis = _previewingId == videoId;
    await _stopPreview();
    _clearPreviewState();
    if (wasPlayingThis || !mounted || token != _previewToken) return;

    setState(() {
      _previewLoading = true;
      _previewingId = videoId;
    });

    AudioPlayer? player;
    try {
      final url = await _svc.getPreviewUrl(videoId);
      if (!mounted || token != _previewToken) return;
      if (url == null || url.isEmpty) {
        throw Exception('No audio stream available');
      }

      if (Get.isRegistered<PlayerController>()) {
        Get.find<PlayerController>().pause();
      }

      final current = player = AudioPlayer();
      _preview = current;
      current.playerStateStream.listen((state) {
        if (state.processingState != ProcessingState.completed) return;
        if (!identical(_preview, current)) return;
        _stopPreview();
        _clearPreviewState();
      });

      await current.setUrl(url);
      if (!mounted || token != _previewToken) return;
      unawaited(current.play());
      setState(() => _previewLoading = false);
    } catch (e) {
      debugPrint('Preview error: $e');
      if (player != null && identical(_preview, player)) await _stopPreview();
      if (!mounted || token != _previewToken) return;
      _clearPreviewState();
      Get.snackbar('Preview unavailable',
          'Could not stream this track. Try downloading it instead.',
          backgroundColor: AppTheme.yellow,
          colorText: AppTheme.ink,
          borderColor: AppTheme.ink,
          borderWidth: 2,
          borderRadius: 4,
          duration: const Duration(seconds: 3),
          snackPosition: SnackPosition.BOTTOM);
    }
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        _removeSuggestions();
        _focusNode.unfocus();
      },
      child: Scaffold(
        backgroundColor: AppTheme.background,
        body: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              _buildSearchBar(),
              const SizedBox(height: 8),
              _buildResults(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 16, 12),
      child: Row(children: [
        const Expanded(
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('SEARCH',
                style: TextStyle(
                    fontFamily: AppTheme.mono,
                    color: AppTheme.ink,
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -1)),
            Text('PREVIEW + DOWNLOAD',
                style: TextStyle(
                    fontFamily: AppTheme.mono,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.2,
                    color: AppTheme.ink54,
                    fontSize: 11)),
          ]),
        ),
        Obx(() {
          final active = _svc.activeDownloads.length;
          final total = active + _svc.downloadHistory.length;
          return GestureDetector(
            onTap: () => Get.to(() => const DownloadsScreen()),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: AppTheme.brutal(
                  color: active > 0 ? AppTheme.yellow : AppTheme.surface),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (active > 0)
                  const SizedBox(
                      width: 12,
                      height: 12,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: AppTheme.ink))
                else
                  const Icon(Icons.download_done_sharp,
                      color: AppTheme.ink, size: 14),
                const SizedBox(width: 6),
                Text(
                  active > 0
                      ? '$active ACTIVE'
                      : total > 0
                          ? '$total SAVED'
                          : 'DOWNLOADS',
                  style: AppTheme.label,
                ),
              ]),
            ),
          );
        }),
      ]),
    );
  }

  Widget _buildSearchBar() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(children: [
        Expanded(
          child: CompositedTransformTarget(
            link: _layerLink,
            child: TextField(
              controller: _ctrl,
              focusNode: _focusNode,
              style: const TextStyle(color: AppTheme.ink, fontSize: 15),
              decoration: InputDecoration(
                hintText: 'Artist, song, album...',
                hintStyle: const TextStyle(color: AppTheme.ink30),
                prefixIcon:
                    const Icon(Icons.search_sharp, color: AppTheme.ink38),
                suffixIcon: Obx(() => _svc.isSearching.value
                    ? const Padding(
                        padding: EdgeInsets.all(12),
                        child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, color: AppTheme.primary)))
                    : _ctrl.text.isNotEmpty
                        ? IconButton(
                            icon: const Icon(Icons.clear,
                                color: AppTheme.ink38, size: 18),
                            onPressed: () {
                              _ctrl.clear();
                              _svc.searchResults.clear();
                              _svc.searchSuggestions.clear();
                              _removeSuggestions();
                              setState(() {});
                            })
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
                contentPadding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onChanged: (q) {
                setState(() {});
                _svc.updateSuggestions(q);
                final suggestions = _svc.searchSuggestions;
                if (suggestions.isNotEmpty) {
                  _showSuggestions(suggestions);
                } else {
                  _removeSuggestions();
                }
              },
              onSubmitted: (q) {
                _removeSuggestions();
                _svc.searchMusic(q);
              },
            ),
          ),
        ),
        const SizedBox(width: 10),
        GestureDetector(
          onTap: () {
            _removeSuggestions();
            _focusNode.unfocus();
            _svc.searchMusic(_ctrl.text);
          },
          child: Container(
            width: 48,
            height: 48,
            decoration: AppTheme.brutal(color: AppTheme.primary, shadow: 3),
            child: const Icon(Icons.search_sharp, color: AppTheme.ink),
          ),
        ),
      ]),
    );
  }

  Widget _buildResults() {
    return Expanded(
      child: Obx(() {
        if (_svc.searchError.value.isNotEmpty) {
          return _empty(Icons.wifi_off_sharp, _svc.searchError.value,
              color: AppTheme.accent);
        }
        if (_svc.isSearching.value && _svc.searchResults.isEmpty) {
          return const Center(
              child: CircularProgressIndicator(color: AppTheme.primary));
        }
        if (_svc.searchResults.isEmpty) {
          return _empty(Icons.music_note_sharp, 'Search for music above');
        }

        return ListView.builder(
          padding: const EdgeInsets.only(top: 8, bottom: 24),
          itemCount: _svc.searchResults.length,
          itemBuilder: (_, i) {
            final video = _svc.searchResults[i];
            final vid = video.id.value as String;
            final isPreviewingThis = _previewingId == vid;

            return Container(
              margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 5),
              decoration: AppTheme.brutal(),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Row(children: [
                  Stack(children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: CachedNetworkImage(
                        imageUrl: video.thumbnails.lowResUrl as String,
                        width: 56,
                        height: 56,
                        memCacheWidth: 168,
                        fit: BoxFit.cover,
                        placeholder: (_, __) => Container(
                            width: 56, height: 56, color: AppTheme.ink10),
                        errorWidget: (_, __, ___) => Container(
                            width: 56,
                            height: 56,
                            color: AppTheme.ink10,
                            child: const Icon(Icons.music_note,
                                color: AppTheme.ink30, size: 24)),
                      ),
                    ),
                    Positioned.fill(
                      child: GestureDetector(
                        onTap: () => _togglePreview(vid),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(4),
                            color: isPreviewingThis
                                ? Colors.black54
                                : Colors.black38,
                          ),
                          child: Center(
                            child: _previewLoading && isPreviewingThis
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: AppTheme.surface))
                                : Icon(
                                    isPreviewingThis &&
                                            (_preview?.playing ?? false)
                                        ? Icons.stop_sharp
                                        : Icons.play_arrow_sharp,
                                    color: AppTheme.surface,
                                    size: 26),
                          ),
                        ),
                      ),
                    ),
                  ]),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(video.title as String,
                              style: const TextStyle(
                                  color: AppTheme.ink,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 3),
                          Text(
                              '${video.author} · ${_dur(video.duration as Duration?)}'
                                  .toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontFamily: AppTheme.mono,
                                  color: AppTheme.ink54,
                                  fontSize: 10)),
                        ]),
                  ),
                  const SizedBox(width: 8),
                  _FormatPicker(
                      onSelected: (fmt) => _svc.queueDownload(video, fmt)),
                ]),
              ),
            );
          },
        );
      }),
    );
  }

  Widget _empty(IconData icon, String msg, {Color? color}) {
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 56, color: color ?? AppTheme.ink12),
        const SizedBox(height: 12),
        Text(msg,
            style: TextStyle(color: color ?? AppTheme.ink30, fontSize: 14),
            textAlign: TextAlign.center),
      ]),
    );
  }

  String _dur(Duration? d) {
    if (d == null) return '--:--';
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '${d.inHours > 0 ? '${d.inHours}:' : ''}$m:$s';
  }
}

class _FormatPicker extends StatelessWidget {
  final Function(DownloadFormat) onSelected;
  const _FormatPicker({required this.onSelected});

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<DownloadFormat>(
      tooltip: 'Choose format',
      color: AppTheme.surface,
      shape: AppTheme.boxShape,
      onSelected: onSelected,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: AppTheme.brutal(color: AppTheme.primary, shadow: 2),
        child: const Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.download_sharp, color: AppTheme.ink, size: 15),
          SizedBox(width: 4),
          Text('SAVE', style: AppTheme.label),
        ]),
      ),
      itemBuilder: (_) => [
        _item(
            DownloadFormat.m4a, 'M4A', 'AAC · plays everywhere', AppTheme.blue),
        _item(DownloadFormat.opus, 'OPUS', 'Best quality · WebM audio',
            AppTheme.green),
      ],
    );
  }

  PopupMenuItem<DownloadFormat> _item(
      DownloadFormat fmt, String label, String sub, Color color) {
    return PopupMenuItem(
      value: fmt,
      child: Row(children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: AppTheme.ink, width: 2),
          ),
          child: Center(
              child: Text(label,
                  style: TextStyle(
                      color: color,
                      fontSize: 10,
                      fontWeight: FontWeight.bold))),
        ),
        const SizedBox(width: 10),
        Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: const TextStyle(
                  color: AppTheme.ink, fontWeight: FontWeight.w600)),
          Text(sub,
              style: const TextStyle(color: AppTheme.ink38, fontSize: 11)),
        ]),
      ]),
    );
  }
}
