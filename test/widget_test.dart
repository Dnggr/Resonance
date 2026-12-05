import 'package:flutter_test/flutter_test.dart';
import 'package:resonance/core/utils/audio_files.dart';
import 'package:resonance/features/downloader/services/downloader_service.dart';
import 'package:resonance/lyrics/lyrics_store.dart';

void main() {
  test('parses centisecond and millisecond stamps in time order', () {
    final lines = parseLrc('[00:12.50]second\n[00:01.250]first\n');
    expect(lines.map((l) => l.text), ['first', 'second']);
    expect(lines[0].time, const Duration(seconds: 1, milliseconds: 250));
    expect(lines[1].time, const Duration(seconds: 12, milliseconds: 500));
  });

  test('expands several stamps on one line and skips tags', () {
    final lines = parseLrc('[ar:Someone]\r\n[00:05.00][01:05.00]chorus\r\n');
    expect(lines.length, 2);
    expect(lines.every((l) => l.text == 'chorus'), isTrue);
    expect(lines[1].time, const Duration(minutes: 1, seconds: 5));
  });

  test('accepts stamps without a fraction and plain text yields nothing', () {
    expect(parseLrc('[02:03]line').single.time,
        const Duration(minutes: 2, seconds: 3));
    expect(parseLrc('just some words\nmore words'), isEmpty);
  });

  test('formats stamps that parse back to the same time', () {
    const time = Duration(minutes: 71, seconds: 4, milliseconds: 320);
    expect(formatLrcTime(time), '[71:04.32]');
    expect(parseLrc('${formatLrcTime(time)}x').single.time, time);
  });

  test('audio extensions are recognised and stripped', () {
    expect(stripAudioExt('/music/Song.Name.weba'), '/music/Song.Name');
    expect(stripAudioExt('/music/Song.M4A'), '/music/Song');
    expect(audioExtOf('/music/Song.MP3'), 'mp3');
    expect(audioExtOf('/music/Song.m4a.part'), isNull);
  });

  test('video titles are split into artist and song', () {
    final a = cleanYouTubeTitle(
        'Daft Punk - Get Lucky (Official Audio) ft. Pharrell', 'DaftPunkVEVO');
    expect(a.artist, 'Daft Punk');
    expect(a.title, 'Get Lucky');

    final b = cleanYouTubeTitle('Yellow [Official Video]', 'Coldplay - Topic');
    expect(b.artist, 'Coldplay');
    expect(b.title, 'Yellow');
  });
}
