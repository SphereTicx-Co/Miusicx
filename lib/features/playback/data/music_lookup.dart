import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show ImmutableBuffer, ImageDescriptor;

import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'package:flutter/services.dart' show MethodChannel;

import '../../library/data/resource_cache.dart';
import 'lookup_results.dart';

export 'lookup_results.dart' show LookupFailure;

typedef _Response = ({Uint8List bytes, LookupRows? rows});
const _mb = 'musicbrainz.org';
const _wiki = 'www.wikidata.org';
const _commons = 'commons.wikimedia.org';
const _archive = 'coverartarchive.org';

class MusicLookup {
  static final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 7)
    ..maxConnectionsPerHost = 3
    ..userAgent = 'Miusicx/0.4.2 (https://github.com/SphereTicx-Co/Miusicx)';
  static final _cache = <String, ({_Response data, int expires})>{};
  static final _jobs = <String, _Download>{};
  static int _bytes = 0;
  static int _generation = 0;
  static void clear() {
    _generation++;
    _cache.clear();
    _bytes = 0;
  }

  bool _closed = false;
  String source = 'MusicBrainz · Cover Art Archive';
  LookupFailure? primaryFailure;

  void cancel() {
    _closed = true;
    for (final job in _jobs.values.toList()) {
      if (job.users.remove(this) && job.users.isEmpty) {
        _jobs.remove(job.url);
        job.stop();
      }
    }
  }

  Future<_Response> _get(String url) async {
    if (_closed) throw LookupFailure.cancelled;
    final hit = _cache.remove(url);
    if (hit != null) {
      if (hit.expires > DateTime.now().millisecondsSinceEpoch) {
        _cache[url] = hit;
        return hit.data;
      }
      _bytes -= hit.data.bytes.length;
    }
    final job = _jobs.putIfAbsent(url, () => _Download(url));
    job.users.add(this);
    try {
      final data = await job.result;
      if (_closed) throw LookupFailure.cancelled;
      return data;
    } finally {
      job.users.remove(this);
    }
  }

  Future<Uint8List> fetch(String url) async => (await _get(url)).bytes;
  Future<LookupRows> _query(Uri uri) async =>
      (await _get(uri.toString())).rows!;

  static void _remember(String url, _Response data, int expires) {
    _bytes -= _cache.remove(url)?.data.bytes.length ?? 0;
    _cache[url] = (data: data, expires: expires);
    _bytes += data.bytes.length;
    while (_cache.length > 64 || _bytes > 12000000) {
      _bytes -= _cache.remove(_cache.keys.first)!.data.bytes.length;
    }
  }

  Future<LookupRows> search(
    String query, {
    required bool commons,
    required bool art,
    String title = '',
    String artist = '',
    String album = '',
  }) async {
    final text = query.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (commons) return commonsImages(text);
    // Treat the editor's values as literal terms, never as Lucene syntax.
    String quote(String value) =>
        '"${value.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';
    final fields = [
      if (title.isNotEmpty) 'recording:${quote(title)}',
      if (artist.isNotEmpty) 'artist:${quote(artist)}',
      if (album.isNotEmpty) 'release:${quote(album)}',
    ];
    final lucene = fields.isEmpty
        ? text.split(' ').map(quote).join(' ')
        : fields.join(' AND ');
    try {
      final found = await _query(
        Uri.https(_mb, '/ws/2/recording', {
          'query': lucene,
          'fmt': 'json',
          'limit': '16',
        }),
      );
      if (found.isNotEmpty || title.isEmpty || album.isEmpty) return found;
      // An incorrect album is common when correcting existing tags.
      return await _query(
        Uri.https(_mb, '/ws/2/recording', {
          'query': fields.take(fields.length - 1).join(' AND '),
          'fmt': 'json',
          'limit': '16',
        }),
      );
    } on LookupFailure catch (failure) {
      if (_closed || failure == LookupFailure.cancelled) rethrow;
      primaryFailure = failure;
      // Earlier builds stored raw free-text URLs. Never resend the legacy query.
      final legacy = Uri.https(_mb, '/ws/2/recording/', {
        'query': query,
        'fmt': 'json',
        'limit': '16',
      });
      final cached = await _Download(legacy.toString())._disk();
      if (!_closed && cached != null && cached.rows!.isNotEmpty) {
        source = 'MusicBrainz · Caché local';
        return cached.rows!;
      }
      if (_closed) throw LookupFailure.cancelled;
      final terms = art && album.isNotEmpty ? album : title;
      source = 'Wikidata';
      return _wikidata(terms.isEmpty ? text : terms, art, artist);
    }
  }

  Future<LookupRows> commonsImages(String text) {
    source = 'Wikimedia Commons · CC0 y dominio público';
    return _query(
      Uri.https(_commons, '/w/api.php', {
        'action': 'query',
        'generator': 'search',
        'gsrsearch': '$text filetype:bitmap',
        'gsrnamespace': '6',
        'gsrlimit': '20',
        'prop': 'imageinfo',
        'iiprop': 'url|extmetadata',
        'iiurlwidth': '250',
        'format': 'json',
        'formatversion': '2',
      }),
    );
  }

  // Batch entity and credit resolution. No requests per search result.
  Future<LookupRows> _wikidata(String text, bool art, String artistHint) async {
    Future<LookupRows> api(Map<String, String> params) => _query(
      Uri.https(_wiki, '/w/api.php', {
        'format': 'json',
        'formatversion': '2',
        'maxage': '3600',
        ...params,
      }),
    );
    final terms = text.replaceAll(RegExp(r'[:|"\[\]{}]'), ' ').trim();
    if (terms.isEmpty) return [];
    final hits = await api({
      'action': 'query',
      'list': 'search',
      'srnamespace': '0',
      'srlimit': '8',
      'srprop': '',
      'srsearch': '$terms haswbstatement:P175',
    });
    if (hits.isEmpty) return [];
    final items = await api({
      'action': 'wbgetentities',
      'props': 'labels|claims',
      'languages': 'es|en',
      'ids': hits.map((e) => e['id']).join('|'),
    });
    final relevant = items
        .where((e) => art ? e.containsKey('image') : e.containsKey('song'))
        .toList();
    if (relevant.isEmpty) return [];
    final ids = {
      for (final item in relevant) ...[
        ...item['performers']!.split('|'),
        if (item['collection'] != null) item['collection']!,
      ],
    };
    final labels = await api({
      'action': 'wbgetentities',
      'props': 'labels',
      'languages': 'es|en',
      'ids': ids.take(40).join('|'),
    });
    final names = {for (final row in labels) row['id']: row['title']};
    final rows = <Map<String, String>>[];
    for (final item in relevant) {
      final artists = item['performers']!
          .split('|')
          .map((id) => names[id])
          .nonNulls
          .toSet();
      if (artists.isEmpty) continue;
      // A musical work may list unrelated cover performers, not a single collaboration.
      final hint = artistHint.trim().toLowerCase();
      if (hint.isNotEmpty &&
          !artists.any(
            (name) =>
                hint.contains(name.toLowerCase()) ||
                name.toLowerCase().contains(hint),
          )) {
        continue;
      }
      final work = item['song'] == 'work';
      final matches = artists.where(
        (name) => (hint.isEmpty ? text.toLowerCase() : hint).contains(
          name.toLowerCase(),
        ),
      );
      final artist = work && artists.length > 1
          ? (matches.firstOrNull ?? '')
          : artists.join(', ');
      if (artist.isEmpty) continue;
      rows.add({
        'title': item['title']!,
        'artist': artist,
        if (names[item['collection']] case final String album) 'album': album,
        if ((!work || artists.length == 1) && item['year'] != null)
          'year': item['year']!,
        if (item['image'] case final String image) 'image': image,
        'source': 'https://www.wikidata.org/wiki/${item['id']}',
      });
    }
    return rows;
  }
}

