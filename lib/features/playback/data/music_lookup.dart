import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show ImmutableBuffer, ImageDescriptor;

import 'package:flutter/foundation.dart' show compute, debugPrint, kDebugMode;
import 'package:flutter/services.dart' show MethodChannel;

import '../../library/data/resource_cache.dart';
import 'lookup_results.dart';

export 'lookup_results.dart'
    show
        LookupFailure,
        LookupRows,
        MusicQuery,
        SearchKind,
        searchTerm,
        squareCover;

typedef _Response = ({Uint8List bytes, LookupRows? rows, String? size});
const _mb = 'musicbrainz.org';
const _wiki = 'www.wikidata.org';
const _archive = 'coverartarchive.org';

class MusicLookup {
  static const _settings = MethodChannel('com.sphereticx.miusicx/song');
  static Future<bool> offline() async =>
      await _settings.invokeMethod<bool>('offline') ?? true;
  static Future<void> setOffline(bool value) async {
    if (value) {
      for (final job in _jobs.values.toList()) {
        job.stop(LookupFailure.disabled);
      }
    }
    await _settings.invokeMethod<bool>('setOffline', value);
  }

  late final providers = <SearchKind, SearchProvider>{
    SearchKind.metadata: _recordings,
    SearchKind.artwork: _recordings,
    SearchKind.lyrics: (q) => _lrc(q, metadata: false),
  };

  Future<LookupRows> lookup(MusicQuery query) async {
    query.validate();
    primaryFailure = null;
    if (_closed) throw LookupFailure.cancelled;
    final provider = providers[query.kind];
    if (provider == null) return [];
    final rows = (await provider(query)).toList();
    if (_closed) throw LookupFailure.cancelled;
    // Only for injected legacy providers. There is no built-in network source for this kind.
    if (query.kind == SearchKind.commons) {
      final terms = musicKey(query.text)
          .split(' ')
          .where((v) => v.length > 2)
          .toSet();
      rows.removeWhere((r) {
        final name = musicKey(r['title'] ?? '');
        return !squareCover(r['dimensions']) ||
            RegExp(
              r'\b(logo|banner|poster|portrait|wallpaper|flag|icon|concert|tour|logotipo|concierto)\b',
            ).hasMatch(name) ||
            terms.isEmpty ||
            !name.split(' ').toSet().containsAll(terms);
      });
      int width(Map<String, String> r) =>
          int.parse(r['dimensions']!.split(' ').first);
      rows.sort((a, b) => width(b).compareTo(width(a)));
    }
    return query.rank(rows);
  }

  Future<LookupRows> _lrc(MusicQuery q, {required bool metadata}) async {
    source = 'LRCLIB';
    final seen = <Uri>{};
    for (final terms in q.attempts) {
      if (terms.title.isEmpty) continue;
      final uri = Uri.https(
        'lrclib.net',
        metadata ? '/api/v2/search' : '/api/search',
        {
          'track_name': terms.title,
          if (terms.artist.isNotEmpty) 'artist_name': terms.artist,
          if (terms.album.isNotEmpty) 'album_name': terms.album,
        },
      );
      if (!seen.add(uri)) continue;
      final rows = (await _query(uri)).where(q.plausible).toList();
      if (rows.isNotEmpty) return rows;
    }
    return [];
  }

  Future<LookupRows> _recordings(MusicQuery q) async {
    final art = q.kind == SearchKind.artwork;
    Future<LookupRows> attempt(
      String name,
      Future<LookupRows> Function() run,
    ) async {
      if (_closed) throw LookupFailure.cancelled;
      source = name;
      try {
        return await run();
      } on LookupFailure catch (e) {
        if (_closed || e == LookupFailure.cancelled) rethrow;
        primaryFailure ??= e;
        return [];
      }
    }

    if (art) {
      final found = <Map<String, String>>[];
      var trackHits = 0;
      for (final uri in q.recordings) {
        final rows = await attempt(
          'MusicBrainz · Cover Art Archive',
          () => _query(uri, artwork: true),
        );
        final identifier = RegExp(r'^(rid|isrc):')
            .hasMatch(uri.queryParameters['query']!);
        final matches = rows
            .map(releaseCover)
            .where((r) => r['image'] != null && (identifier || q.plausible(r)))
            .toList();
        found.addAll(matches);
        if (uri.path.endsWith('/recording') && matches.isNotEmpty) {
          trackHits++;
          if ((!identifier &&
                  !uri.queryParameters['query']!.contains(' AND dur:')) ||
              trackHits >= 2) {
            break;
          }
        }
        if (primaryFailure != null) break;
      }
      if (found.isEmpty && primaryFailure != null) throw primaryFailure!;
      return found;
    }

    final matches = await attempt('MusicBrainz', () async {
      for (final uri in q.recordings) {
        final rows = await _query(uri, artwork: art);
        final identifier = RegExp(r'^(rid|isrc):')
            .hasMatch(uri.queryParameters['query']!);
        final usable = rows.where((r) => identifier || q.plausible(r)).toList();
        if (usable.isNotEmpty) return usable;
      }
      return <Map<String, String>>[];
    });
    if (matches.isNotEmpty) return matches;
    if (q.title.isNotEmpty) {
      final backup = await attempt('LRCLIB', () => _lrc(q, metadata: true));
      if (backup.isNotEmpty) return backup;
    }
    final term = searchTerm(q.title);
    final wiki = await attempt(
      'Wikidata',
      () => _wikidata(term.isEmpty ? q.text : term, q.artist),
    );
    final relevant = wiki.where(q.plausible).toList();
    if (relevant.isNotEmpty) return relevant;
    if (primaryFailure case final failure?) throw failure;
    return [];
  }

