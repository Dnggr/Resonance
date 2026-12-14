/// Turns video-style file names ("Creed - One Last Breath (Official HD Music
/// Video)") into a clean title and artist, offline.
class TidyName {
  final String title;
  final String? artist;
  const TidyName(this.title, [this.artist]);
}

const _junkWords = [
  'official',
  'video',
  'audio',
  'lyric',
  'visualizer',
  'visualiser',
  'hd',
  'hq',
  '4k',
  '1080p',
  '720p',
  'mv',
  'm/v',
  'full song',
  'explicit',
];

final _bracket = RegExp(r'\s*[\(\[\{]([^\)\]\}]*)[\)\]\}]');
final _separator = RegExp(r'\s+[-–—]\s+');
final _pipeTail = RegExp(r'\s*[|｜].*$');
final _bareFeat =
    RegExp(r'\s+(?:ft\.?|feat\.?|featuring)\s+(.+)$', caseSensitive: false);
final _bracketFeat = RegExp(r'[\(\[]\s*(?:ft\.?|feat\.?|featuring)\s+([^\)\]]*)[\)\]]',
    caseSensitive: false);
final _number = RegExp(r'^\d{1,3}\.?$');
final _spaces = RegExp(r'\s{2,}');

bool _isJunk(String inside) {
  final words = inside.toLowerCase().split(RegExp(r'[\s/]+')).toSet();
  final text = inside.toLowerCase();
  return _junkWords.any((w) => w.contains(' ') || w.contains('/')
      ? text.contains(w)
      : words.contains(w) || words.contains('${w}s'));
}

String _stripJunk(String s) {
  var out = s.replaceAll(_pipeTail, '');
  out = out.replaceAllMapped(_bracket, (m) => _isJunk(m[1]!) ? '' : m[0]!);
  out = out.replaceAllMapped(_bracketFeat, (m) => '(feat. ${m[1]!.trim()})');
  return out.replaceAll(_spaces, ' ').trim();
}

/// Moves a trailing "ft. X" into "(feat. X)" and returns the rest.
(String, String?) _takeFeat(String s) {
  final m = _bareFeat.firstMatch(s);
  if (m == null) return (s, null);
  return (s.substring(0, m.start).trim(), m[1]!.trim());
}

TidyName tidyName(String raw) {
  final clean = _stripJunk(raw);
  final sep = _separator.firstMatch(clean);
  String? artist;
  var title = clean;
  if (sep != null) {
    artist = clean.substring(0, sep.start).trim();
    title = clean.substring(sep.end).trim();
  }
  String? feat;
  if (artist != null) {
    final (a, f) = _takeFeat(artist);
    artist = a;
    feat = f;
  }
  final (t, titleFeat) = _takeFeat(title);
  title = t;
  feat = titleFeat ?? feat;
  if (feat != null) title = '$title (feat. $feat)';
  if (title.isEmpty) title = raw.trim();
  if (artist != null && _number.hasMatch(artist)) artist = null;
  return TidyName(title, artist == null || artist.isEmpty ? null : artist);
}

/// Whether a title *tag* should be tidied. With an artist tag set, the title
/// is trusted ("Bohemian Rhapsody - Remastered 2011", "(Live)") unless it
/// starts with that same artist, which is how video titles get copied into
/// tags ("Creed - One Last Breath (Official Video)").
bool tagTitleNeedsTidy(String title, String? artistTag) {
  final artist = artistTag?.trim() ?? '';
  if (artist.isEmpty) return looksMessy(title);
  final sep = _separator.firstMatch(title);
  if (sep == null) return false;
  return similarity(title.substring(0, sep.start), artist) >= 0.8;
}

/// The name carries "Artist - Title" or video junk worth tidying.
bool looksMessy(String raw) =>
    _separator.hasMatch(raw) ||
    _pipeTail.hasMatch(raw) ||
    _bracket.allMatches(raw).any((m) => _isJunk(m[1]!));

final _featBracket =
    RegExp(r'[\(\[][^\)\]]*\b(?:feat|ft|featuring)\b[^\)\]]*[\)\]]', caseSensitive: false);
final _nonWord = RegExp(r'[^\p{L}\p{N}\s]', unicode: true);

Set<String> _tokens(String s, {bool keepJunk = false}) =>
    (keepJunk ? s.replaceAll(_pipeTail, '') : _stripJunk(s))
    .replaceAll(_featBracket, ' ')
    .toLowerCase()
    .replaceAll(_nonWord, ' ')
    .split(RegExp(r'\s+'))
    .where((t) => t.isNotEmpty)
    .toSet();

/// 0..1 word overlap, ignoring case, punctuation, junk and feat credits.
/// With [keepJunkInB], words like "Live Audio" or "Video Edit" in [b] count,
/// so an online result for a different release isn't a perfect match.
double similarity(String a, String b, {bool keepJunkInB = false}) {
  final ta = _tokens(a), tb = _tokens(b, keepJunk: keepJunkInB);
  if (ta.isEmpty || tb.isEmpty) return 0;
  return ta.intersection(tb).length / ta.union(tb).length;
}
