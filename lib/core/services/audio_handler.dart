import 'dart:async';
import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:get/get.dart';
import 'package:just_audio/just_audio.dart';
import '../../features/player/controllers/player_controller.dart';

/// Lock screen / notification / headset bridge. The queue logic lives in
/// [PlayerController]; this only mirrors state and forwards buttons.
class ResonanceAudioHandler extends BaseAudioHandler
    with QueueHandler, SeekHandler {
  final AudioPlayer player;

  ResonanceAudioHandler(this.player) {
    player.playbackEventStream.listen(
      _broadcastState,
      onError: (Object e, StackTrace st) {
        debugPrint('AudioHandler playbackEventStream error: $e');
      },
    );
    player.durationStream.listen((d) {
      final item = mediaItem.value;
      if (d != null && item != null && item.duration != d) {
        mediaItem.add(item.copyWith(duration: d));
      }
    });
  }

  PlayerController? get _ctrl =>
      Get.isRegistered<PlayerController>() ? Get.find<PlayerController>() : null;

  void _broadcastState(PlaybackEvent event) {
    final playing = player.playing;
    final processingState = const {
          ProcessingState.idle: AudioProcessingState.idle,
          ProcessingState.loading: AudioProcessingState.loading,
          ProcessingState.buffering: AudioProcessingState.buffering,
          ProcessingState.ready: AudioProcessingState.ready,
          ProcessingState.completed: AudioProcessingState.completed,
        }[player.processingState] ??
        AudioProcessingState.idle;

    playbackState.add(playbackState.value.copyWith(
      controls: [
        MediaControl.skipToPrevious,
        playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
      ],
      systemActions: const {
        MediaAction.seek,
        MediaAction.seekForward,
        MediaAction.seekBackward,
        MediaAction.skipToNext,
        MediaAction.skipToPrevious,
      },
      androidCompactActionIndices: const [0, 1, 2],
      processingState: processingState,
      playing: playing,
      updatePosition: player.position,
      bufferedPosition: player.bufferedPosition,
      speed: player.speed,
    ));
  }

  void setCurrent(MediaItem item) {
    final d = player.duration;
    mediaItem.add(item.duration == null && d != null && item.id == mediaItem.value?.id
        ? item.copyWith(duration: d)
        : item);
  }

  @override
  Future<void> updateMediaItem(MediaItem mediaItem) async {
    this.mediaItem.add(mediaItem);
    _broadcastState(PlaybackEvent(
      processingState: player.processingState,
      updateTime: DateTime.now(),
      updatePosition: player.position,
      bufferedPosition: player.bufferedPosition,
      duration: player.duration,
    ));
  }

  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    switch (button) {
      case MediaButton.media:
        player.playing ? await pause() : await play();
        break;
      case MediaButton.next:
        await skipToNext();
        break;
      case MediaButton.previous:
        await skipToPrevious();
        break;
    }
  }

  @override
  Future<void> play() async {
    final ctrl = _ctrl;
    if (ctrl != null && !player.playing) {
      ctrl.togglePlay();
    } else {
      await player.play();
    }
  }

  @override
  Future<void> pause() => player.pause();

  @override
  Future<void> seek(Duration position) async {
    final ctrl = _ctrl;
    if (ctrl != null) {
      ctrl.seekTo(position);
    } else {
      await player.seek(position);
    }
  }

  @override
  Future<void> stop() async {
    await player.stop();
    return super.stop();
  }

  @override
  Future<void> skipToNext() async => _ctrl?.playNext();

  @override
  Future<void> skipToPrevious() async => _ctrl?.playPrev();

  @override
  Future<void> onTaskRemoved() async {
    if (!player.playing) await stop();
    return super.onTaskRemoved();
  }
}
