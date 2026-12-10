import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';

import '../domain/local_track.dart';
import 'android_music_library.dart';

typedef _Stamp = ({int? modified, int? size, int revision});
typedef _CoverKey = ({Uri uri, _Stamp stamp, bool sharp});

class LibraryArtwork {
  static const _byteLimit = 12 * 1024 * 1024;
  static const _albumByteLimit = 8 * 1024 * 1024;
  static const _parallelLoads = 2;
  final _cache = <_CoverKey, ({Future<Uint8List?> future, int size})>{};
  final _pending = <_CoverKey, Future<Uint8List?>>{};
  final _albums = <Object, ({Future<Uint8List?> future, int size})>{};
  final _albumPending = <Object, Future<Uint8List?>>{};
  final _visible =
      Queue<({Future<void> Function() run, void Function() cancel})>();
  final _alternatives =
      Queue<({Future<void> Function() run, void Function() cancel})>();
  Map<Uri, _Stamp> _stamps = {};
  int _revision = 0;
  int _generation = 0;
  int _bytes = 0;
  int _albumBytes = 0;
  int _workers = 0;

  _Stamp _stamp(Uri uri) =>
      _stamps[uri] ?? (modified: null, size: null, revision: _revision);

  void updateTracks(List<LocalTrack> tracks) {
    _revision++;
    final updated = {
      for (final track in tracks)
        track.uri: (
          modified: track.modified,
          size: track.size,
          revision: (track.modified ?? 0) > 0 && (track.size ?? -1) >= 0
              ? 0
              : _revision,
        ),
    };
    if (mapEquals(_stamps, updated)) return;
    _stamps = updated;
    for (final key in _cache.keys.toList()) {
      if (updated[key.uri] != key.stamp) {
        _bytes -= _cache.remove(key)?.size ?? 0;
      }
    }
    _generation++;
    _albums.clear();
    _albumPending.clear();
    _albumBytes = 0;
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
              );
            }
          } finally {
            _pending.remove(key);
            if (key.stamp == _stamp(uri)) {
              final size = image?.lengthInBytes ?? 0;
              _cache[key] = (future: result.future, size: size);
              _bytes += size;
              while (_bytes > _byteLimit || _cache.length > 256) {
                _bytes -= _cache.remove(_cache.keys.first)!.size;
              }
            }
            result.complete(key.stamp == _stamp(uri) ? image : null);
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
    final previous = _albums.remove(key);
    if (previous != null) {
      _albums[key] = previous;
      return previous.future;
    }
    return _albumPending.putIfAbsent(key, () {
      final generation = _generation;
      late final Future<Uint8List?> result;
      result = _albumCover(tracks, generation).then((image) {
        if (generation != _generation) return null;
        _albumPending.remove(key);
        final size = image?.lengthInBytes ?? 0;
        _albums[key] = (future: result, size: size);
        _albumBytes += size;
        while (_albumBytes > _albumByteLimit || _albums.length > 48) {
          _albumBytes -= _albums.remove(_albums.keys.first)!.size;
        }
        return image;
      });
      return result;
    });
  }

  Future<Uint8List?> _albumCover(
    List<LocalTrack> tracks,
    int generation,
  ) async {
    for (final (index, track) in tracks.indexed) {
      if (generation != _generation) return null;
      final image = await _request(track.uri, sharp: true, visible: index == 0);
      if (image != null) return image;
    }
    return null;
  }

  void discardOffscreenRequests() {
    _generation++;
    _albumPending.clear();
    for (final group in [_visible, _alternatives]) {
      while (group.isNotEmpty) {
        group.removeFirst().cancel();
      }
    }
  }

  void clear() {
    discardOffscreenRequests();
    _revision++;
    _stamps = {};
    _cache.clear();
    _albums.clear();
    _bytes = 0;
    _albumBytes = 0;
  }
}