  static final _client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 7)
    ..maxConnectionsPerHost = 3
    ..userAgent = 'Miusicx/0.5.0 (https://github.com/SphereTicx/Miusicx)';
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
        _jobs.remove(job.key);
        job.stop();
      }
    }
  }

  Future<_Response> _get(
    String url, {
    bool artwork = false,
    bool probe = false,
  }) async {
    final key = probe ? 'bounds:$url' : url;
    if (_closed) throw LookupFailure.cancelled;
    final hit = _cache.remove(key);
    if (hit != null) {
      if (hit.expires > DateTime.now().millisecondsSinceEpoch) {
        _cache[key] = hit;
        return hit.data;
      }
      _bytes -= hit.data.bytes.length;
    }
    final job = _jobs.putIfAbsent(
      key,
      () => _Download(url, artwork, key, probe),
    );
    job.users.add(this);
    try {
      final data = await job.result;
      if (_closed) throw LookupFailure.cancelled;
      return data;
    } finally {
      job.users.remove(this);
    }
  }

  Future<Map<String, String>> details(Map<String, String> row) async {
    final id = row['mbid'];
    if (id == null) return row;
    try {
      final data = await _query(
        Uri.https(_mb, '/ws/2/recording/$id', {
          'inc': 'genres isrcs work-rels work-level-rels artist-rels',
          'fmt': 'json',
        }),
      );
      return {...row, if (data.isNotEmpty) ...data.first};
    } on LookupFailure catch (e) {
      if (e == LookupFailure.cancelled) rethrow;
      return row;
    }
  }

  static Future<void> googleImages(String terms) async {
    if (await offline()) throw LookupFailure.disabled;
    final query = publicTerm(terms);
    if (query.isEmpty) {
      throw const FormatException('Escribe el artista, el título o el álbum.');
    }
    await _settings.invokeMethod<void>('googleImages', {'query': query});
  }

  Future<void> dimensions(Map<String, String> row) async {
    final url = row['image']!.replaceFirst('front-250', 'front');
    final data = await _get(url, probe: true);
    if (data.size != null) row['dimensions'] = data.size!;
  }

  Future<Uint8List> cover(Map<String, String> row) async {
    final url = row['image']!;
    for (final suffix in ['front', 'front-1200', 'front-500']) {
      try {
        final data = await _get(url.replaceFirst('front-250', suffix));
        row['dimensions'] = data.size!;
        return data.bytes;
      } on LookupFailure catch (e) {
        if (suffix == 'front-500' ||
            !const {
              LookupFailure.invalid,
              LookupFailure.missing,
              LookupFailure.contentType,
              LookupFailure.httpError,
              LookupFailure.timeout,
            }.contains(e)) {
          rethrow;
        }
      }
    }
    throw LookupFailure.missing;
  }

  Future<Uint8List> thumbnail(Map<String, String> row) async {
    final url = row['image']!;
    late final _Response data;
    try {
      data = await _get(url);
    } on LookupFailure catch (e) {
      if (e != LookupFailure.missing || !url.endsWith('front-250')) rethrow;
      data = await _get(url.replaceFirst('front-250', 'front-500'));
    }
    if (data.size != null) {
      row['previewSize'] = data.size!;
    }
    return data.bytes;
  }

  Future<Uint8List> fetch(String url) async => (await _get(url)).bytes;
  Future<LookupRows> _query(Uri uri, {bool artwork = false}) async =>
      (await _get(uri.toString(), artwork: artwork)).rows!;

  static void _remember(String url, _Response data, int expires) {
    if (data.bytes.length > 12000000) return;
    _bytes -= _cache.remove(url)?.data.bytes.length ?? 0;
    _cache[url] = (data: data, expires: expires);
    _bytes += data.bytes.length;
    while (_cache.length > 64 || _bytes > 12000000) {
      _bytes -= _cache.remove(_cache.keys.first)!.data.bytes.length;
    }
  }

  // Batch entity and credit resolution. No requests per search result.
  Future<LookupRows> _wikidata(String text, String artistHint) async {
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
    final relevant = items.where((e) => e.containsKey('song')).toList();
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
        'provider': 'Wikidata',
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
  _Download(this.url, this.artwork, this.key, this.probe);
  final String key;
  final bool probe;
  final bool artwork;
  final generation = MusicLookup._generation;
  final String url;
  final users = <MusicLookup>{};
  static final _slots = <String, Future<void>>{};
  static final _backoff = <String, ({DateTime until, LookupFailure failure})>{};
  late final Future<_Response> result = _run().whenComplete(() {
    if (identical(MusicLookup._jobs[key], this)) MusicLookup._jobs.remove(key);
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
  late final androidCover =
      Platform.isAndroid &&
      (uri.host == _archive || (artwork && uri.host == _mb));
  late final api = const {_mb, _wiki, 'lrclib.net'}.contains(uri.host);
  late final category = api ? 'queries' : 'images';

  Future<_Response> _validate(Uint8List bytes) async {
    if (probe) {
      final size = await MusicLookup._settings.invokeMethod<String>(
        'coverSize',
        {'uri': url, 'bytes': bytes},
      );
      if (size == null) throw LookupFailure.invalid;
      return (bytes: bytes, rows: null, size: size);
    }
    if (api) {
      final rows =
          await compute(parseLookup, (
            uri.host,
            uri.host == 'lrclib.net'
                ? uri.path
                : uri.queryParameters['action'] ?? '',
            uri.queryParameters['props'] ?? '',
            bytes,
          )).onError((Object error, StackTrace stack) {
            if (androidCover &&
                (error is FormatException || error is TypeError)) {
              throw LookupFailure.json;
            }
            Error.throwWithStackTrace(error, stack);
          });
      return (bytes: bytes, rows: rows, size: null);
    }
    late final String size;
    final buffer = await ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ImageDescriptor.encoded(buffer);
      try {
        size = '${descriptor.width} × ${descriptor.height}';
        if (descriptor.width < 96 ||
            descriptor.height < 96 ||
            descriptor.width > 24000 ||
            descriptor.height > 24000 ||
            descriptor.width > descriptor.height * 8 ||
            descriptor.height > descriptor.width * 8) {
          throw LookupFailure.invalid;
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
    return (bytes: bytes, rows: null, size: size);
  }

  Future<_Response?> _disk() async {
    final stored = await ResourceCache.read(category, key);
    if (stored == null) return null;
    try {
      final expiry = ByteData.sublistView(stored).getInt64(0);
      if (expiry <= DateTime.now().millisecondsSinceEpoch) {
        throw LookupFailure.invalid;
      }
      final data = await _validate(Uint8List.sublistView(stored, 8));
      if (!stopped && generation == MusicLookup._generation) {
        MusicLookup._remember(key, data, expiry);
      }
      return data;
    } catch (_) {
      if (kDebugMode) {
        debugPrint('Miusicx.lookup host=${uri.host} stage=cache invalid');
      }
      await ResourceCache.remove(category, key);
      return null;
    }
  }

  Future<void> _wait(String host) async {
    if (!api && host != _archive && host != _mb) return;
    final previous = _slots[host] ?? Future<void>.value();
    final next = Completer<void>();
    _slots[host] = next.future;
    await previous;
    final block = _backoff[host];
    if (stopped || (block != null && block.until.isAfter(DateTime.now()))) {
      next.complete();
      request?.abort();
      if (stopped) throw LookupFailure.cancelled;
      throw block!.failure;
    }
    _backoff.remove(host);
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
  late String activeHost = uri.host;
  int? status;
  Future<_Response> _run() async {
    final saved = await _disk();
    if (saved != null) return saved;
    if (stopped) throw LookupFailure.cancelled;
    final clock = kDebugMode ? (Stopwatch()..start()) : null;
    _started = true;
    final timer = Timer(
      const Duration(seconds: 18),
      () => stop(LookupFailure.timeout),
    );
    try {
      return await Future.any([_read(), _cancel.future]);
    } catch (error) {
      var failure = LookupFailure.from(error);
      if (androidCover &&
          error is SocketException &&
          failure == LookupFailure.unavailable) {
        failure = LookupFailure.connection;
      }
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
      if (kDebugMode &&
          failure != LookupFailure.cancelled &&
          failure != LookupFailure.missing) {
        final code = error is SocketException ? error.osError?.errorCode : null;
        debugPrint(
          'Miusicx.lookup host=$activeHost stage=$stage status=$status '
          'type=${error.runtimeType} reason=${failure.name} errno=$code ms=${clock!.elapsedMilliseconds}',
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
    var busyRetries = 0;
    var ttl = api ? 86400 : 604800;
    for (var i = 0; i < 6 && !stopped; i++) {
      final host = target.host;
      activeHost = host;
      status = null;
      if (target.scheme != 'https' ||
          target.port != 443 ||
          target.userInfo.isNotEmpty ||
          !(api
              ? host == uri.host
              : const {_archive, 'archive.org'}.contains(host) ||
                    host.endsWith('.archive.org'))) {
        throw LookupFailure.invalid;
      }
      if (await MusicLookup.offline()) throw LookupFailure.disabled;
      stage = 'rate';
      final pause = _backoff[host];
      if (pause != null && pause.until.isAfter(DateTime.now())) {
        throw pause.failure;
      }
      final throttleAtSend = host == _mb || host == _archive;
      if (!throttleAtSend) await _wait(host);
      if (stopped) throw LookupFailure.cancelled;
      if (await MusicLookup.offline()) throw LookupFailure.disabled;
      stage = 'connect';
      late final HttpClientRequest req;
      try {
        req = request = await MusicLookup._client.getUrl(target);
      } on HandshakeException catch (e) {
        final reason = e.toString().toLowerCase();
        final category = reason.contains('certificate')
            ? 'certificate'
            : reason.contains('terminated') ||
                  reason.contains('reset') ||
                  reason.contains('eof')
            ? 'closed'
            : 'handshake';
        if (kDebugMode) {
          debugPrint(
            'Miusicx.lookup host=$host tls=$category errno=${e.osError?.errorCode}',
          );
        }
        // Only retry an interrupted handshake, never a certificate error.
        if (category != 'closed' || retried || stopped) rethrow;
        retried = true;
        await Future<void>.delayed(const Duration(milliseconds: 1150));
        continue;
      }
      // Space actual sends even if concurrent TLS handshakes finish together.
      if (throttleAtSend) {
        stage = 'rate';
        await _wait(host);
      }
      if (stopped) {
        req.abort();
        break;
      }
      req.followRedirects = false;
      if (probe) req.headers.set(HttpHeaders.rangeHeader, 'bytes=0-65535');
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
        await response.listen(null).cancel();
        final location = response.headers.value('location');
        if (location == null || location.isEmpty) throw LookupFailure.invalid;
        target = target.resolve(location);
        if (target.scheme == 'http') {
          target = target.replace(scheme: 'https', port: 443);
        }
        continue;
      }
      if (code != 200 && !(probe && code == 206)) {
        final failure = LookupFailure.http(
          code,
          api: api,
          artwork: androidCover,
        );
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
          // MusicBrainz can shed searches with a short Retry-After.
          if (androidCover &&
              host == uri.host &&
              code == 503 &&
              delay != null &&
              delay >= 1 &&
              delay <= 3 &&
              busyRetries < 2) {
            await response.drain<void>();
            busyRetries++;
            await Future<void>.delayed(
              Duration(seconds: delay + busyRetries - 1),
            );
            i--; // Keep the redirect budget intact.
            continue;
          }
        }
        await response.drain<void>();
        throw failure;
      }
      stage = 'body';
      final mime = response.headers.contentType?.mimeType;
      if (!api && !probe && response.contentLength > 16000000) {
        await response.listen(null).cancel();
        throw LookupFailure.invalid;
      }
      if (androidCover &&
          (api
              ? mime != 'application/json'
              : mime == null || !mime.startsWith('image/'))) {
        await response.listen(null).cancel();
        throw LookupFailure.contentType;
      }
      final data = BytesBuilder(copy: false);
      await for (final block in response) {
        if (probe && data.length + block.length >= 65536) {
          data.add(block.sublist(0, 65536 - data.length));
          break;
        }
        if (stopped ||
            data.length + block.length > (api ? 3000000 : 16000000)) {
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
      if ((uri.host != 'lrclib.net' || uri.path == '/api/v2/search') &&
          ttl > 0 &&
          generation == MusicLookup._generation) {
        final expiry = DateTime.now().millisecondsSinceEpoch + ttl * 1000;
        MusicLookup._remember(key, validated, expiry);
        unawaited(
          ResourceCache.write(category, key, validated.bytes, expires: expiry),
        );
      }
      return validated;
    }
    throw LookupFailure.unavailable;
  }
}
