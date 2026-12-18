import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../domain/music_query.dart';
export '../domain/music_query.dart';

import 'dart:typed_data';

enum LookupFailure implements Exception {
  disabled('Modo sin conexión activo. Puedes cambiarlo en Ajustes.'),
  offline('Sin conexión a Internet.'),
  dns('No se pudo resolver la dirección del proveedor.'),
  tls('No se pudo establecer una conexión segura.'),
  connection('Se interrumpió la conexión con el proveedor.'),
  httpError('El proveedor rechazó la solicitud HTTP.'),
  json('MusicBrainz devolvió una respuesta JSON no válida.'),
  contentType('El proveedor devolvió un tipo de contenido inesperado.'),
  unavailable('Servicio temporalmente no disponible.'),
  busy('Proveedor ocupado. Inténtalo más tarde.'),
  limited('Límite de consultas alcanzado.'),
  timeout('Tiempo de espera agotado.'),
  missing('No se encontraron coincidencias.'),
  invalid('Error al procesar los resultados.'),
  cancelled('Consulta cancelada.');

  const LookupFailure(this.message);
  final String message;
  static LookupFailure http(
    int code, {
    required bool api,
    bool artwork = false,
  }) => switch (code) {
    429 => LookupFailure.limited,
    503 => LookupFailure.busy,
    408 || 504 => LookupFailure.timeout,
    404 when !api => LookupFailure.missing,
    >= 400 && < 500 when artwork => LookupFailure.httpError,
    400 || 422 => LookupFailure.invalid,
    _ => LookupFailure.unavailable,
  };
  static LookupFailure from(Object error) {
    if (error is LookupFailure) return error;
    if (error is TimeoutException ||
        error is SocketException &&
            const {110, 10060}.contains(error.osError?.errorCode)) {
      return timeout;
    }
    if (error is TlsException) return tls;
    if (error is SocketException &&
        error.message.toLowerCase().contains('host lookup')) {
      return dns;
    }
    if (error is IOException) return unavailable;
    return invalid;
  }
}

typedef _Json = Map<String, dynamic>;
final _mbid = RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$');
final _qid = RegExp(r'^Q[1-9]\d*$');

String? _text(Object? v) =>
    v is String && v.trim().isNotEmpty ? v.trim() : null;
List<_Json> _objects(Object? v) =>
    v is List ? v.whereType<_Json>().toList() : [];
_Json _map(Object? v) => v is _Json ? v : const {};
String? _year(Object? v) =>
    RegExp(r'^\+?(\d{4})(?:-|$)').firstMatch(v?.toString() ?? '')?[1];
String? _image(Object? group, Object? release) {
  final id = group ?? release;
  if (id is! String || !_mbid.hasMatch(id)) return null;
  return Uri.https(
    'coverartarchive.org',
    '/${group == null ? 'release' : 'release-group'}/$id/front-250',
  ).toString();
}

Map<String, String> releaseCover(Map<String, String> row) {
  final image = _image(null, row['release']);
  return image == null
      ? row
      : {
          ...row,
          'image': image,
          'source': 'https://musicbrainz.org/release/${row['release']}',
        };
}

