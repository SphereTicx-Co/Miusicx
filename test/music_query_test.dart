import 'dart:convert';
import 'dart:io';
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:miusicx/features/playback/data/music_lookup.dart';
import 'package:miusicx/features/playback/data/lookup_results.dart';

void main() {
  const jesse = MusicQuery(
    SearchKind.artwork,
    'La de la mala suerte',
    title: 'La de la mala suerte',
    artist: 'Jesse & Joy',
    album: '¿Con quién se queda el perro? (iTunes Exclusive)',
    seconds: 251,
  );
  test('Consulta por campos, edición complementaria, tiempos y URL', () {
    final urls = jesse.recordings.toList();
    expect(urls.toSet(), hasLength(urls.length));
    for (final url in urls) {
      expect(url.scheme, 'https');
      expect(url.host, 'musicbrainz.org');
      expect(url.queryParameters['fmt'], 'json');
      expect(url.queryParametersAll['query'], hasLength(1));
    }
    expect(urls.first.toString(), contains('%26'));
    expect(
      urls.first.queryParameters['query'],
      'release:"¿Con quién se queda el perro?" AND artist:"Jesse & Joy" AND status:official',
    );
    expect(
      jesse.attempts.any((a) => a.title.isEmpty && a.album.isNotEmpty),
      isTrue,
    );
    expect(jesse.album, contains('iTunes Exclusive'));
    expect(searchTerm('Álbum – Remastered 2022'), 'Álbum');
    expect(searchTerm('東京 (Deluxe Edition)'), '東京');
    expect(searchTerm('Deluxe'), 'Deluxe');
  });
  test('Bésame busca álbum antes que pista y descarta banners', () async {
    const q = MusicQuery(
      SearchKind.artwork,
      'Bésame',
      title: 'Bésame',
      artist: 'Camila',
      album: 'Dejarte de amar',
    );
    expect(q.recordings.first.path, '/ws/2/release');
    expect(
      q.recordings.elementAt(1).queryParameters['query'],
      'recording:"Bésame" AND artist:"Camila"',
    );
    final engine = MusicLookup();
    engine.providers[SearchKind.commons] = (_) async => [
      for (final name in [
        'Dejarte de amar Camila',
        'Camila logo Dejarte de amar',
        'Otro',
      ])
        {'title': name, 'dimensions': '800 × 800'},
      {'title': 'Dejarte de amar Camila', 'dimensions': '800 × 200'},
    ];
    expect(
      await engine.lookup(
        const MusicQuery(SearchKind.commons, 'Dejarte de amar Camila'),
      ),
      hasLength(1),
    );
  });
  test('TLS no equivale a sin resultados ni a modo offline', () {
    expect(LookupFailure.from(const HandshakeException()), LookupFailure.tls);
    expect(LookupFailure.offline, isNot(LookupFailure.disabled));
    expect(
      LookupFailure.from(const SocketException('Failed host lookup')),
      LookupFailure.dns,
    );
    expect(LookupFailure.http(404, api: true), isNot(LookupFailure.missing));
    expect(
      parseLookup((
        'musicbrainz.org',
        '',
        '',
        utf8.encode('{"count":0,"releases":[]}'),
      )),
      isEmpty,
    );
  });
  test('LRCLIB v2 devuelve campos básicos sin importar letras', () {
    final rows = parseLookup((
      'lrclib.net',
      '/api/v2/search',
      '',
      utf8.encode(
        jsonEncode([
          {
            'trackName': jesse.title,
            'artistName': jesse.artist,
            'duration': 251,
            'plainLyrics': 'x',
          },
          <String, String>{},
        ]),
      ),
    ));
    expect(rows.single['seconds'], '251');
    expect(rows.single.containsKey('lyrics'), isFalse);
  });
  test('HTTP y cupos', () {
    expect(LookupFailure.http(429, api: true), LookupFailure.limited);
    expect(LookupFailure.http(503, api: true), LookupFailure.busy);
    expect(LookupFailure.http(404, api: false), LookupFailure.missing);
    expect(
      LookupFailure.http(404, api: true, artwork: true),
      LookupFailure.httpError,
    );
    expect(
      LookupFailure.http(404, api: false, artwork: true),
      LookupFailure.missing,
    );
    expect(LookupFailure.http(504, api: true), LookupFailure.timeout);
  });
  const query = MusicQuery(
    SearchKind.lyrics,
    'Canción Alba',
    title: 'Canción',
    artist: 'Alba',
    seconds: 180,
  );
  const row = {
    'title': 'Cancion',
    'artist': 'Alba',
    'seconds': '181',
    'lyrics': 'Texto',
  };
  test('Unicode y variantes de grabación', () {
    expect(
      musicKey('CANCIÓN — 東京'),
      musicKey('canció n 東京'.replaceFirst(' n', 'n')),
    );
    expect(musicKey('Київ'), isNotEmpty);
    for (final version in ['Live', 'Remix', 'Remastered', 'Deluxe']) {
      expect(
        query.score({...row, 'title': 'Canción ($version)'}),
        lessThan(query.score(row)),
      );
    }
    expect(query.score({...row, 'artist': 'Otro'}), lessThan(query.score(row)));
    expect(query.score({...row, 'seconds': '90'}), lessThan(query.score(row)));
  });
  test('Descarta homónimos, prefijos y versiones incompatibles', () {
    expect(query.plausible(row), isTrue);
    for (final bad in [
      {'artist': 'Otro'},
      {'title': 'Canción nueva'},
      {'title': 'Canción (Live)'},
      {'seconds': '150'},
    ]) {
      expect(query.plausible({...row, ...bad}), isFalse);
    }
  });
  test('Orden, duplicados y preferencia sincronizada', () {
    final rows = query.rank([
      row,
      row,
      {...row, 'synced': 'true', 'lyrics': '[00:02]Texto'},
    ]);
    expect(rows.length, 2);
    expect(rows.first['synced'], 'true');
  });
  test(
    'No se envían rutas ni se usa el transporte para términos inválidos',
    () async {
      final engine = MusicLookup();
      engine.providers[SearchKind.lyrics] = (_) => fail('consulta inesperada');
      await expectLater(
        engine.lookup(
          const MusicQuery(SearchKind.lyrics, 'content://music/private'),
        ),
        throwsFormatException,
      );
    },
  );
  test('Descarta resultados obsoletos', () async {
    final engine = MusicLookup();
    final pending = Completer<LookupRows>();
    engine.providers[SearchKind.lyrics] = (_) => pending.future;
    final first = engine.lookup(query);
    engine.cancel();
    pending.complete([row]);
    await expectLater(first, throwsA(LookupFailure.cancelled));
  });
  test('MusicBrainz distingue ediciones y extrae identificadores', () {
    const id = '12345678-abcd-abcd-abcd-123456789abc';
    final bytes = utf8.encode(
      jsonEncode({
        'recordings': [
          {
            'title': 'Sol',
            'id': id,
            'length': 90000,
            'isrcs': ['USABC1234567'],
            'releases': [
              for (final n in [1, 2])
                {
                  'title': 'Sol',
                  'id': '0000000$n-abcd-abcd-abcd-123456789abc',
                  'release-group': {
                    'id': id,
                    'primary-type': 'Album',
                    if (n == 1) 'secondary-types': ['Live'],
                  },
                },
            ],
          },
        ],
      }),
    );
    final rows = parseLookup(('musicbrainz.org', '', '', bytes));
    expect(rows.length, 2);
    expect(rows.first['seconds'], '90');
    expect(rows.first['isrc'], 'USABC1234567');
    expect(const MusicQuery(SearchKind.artwork, 'Sol').rank(rows).length, 1);
    final covers = const MusicQuery(
      SearchKind.artwork,
      'Sol',
    ).rank(rows.map(releaseCover).toList());
    expect(covers, hasLength(2));
    expect(
      covers.first['image'],
      'https://coverartarchive.org/release/00000002-abcd-abcd-abcd-123456789abc/front-250',
    );
    expect(rows.first['image'], contains('/release-group/'));
  });
}
