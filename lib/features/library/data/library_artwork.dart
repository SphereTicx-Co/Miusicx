import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:typed_data' show BytesBuilder;

import 'package:flutter/foundation.dart';

import '../../albums/domain/music_album.dart';
import '../domain/local_track.dart';
import 'android_music_library.dart';
import 'resource_cache.dart';

typedef _Stamp = ({int? modified, int? size, int revision, String? art});
typedef _CoverKey = ({Uri uri, _Stamp stamp, bool sharp});

typedef _TileSource = ({Uri uri, _Stamp stamp, AlbumKey? album});

class LibraryArtwork {
  static const _byteLimit = 12 * 1024 * 1024;
  static const _albumByteLimit = 8 * 1024 * 1024;
  static const _parallelLoads = 2;
  final _cache = <_CoverKey, ({Future<Uint8List?> future, int size})>{};
  final _pending = <_CoverKey, Future<Uint8List?>>{};
  final _albums =
      <
        Object,
        ({List<_CoverKey> sources, Future<Uint8List?> future, int size})
      >{};
  final _albumPending =
      <Object, ({List<_CoverKey> sources, Future<Uint8List?> future})>{};
  final _visible =
      Queue<({Future<void> Function() run, void Function() cancel})>();
  final _alternatives =
      Queue<({Future<void> Function() run, void Function() cancel})>();
  final _collages =
      <
        Object,
        ({List<_TileSource> tracks, Future<List<Uint8List>> images, int bytes})
      >{};
  final _pendingCollages = <List<_TileSource>>{};
  Map<Uri, _Stamp> _stamps = {};
  int _revision = 0;
  int _generation = 0;
  int _cacheEpoch = 0;
  int _bytes = 0;
  int _albumBytes = 0;
  int _workers = 0;

  _Stamp _stamp(Uri uri) =>
      _stamps[uri] ??
      (modified: null, size: null, revision: _revision, art: null);

  void updateTracks(List<LocalTrack> tracks, {Set<Uri>? displaced}) {
    _revision++;
    final updated = displaced == null ? <Uri, _Stamp>{} : _stamps;
    if (displaced != null) {
      for (final uri in displaced) {
        updated.remove(uri);
      }
    }
    for (final track in tracks) {
      updated[track.uri] = (
        modified: track.modified,
        size: track.size,
        art: track.artVersion,
        revision: (track.modified ?? 0) > 0 && (track.size ?? -1) >= 0
            ? 0
            : _revision,
      );
    }
    if (displaced == null && mapEquals(_stamps, updated)) return;
    _stamps = updated;
    for (final key in _cache.keys.toList()) {
      if (updated[key.uri] != key.stamp) {
        _bytes -= _cache.remove(key)?.size ?? 0;
      }
    }
  }

  Future<Uint8List?> track(Uri uri, {bool sharp = false}) =>
      _request(uri, sharp: sharp, visible: true);

  Future<Uint8List?> _request(
    Uri uri, {
    required bool sharp,
    required bool visible,
  }) {
    final key = (uri: uri, stamp: _stamp(uri), sharp: sharp);
    if (_cache.containsKey(key)) {
      final cached = _cache.remove(key)!;
      _cache[key] = cached;
      return cached.future;
    }
    return _pending.putIfAbsent(key, () {
      final epoch = _cacheEpoch;
      final result = Completer<Uint8List?>();
      final group = visible ? _visible : _alternatives;
      group.add((
        run: () async {
          Uint8List? image;
          try {
            if (key.stamp == _stamp(uri)) {
              image = await const AndroidMusicLibrary().artwork(
                uri,
                sharp: sharp,
                modified: key.stamp.modified,
                size: key.stamp.size,
              );
            }
          } finally {
            if (identical(_pending[key], result.future)) _pending.remove(key);
            if (epoch == _cacheEpoch && key.stamp == _stamp(uri)) {
              final size = image?.lengthInBytes ?? 0;
              _cache[key] = (future: SynchronousFuture(image), size: size);
              _bytes += size;
              while (_bytes > _byteLimit || _cache.length > 256) {
                _bytes -= _cache.remove(_cache.keys.first)!.size;
              }
            }
            result.complete(
              epoch == _cacheEpoch && key.stamp == _stamp(uri) ? image : null,
            );
          }
        },
        cancel: () {
          _pending.remove(key);
          result.complete(null);
        },
      ));
      if (_workers < _parallelLoads) {
        _workers++;
        scheduleMicrotask(_drain);
      }
      return result.future;
    });
  }

  Future<void> _drain() async {
    while (_visible.isNotEmpty || _alternatives.isNotEmpty) {
      final next = _visible.isNotEmpty ? _visible : _alternatives;
      await next.removeFirst().run();
    }
    _workers--;
  }

  Future<Uint8List?> album(Object key, List<LocalTrack> tracks) {
    final sources = [
      for (final track in tracks)
        (uri: track.uri, stamp: _stamp(track.uri), sharp: true),
    ];
    final cached = _albums.remove(key);
    if (cached != null) {
      if (listEquals(cached.sources, sources)) {
        _albums[key] = cached;
        return cached.future;
      }
      _albumBytes -= cached.size;
    }
    final pending = _albumPending[key];
    if (pending != null && listEquals(pending.sources, sources)) {
      return pending.future;
    }
    final result = _albumCover(sources, _generation).then((image) {
      if (!identical(_albumPending[key]?.sources, sources)) return null;
      _albumPending.remove(key);
      final size = image?.lengthInBytes ?? 0;
      _albums[key] = (
        sources: sources,
        future: SynchronousFuture(image),
        size: size,
      );
      _albumBytes += size;
      while (_albumBytes > _albumByteLimit || _albums.length > 48) {
        _albumBytes -= _albums.remove(_albums.keys.first)!.size;
      }
      return image;
    });
    _albumPending[key] = (sources: sources, future: result);
    return result;
  }