LookupRows parseLookup((String, String, String, Uint8List) input) {
  final (host, action, props, bytes) = input;
  final decoded = jsonDecode(utf8.decode(bytes));
  if (host == 'lrclib.net') {
    if (decoded is! List) throw LookupFailure.invalid;
    if (decoded.isNotEmpty &&
        !_objects(decoded).any((r) => _text(r['trackName']) != null)) {
      throw LookupFailure.invalid;
    }
    if (action == '/api/v2/search') {
      return [
        for (final item in _objects(decoded))
          if (_text(item['trackName']) case final String title)
            if (_text(item['artistName']) case final String artist)
              {
                'provider': 'LRCLIB',
                'title': title,
                'artist': artist,
                'album': ?_text(item['albumName']),
                if (item['duration'] case final num seconds)
                  'seconds': seconds.round().toString(),
              },
      ];
    }
    return [
      for (final item in _objects(decoded))
        if (_text(item['syncedLyrics']) ?? _text(item['plainLyrics'])
            case final String lyrics)
          if (lyrics.length <= 262144 && _text(item['trackName']) != null)
            {
              'title': _text(item['trackName'])!,
              'artist': _text(item['artistName']) ?? '',
              'album': _text(item['albumName']) ?? '',
              'seconds': item['duration'] is num
                  ? (item['duration'] as num).round().toString()
                  : '',
              'lyrics': lyrics,
              'provider': 'LRCLIB',
              'synced': (_text(item['syncedLyrics']) != null).toString(),
            },
    ];
  }
  final result = decoded as _Json;
  if (result.containsKey('error') || result.containsKey('errors')) {
    final code = _map(result['error'])['code'];
    if (code == 'ratelimited') throw LookupFailure.limited;
    throw LookupFailure.unavailable;
  }
  if (host == 'musicbrainz.org' &&
      result['id'] != null &&
      result['recordings'] == null) {
    final composers = {
      for (final relation in _objects(result['relations']))
        for (final credit in [
          relation,
          ..._objects(_map(relation['work'])['relations']),
        ])
          if (credit['type'] == 'composer')
            ?_text(_map(credit['artist'])['name']),
    };
    return [
      {
        'composer': ?_text(composers.join(', ')),
        'genre': ?_text(_objects(result['genres']).firstOrNull?['name']),
        if (result['isrcs'] case final List<Object?> codes)
          'isrc': ?codes
              .whereType<String>()
              .where(
                (s) => RegExp(r'^[A-Z]{2}[A-Z0-9]{3}[0-9]{7}$').hasMatch(s),
              )
              .firstOrNull,
      },
    ];
  }
  if (host == 'musicbrainz.org' && result['releases'] is List) {
    return [
      for (final release in _objects(result['releases']))
        if (release['status'] == 'Official' && _text(release['title']) != null)
          if (_image(null, release['id']) case final String image)
            {
              'image': image,
              'provider': 'MusicBrainz',
              'album': release['title'] as String,
              'title': release['title'] as String,
              'artist': _objects(release['artist-credit'])
                  .map(
                    (a) =>
                        '${a['name'] ?? _map(a['artist'])['name'] ?? ''}${a['joinphrase'] ?? ''}',
                  )
                  .join(),
              'source': 'https://musicbrainz.org/release/${release['id']}',
              'edition': 'Oficial',
              'release': release['id'] as String,
              'year': ?_year(release['date']),
              'country': ?_text(release['country']),
            },
    ];
  }
  if (host == 'musicbrainz.org') return _recordings(result);
  if (action == 'query') {
    final hits = _map(result['query'])['search'] as List;
    return [
      for (final hit in hits)
        if (_text(_map(hit)['title']) case final String id
            when _qid.hasMatch(id))
          {'id': id}
        else
          throw LookupFailure.invalid,
    ];
  }
  return _entities(result, props == 'labels');
}

