import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

enum LookupFailure implements Exception {
  offline('Sin conexión a Internet.'),
  dns('No se pudo resolver la dirección del proveedor.'),
  tls('No se pudo establecer una conexión segura.'),
  unavailable('Servicio temporalmente no disponible.'),
  busy('Proveedor ocupado. Inténtalo más tarde.'),
  limited('Límite de consultas alcanzado.'),
  timeout('Tiempo de espera agotado.'),
  missing('No se encontraron coincidencias.'),
  invalid('Error al procesar los resultados.'),
  cancelled('Consulta cancelada.');

  const LookupFailure(this.message);
  final String message;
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

typedef LookupRows = List<Map<String, String>>;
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
  return 'https://coverartarchive.org/${group == null ? 'release' : 'release-group'}/$id/front-250';
}

LookupRows parseLookup((String, String, String, Uint8List) input) {
  final (host, action, props, bytes) = input;
  final result = jsonDecode(utf8.decode(bytes)) as _Json;
  if (result.containsKey('error') || result.containsKey('errors')) {
    final code = _map(result['error'])['code'];
    if (code == 'ratelimited') throw LookupFailure.limited;
    throw LookupFailure.unavailable;
  }
  if (host == 'musicbrainz.org') return _recordings(result);
  if (host == 'commons.wikimedia.org') return _commons(result);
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
        in releases.isEmpty ? [<String, dynamic>{}] : releases.take(3)) {
      final group = _map(release['release-group'])['id'];
      final image = _image(group, release['id']);
      if (!seen.add('$rid:$image')) continue;
      final media = _objects(release['media']).firstOrNull;
      final raw = media?['track'] ?? media?['tracks'];
      final track = raw is _Json ? raw : _objects(raw).firstOrNull;
      final year =
          _year(release['date']) ?? _year(recording['first-release-date']);
      rows.add({
        'title': title,
        'artist': artist,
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

LookupRows _commons(_Json result) {
  if (result['query'] == null && result.containsKey('batchcomplete')) return [];
  final pages = _map(result['query'])['pages'] as List;
  final rows = <Map<String, String>>[];
  for (final page in pages.whereType<_Json>()) {
    final info = _objects(page['imageinfo']).firstOrNull;
    if (info == null) continue;
    final license = _map(
      _map(info['extmetadata'])['LicenseShortName'],
    )['value'];
    final thumb = _text(info['thumburl']);
    if ((license == 'CC0' || license == 'Public domain') && thumb != null) {
      rows.add({
        'title': page['title'] as String,
        'artist': license.toString(),
        'image': thumb,
        if (_text(info['url']) case final String url) 'full': url,
        'source': info['descriptionurl'] as String,
      });
    }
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
