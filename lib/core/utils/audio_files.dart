const audioExtensions = ['mp3', 'flac', 'm4a', 'weba', 'opus', 'ogg'];

final _audioExt =
    RegExp('\\.(${audioExtensions.join('|')})\$', caseSensitive: false);

String stripAudioExt(String path) => path.replaceAll(_audioExt, '');

String? audioExtOf(String path) =>
    _audioExt.firstMatch(path)?.group(1)?.toLowerCase();