LookupRows _recordings(_Json result) {
  final recordings = result['recordings'] as List;
  final seen = <String>{};
  final rows = <Map<String, String>>[];
  for (final recording in recordings.whereType<_Json>()) {
    final title = _text(recording['title']);
    final rid = _text(recording['id']);
    if (title == null || rid == null || !_mbid.hasMatch(rid)) continue;
    final artist = _objects(recording['artist-credit'])
        .map((a) {
          final name =
              _text(a['name']) ?? _text(_map(a['artist'])['name']) ?? '';
          return name +
              (a['joinphrase'] is String ? a['joinphrase'] as String : '');
        })
        .join()
        .trim();
    final releases = _objects(recording['releases']);
    for (final release
        in releases.isEmpty ? [<String, dynamic>{}] : releases.take(24)) {
      final group = _map(release['release-group']);
      final image = _image(group['id'], release['id']);
      if (!seen.add('$rid:${release['id']}:$image')) continue;
      final media = _objects(release['media']).firstOrNull;
      final raw = media?['track'] ?? media?['tracks'];
      final track = raw is _Json ? raw : _objects(raw).firstOrNull;
      final year =
          _year(release['date']) ?? _year(recording['first-release-date']);
      rows.add({
        'title': title,
        'artist': artist,
        'mbid': rid,
        'provider': 'MusicBrainz',
        'release': ?_text(release['id']),
        'country': ?_text(release['country']),
        'edition': ?_text(group['primary-type']),
        if (group['secondary-types'] case final List<Object?> types
            when types.isNotEmpty)
          'secondaryTypes': types.whereType<String>().join('|'),
        if (recording['length'] case final int ms when ms > 0)
          'seconds': (ms / 1000).round().toString(),
        if (recording['isrcs'] case final List<Object?> codes)
          'isrc': ?codes
              .whereType<String>()
              .where(
                (v) => RegExp(r'^[A-Z]{2}[A-Z0-9]{3}[0-9]{7}$').hasMatch(v),
              )
              .firstOrNull,
        'albumArtist': ?_text(
          _objects(release['artist-credit'])
              .map(
                (a) =>
                    _text(a['name']) ?? _text(_map(a['artist'])['name']) ?? '',
              )
              .where((s) => s.isNotEmpty)
              .join(', '),
        ),
        'genre': ?_text(_objects(recording['genres']).firstOrNull?['name']),
        'composer': ?_text(
          _objects(recording['relations'])
              .where((a) => a['type'] == 'composer')
              .map((a) => _map(a['artist'])['name'])
              .firstOrNull,
        ),
        if (_text(release['title']) case final String album) 'album': album,
        'year': ?year,
        if (track?['position'] is int)
          'trackNumber': track!['position'].toString(),
        if (media?['position'] is int)
          'discNumber': media!['position'].toString(),
        'image': ?image,
        'source': 'https://musicbrainz.org/recording/$rid',
      });
    }
  }
  if (rows.isEmpty && (recordings.isNotEmpty || result['count'] != 0)) {
    throw LookupFailure.invalid;
  }
  return rows;
}

LookupRows _entities(_Json result, bool labelsOnly) {
  final items = result['entities'] as _Json;
  final rows = <Map<String, String>>[];
  for (final entry in items.entries) {
    final item = entry.value as _Json;
    if (item.containsKey('missing')) continue;
    final labels = _map(item['labels']);
    final title =
        _text(_map(labels['es'])['value']) ??
        _text(_map(labels['en'])['value']);
    if (title == null) continue;
    final row = {'id': entry.key, 'title': title};
    if (labelsOnly) {
      rows.add(row);
      continue;
    }
    final claims = item['claims'] as _Json;
    Iterable<String> values(String property) sync* {
      for (final claim in _objects(claims[property])) {
        if (claim['rank'] == 'deprecated') continue;
        final raw = _map(_map(claim['mainsnak'])['datavalue'])['value'];
        final value = raw is String
            ? raw
            : _text(_map(raw)['id'] ?? _map(raw)['time']);
        if (value != null) yield value;
      }
    }

    final performers = values('P175')
        .where(_qid.hasMatch)
        .toSet()
        .take(4)
        .toList();
    if (performers.isEmpty) continue;
    final album = values('P1433').where(_qid.hasMatch).firstOrNull;
    final track = values('P31').any(const {'Q7302866', 'Q55850593'}.contains);
    final song =
        track ||
        values('P435').isNotEmpty ||
        values('P31').any(const {'Q7366', 'Q105543609'}.contains);
    final image = _image(
      values('P436').firstOrNull,
      values('P5813').firstOrNull,
    );
    final year = _year(values('P577').firstOrNull);
    rows.add({
      ...row,
      'performers': performers.join('|'),
      if (song) 'song': track ? 'recording' : 'work',
      if (album != null && track) 'collection': album,
      'year': ?year,
      'image': ?image,
    });
  }
  return rows;
}
