const audioExtensions = ['mp3', 'flac', 'm4a', 'weba'];

final _audioExt =
    RegExp('\\.(${audioExtensions.join('|')})\$', caseSensitive: false);

String stripAudioExt(String path) => path.replaceAll(_audioExt, '');

String? audioExtOf(String path) =>
    _audioExt.firstMatch(path)?.group(1)?.toLowerCase();

const minSongBytes = 500 * 1024;

const _nonMusicFolderWords = [
  'record',
  'ringtone',
  'notification',
  'alarm',
  'voice',
  'whatsapp',
  'telegram',
  'podcast',
  'audiobook',
];

bool isNonMusicFolder(String relativeDir) {
  for (final segment in relativeDir.toLowerCase().split('/')) {
    if (segment.isEmpty) continue;
    if (segment.startsWith('.')) return true;
    if (_nonMusicFolderWords.any(segment.contains)) return true;
  }
  return false;
}