class _Download {
  _Download(this.url);
  final generation = MusicLookup._generation;
  final String url;
  final users = <MusicLookup>{};
  static final _slots = <String, Future<void>>{};
  static final _backoff = <String, ({DateTime until, LookupFailure failure})>{};
  late final Future<_Response> result = _run().whenComplete(() {
    if (identical(MusicLookup._jobs[url], this)) MusicLookup._jobs.remove(url);
  });
  HttpClientRequest? request;
  bool stopped = false;
  final _cancel = Completer<_Response>();
  bool _started = false;
  void stop([LookupFailure reason = LookupFailure.cancelled]) {
    stopped = true;
    if (_started && !_cancel.isCompleted) _cancel.completeError(reason);
    request?.abort();
  }

  late final uri = Uri.parse(url);
  late final api = const {_mb, _wiki, _commons}.contains(uri.host);
  late final category = api ? 'queries' : 'images';

  Future<_Response> _validate(Uint8List bytes) async {
    if (api) {
      final rows = await compute(parseLookup, (
        uri.host,
        uri.queryParameters['action'] ?? '',
        uri.queryParameters['props'] ?? '',
        bytes,
      ));
      return (bytes: bytes, rows: rows);
    }
    final buffer = await ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ImageDescriptor.encoded(buffer);
      try {
        if (descriptor.width <= 0 ||
            descriptor.height <= 0 ||
            descriptor.width > 24000 ||
            descriptor.height > 24000) {
          throw LookupFailure.invalid;
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
    return (bytes: bytes, rows: null);
  }

  Future<_Response?> _disk() async {
    final stored = await ResourceCache.read(category, url);
    if (stored == null) return null;
    try {
      final expiry = ByteData.sublistView(stored).getInt64(0);
      if (expiry <= DateTime.now().millisecondsSinceEpoch) {
        throw LookupFailure.invalid;
      }
      final data = await _validate(Uint8List.sublistView(stored, 8));
      if (!stopped && generation == MusicLookup._generation) {
        MusicLookup._remember(url, data, expiry);
      }
      return data;
    } catch (_) {
      debugPrint('Miusicx.lookup host=${uri.host} stage=cache invalid');
      await ResourceCache.remove(category, url);
      return null;
    }
  }

  Future<void> _wait(String host) async {
    if (!api && host != _archive) return;
    final previous = _slots[host] ?? Future<void>.value();
    final next = Completer<void>();
    _slots[host] = next.future;
    await previous;
    if (stopped) {
      next.complete();
      throw LookupFailure.cancelled;
    }
    Timer(
      Duration(
        milliseconds: host == _mb
            ? 1100
            : host == _archive
            ? 350
            : 250,
      ),
      next.complete,
    );
  }

  String stage = 'cache';
  int? status;
  Future<_Response> _run() async {
    final saved = await _disk();
    if (saved != null) return saved;
    if (stopped) throw LookupFailure.cancelled;
    final clock = Stopwatch()..start();
    _started = true;
    final timer = Timer(
      const Duration(seconds: 18),
      () => stop(LookupFailure.timeout),
    );
    try {
      return await Future.any([_read(), _cancel.future]);
    } catch (error) {
      var failure = LookupFailure.from(error);
      if (error is SocketException || failure == LookupFailure.timeout) {
        try {
          const channel = MethodChannel('com.sphereticx.miusicx/song');
          if (await channel
                  .invokeMethod<bool>('online')
                  .timeout(const Duration(seconds: 1)) ==
              false) {
            failure = LookupFailure.offline;
          }
        } on Exception {
          /* Report the original network failure on other platforms. */
        }
      }
      if (failure == LookupFailure.limited && !_backoff.containsKey(uri.host)) {
        _backoff[uri.host] = (
          until: DateTime.now().add(const Duration(seconds: 60)),
          failure: failure,
        );
      }
      if (failure != LookupFailure.cancelled &&
          failure != LookupFailure.missing) {
        final code = error is SocketException ? error.osError?.errorCode : null;
        debugPrint(
          'Miusicx.lookup host=${uri.host} stage=$stage status=$status '
          'type=${error.runtimeType} reason=${failure.name} errno=$code ms=${clock.elapsedMilliseconds}',
        );
      }
      throw failure;
    } finally {
      timer.cancel();
    }
  }

  Future<_Response> _read() async {
    var target = uri;
    var retried = false;
    var ttl = api ? 86400 : 604800;
    for (var i = 0; i < 6 && !stopped; i++) {
      final host = target.host;
      if (target.scheme != 'https' ||
          target.port != 443 ||
          target.userInfo.isNotEmpty ||
          !(api
              ? host == uri.host
              : const {
                      _archive,
                      'archive.org',
                      'upload.wikimedia.org',
                      'thumb.wikimedia.org',
                    }.contains(host) ||
                    host.endsWith('.archive.org'))) {
        throw LookupFailure.invalid;
      }
      stage = 'rate';
      final pause = _backoff[host];
      if (pause != null && pause.until.isAfter(DateTime.now())) {
        throw pause.failure;
      }
      await _wait(host);
      if (stopped) throw LookupFailure.cancelled;
      final latest = _backoff[host];
      if (latest != null && latest.until.isAfter(DateTime.now())) {
        throw latest.failure;
      }
      _backoff.remove(host);
      stage = 'connect';
      final req = request = await MusicLookup._client.getUrl(target);
      if (stopped) {
        req.abort();
        break;
      }
      req.followRedirects = false;
      req.headers.set(
        HttpHeaders.acceptHeader,
        api ? 'application/json' : 'image/*',
      );
      stage = 'http';
      final response = await req.close();
      final code = status = response.statusCode;
      final policy =
          response.headers['cache-control']?.join(',').toLowerCase() ?? '';
      if (policy.contains('no-store') || policy.contains('no-cache')) ttl = 0;
      final maxAge = int.tryParse(
        RegExp(r'(?:^|,)\s*max-age\s*=\s*(\d+)').firstMatch(policy)?[1] ?? '',
      );
      if (maxAge != null) {
        ttl =
            (maxAge - (int.tryParse(response.headers.value('age') ?? '') ?? 0))
                .clamp(0, ttl);
      }
      if (response.isRedirect) {
        target = target.resolve(response.headers.value('location')!);
        if (target.scheme == 'http') {
          target = target.replace(scheme: 'https', port: 443);
        }
        await response.drain<void>();
        continue;
      }
      if (code != 200) {
        final failure = switch (code) {
          429 => LookupFailure.limited,
          503 => LookupFailure.busy,
          408 || 504 => LookupFailure.timeout,
          404 when !api => LookupFailure.missing,
          400 || 422 => LookupFailure.invalid,
          _ => LookupFailure.unavailable,
        };
        if (!retried &&
            (code == 502 || code == 504) &&
            response.headers.value('retry-after') == null) {
          retried = true;
          await response.drain<void>();
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }
        if (code == 429 || code == 503) {
          final value = response.headers.value('retry-after') ?? '';
          var delay = int.tryParse(value);
          if (delay == null && value.isNotEmpty) {
            try {
              delay =
                  HttpDate.parse(value).difference(DateTime.now()).inSeconds +
                  1;
            } on Exception {
              /* default */
            }
          }
          _backoff[host] = (
            until: DateTime.now().add(
              Duration(seconds: (delay ?? 60).clamp(1, 86400)),
            ),
            failure: failure,
          );
        }
        await response.drain<void>();
        throw failure;
      }
      stage = 'body';
      final mime = response.headers.contentType?.mimeType;
      final data = BytesBuilder(copy: false);
      await for (final block in response) {
        if (stopped || data.length + block.length > (api ? 3000000 : 6000000)) {
          throw LookupFailure.invalid;
        }
        data.add(block);
      }
      if (stopped || data.isEmpty || mime == 'text/html') {
        throw LookupFailure.invalid;
      }
      stage = 'validate';
      final validated = await _validate(data.takeBytes());
      if (stopped) throw LookupFailure.cancelled;
      if (ttl > 0 && generation == MusicLookup._generation) {
        final expiry = DateTime.now().millisecondsSinceEpoch + ttl * 1000;
        MusicLookup._remember(url, validated, expiry);
        unawaited(
          ResourceCache.write(category, url, validated.bytes, expires: expiry),
        );
      }
      return validated;
    }
    throw LookupFailure.unavailable;
  }
}