  Future<Uint8List?> _albumCover(
    List<_CoverKey> sources,
    int generation,
  ) async {
    for (final (index, source) in sources.indexed) {
      if (generation != _generation || source.stamp != _stamp(source.uri)) {
        return null;
      }
      final image = await _request(
        source.uri,
        sharp: true,
        visible: index == 0,
      );
      if (image != null) return image;
    }
    return null;
  }

  Future<List<Uint8List>> playlist(int id, Iterable<LocalTrack> tracks) =>
      _tiles(id, tracks, artist: false);

  Future<List<Uint8List>> artist(String name, List<LocalTrack> tracks) =>
      _tiles(name, tracks, artist: true);

  Future<List<Uint8List>> _tiles(
    Object id,
    Iterable<LocalTrack> tracks, {
    required bool artist,
  }) async {
    final generation = _generation;
    await Future<void>.value();
    if (generation != _generation) return const [];
    final sources = [
      for (final track in tracks)
        (
          uri: track.uri,
          stamp: _stamp(track.uri),
          album: artist ? MusicAlbum.keyFor(track) : null,
        ),
    ];
    final cached = _collages.remove(id);
    if (cached != null && listEquals(cached.tracks, sources)) {
      _collages[id] = cached;
      return cached.images;
    }
    _pendingCollages.add(sources);
    // A cached thumbnail may resolve synchronously. Register the job first.
    final images = Future.microtask(() => _storedTiles(id, sources, artist))
        .then((covers) {
          if (identical(_collages[id]?.tracks, sources)) {
            _collages[id] = (
              tracks: sources,
              images: SynchronousFuture(covers),
              bytes: covers.fold(
                0,
                (total, image) => total + image.lengthInBytes,
              ),
            );
            _trimCollages();
          }
          return covers;
        })
        .whenComplete(() => _pendingCollages.remove(sources));
    _collages[id] = (tracks: sources, images: images, bytes: 0);
    _trimCollages();
    return images;
  }

  void _trimCollages() {
    var bytes = _collages.values.fold(0, (total, entry) => total + entry.bytes);
    while (_collages.length > 32 || bytes > _albumByteLimit) {
      bytes -= _collages.remove(_collages.keys.first)!.bytes;
    }
  }

  Future<List<Uint8List>> _storedTiles(
    Object id,
    List<_TileSource> sources,
    bool artist,
  ) async {
    if (sources.isEmpty ||
        sources.any((s) => s.stamp.revision != 0 && s.stamp.art == null)) {
      return _loadTiles(id, sources, artist);
    }
    // Keep the original compressed tile layout so partial grids retain the themed fallback.
    final key = jsonEncode([
      artist,
      for (final s in sources)
        [
          s.uri.toString(),
          s.stamp.modified,
          s.stamp.size,
          s.stamp.art,
          s.album?.artist,
          s.album?.title,
        ],
    ]);
    final stored = await ResourceCache.read('collages', key);
    if (!identical(_collages[id]?.tracks, sources)) return const [];
    if (stored != null) {
      final tiles = <Uint8List>[];
      final data = ByteData.sublistView(stored);
      var offset = 0;
      while (offset + 4 <= stored.length && tiles.length < 4) {
        final n = data.getUint32(offset);
        if (n == 0 || offset + 4 + n > stored.length) break;
        offset += 4;
        tiles.add(Uint8List.sublistView(stored, offset, offset + n));
        offset += n;
      }
      if (offset == stored.length && tiles.isNotEmpty) return tiles;
    }
    final tiles = await _loadTiles(id, sources, artist);
    if (tiles.isNotEmpty && identical(_collages[id]?.tracks, sources)) {
      final buffer = BytesBuilder(copy: false);
      for (final tile in tiles) {
        buffer.add(
          (ByteData(4)..setUint32(0, tile.length)).buffer.asUint8List(),
        );
        buffer.add(tile);
      }
      unawaited(ResourceCache.write('collages', key, buffer.takeBytes()));
    }
    return tiles;
  }

  Future<List<Uint8List>> _loadTiles(
    Object id,
    List<_TileSource> sources,
    bool artist,
  ) async {
    final images = <Uint8List>[];
    final selected = <AlbumKey>{};
    final single =
        artist &&
        sources.map((source) => source.album).nonNulls.toSet().length < 4;
    for (final source in sources) {
      final album = source.album;
      if (artist && (album == null || selected.contains(album))) continue;
      if (source.stamp != _stamp(source.uri)) return const [];
      final image = await _request(
        source.uri,
        sharp: false,
        visible: images.isEmpty,
      );
      if (!identical(_collages[id]?.tracks, sources)) return const [];
      if (image == null ||
          images.any((previous) => listEquals(previous, image))) {
        continue;
      }
      if (album != null) selected.add(album);
      images.add(image);
      if (single || images.length == 4) break;
    }
    if (artist && images.length < 4) return images.take(1).toList();
    return images;
  }

  void discardOffscreenRequests() {
    _generation++;
    _albumPending.clear();
    _collages.removeWhere(
      (_, entry) => _pendingCollages.contains(entry.tracks),
    );
    for (final group in [_visible, _alternatives]) {
      while (group.isNotEmpty) {
        group.removeFirst().cancel();
      }
    }
  }

  void clear({bool preserveTracks = false}) {
    discardOffscreenRequests();
    _cacheEpoch++;
    _pending.clear();
    _revision++;
    if (!preserveTracks) _stamps = {};
    _cache.clear();
    _albums.clear();
    _collages.clear();
    _bytes = 0;
    _albumBytes = 0;
  }
}
