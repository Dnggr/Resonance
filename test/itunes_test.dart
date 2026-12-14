import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:resonance/core/services/itunes.dart';
import 'package:resonance/core/utils/song_names.dart';

Map<String, dynamic> _song(String title, String artist,
        {String album = 'Album', String genre = 'Rock'}) =>
    {
      'trackName': title,
      'artistName': artist,
      'collectionName': album,
      'primaryGenreName': genre,
      'artworkUrl100': 'https://is1.mzstatic.com/x/100x100bb.jpg',
    };

http.Client _client(int status, List<Map<String, dynamic>> results,
        {void Function(Uri)? seen}) =>
    MockClient((req) async {
      seen?.call(req.url);
      return http.Response(jsonEncode({'resultCount': results.length, 'results': results}), status);
    });

void main() {
  test('parses results and upgrades the artwork to 600x600', () async {
    Uri? url;
    final r = await searchItunes('Creed One Last Breath',
        client: _client(200, [_song('One Last Breath', 'Creed')], seen: (u) => url = u));
    expect(url!.host, 'itunes.apple.com');
    expect(url!.queryParameters['entity'], 'song');
    expect(url!.queryParameters['term'], 'Creed One Last Breath');
    expect(r.single.title, 'One Last Breath');
    expect(r.single.artist, 'Creed');
    expect(r.single.album, 'Album');
    expect(r.single.genre, 'Rock');
    expect(r.single.artUrl, 'https://is1.mzstatic.com/x/600x600bb.jpg');
  });

  test('a rate limit or server error is an error, not "no match"', () async {
    expect(() => searchItunes('x', client: _client(429, [])), throwsA(isA<LookupError>()));
    expect(() => searchItunes('x', client: _client(500, [])), throwsA(isA<LookupError>()));
  });

  test('no results is an empty list', () async {
    expect(await searchItunes('x', client: _client(200, [])), isEmpty);
  });

  group('matching', () {
    const want = TidyName('One Last Breath', 'Creed');
    const exact = InfoMatch(title: 'One Last Breath', artist: 'Creed');
    const cover = InfoMatch(title: 'One Last Breath', artist: 'Some Cover Band');

    test('exact title and artist is confident', () {
      expect(isConfident(exact, want), isTrue);
    });
    test('a different artist is not confident', () {
      expect(isConfident(cover, want), isFalse);
    });
    test('without a known artist nothing is confident', () {
      expect(isConfident(exact, const TidyName('One Last Breath')), isFalse);
    });
    test('bestMatch prefers the right artist', () {
      expect(bestMatch([cover, exact], want), same(exact));
    });
    test('bestMatch of nothing is null', () {
      expect(bestMatch([], want), isNull);
    });
  });

  group('review fixes', () {
    test('a weak best match is no match at all', () {
      const want = TidyName('Cotton-Eye Stan');
      const far = InfoMatch(
          title: 'Cotton Eye Joe (Gegagedigedagedago) [Funny Indian Remix]',
          artist: 'Vindaloo Singh');
      expect(bestMatch([far], want), isNull);
    });
    test('a live release of the right song is not auto-applied', () {
      const want = TidyName('One Last Breath', 'Creed');
      const live = InfoMatch(title: 'One Last Breath (Live Audio)', artist: 'Creed');
      expect(isConfident(live, want), isFalse);
    });
  });
}

