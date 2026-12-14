import 'package:flutter_test/flutter_test.dart';
import 'package:resonance/core/utils/song_names.dart';

void main() {
  void expectTidy(String raw, String title, String? artist) {
    final t = tidyName(raw);
    expect(t.title, title, reason: raw);
    expect(t.artist, artist, reason: raw);
  }

  group('tidyName', () {
    test('splits artist and strips video junk', () {
      expectTidy('Creed - One Last Breath (Official HD Music Video)', 'One Last Breath', 'Creed');
    });
    test('keeps meaningful brackets like (Slowed)', () {
      expectTidy('DJ Nestor - Sleepwalker (Slowed)', 'Sleepwalker (Slowed)', 'DJ Nestor');
    });
    test('keeps feat credits in the title', () {
      expectTidy('Cowbell Cult - Smoke (feat. JOEHDAH)', 'Smoke (feat. JOEHDAH)', 'Cowbell Cult');
    });
    test('a bare hyphen is not a separator', () {
      expectTidy('Cotton-Eye Stan', 'Cotton-Eye Stan', null);
    });
    test('en dash separator, several junk tags', () {
      expectTidy('Artist – Song [HD] (Lyrics)', 'Song', 'Artist');
    });
    test('pipe tails are dropped', () {
      expectTidy('Song | Official Audio', 'Song', null);
    });
    test('ft. becomes (feat. …)', () {
      expectTidy('Artist - Song ft. Other', 'Song (feat. Other)', 'Artist');
    });
    test('plain names pass through', () {
      expectTidy('Chezile - Beanie', 'Beanie', 'Chezile');
      expectTidy('Daylight', 'Daylight', null);
    });
    test('only the first separator splits', () {
      expectTidy('Artist - Song - Remix', 'Song - Remix', 'Artist');
    });
  });

  test('looksMessy', () {
    expect(looksMessy('Creed - One Last Breath'), isTrue);
    expect(looksMessy('Song (Official Video)'), isTrue);
    expect(looksMessy('One Last Breath'), isFalse);
    expect(looksMessy('Cotton-Eye Stan'), isFalse);
  });

  group('similarity', () {
    test('ignores case and punctuation', () {
      expect(similarity('One Last Breath', 'one last breath!'), 1.0);
    });
    test('feat credits do not hurt', () {
      expect(similarity('Smoke (feat. X)', 'Smoke'), greaterThanOrEqualTo(0.85));
    });
    test('a different artist scores low', () {
      expect(similarity('Creed', 'Creed Bratton'), lessThan(0.8));
    });
  });

  group('review fixes', () {
    test('a tagged title is only tidied when it starts with the tagged artist', () {
      expect(tagTitleNeedsTidy('Bohemian Rhapsody - Remastered 2011', 'Queen'), isFalse);
      expect(tagTitleNeedsTidy('Song (Video Edit)', 'Band'), isFalse);
      expect(tagTitleNeedsTidy('Creed - One Last Breath (Official Video)', 'Creed'), isTrue);
      expect(tagTitleNeedsTidy('Creed - One Last Breath', null), isTrue);
      expect(tagTitleNeedsTidy('One Last Breath', null), isFalse);
    });

    test('a track number is not an artist', () {
      expectTidy('01 - Track Name', 'Track Name', null);
    });

    test('square-bracket feat credits keep matching brackets', () {
      expectTidy('Song [ft. Bob]', 'Song (feat. Bob)', null);
    });

    test('a live or edited release is not a perfect match for the studio title', () {
      expect(similarity('One Last Breath', 'One Last Breath (Live Audio)', keepJunkInB: true),
          lessThan(0.85));
      expect(similarity('Smoke', 'Smoke (feat. X)', keepJunkInB: true),
          greaterThanOrEqualTo(0.85));
    });
  });
}

