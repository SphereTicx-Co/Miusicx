import 'dart:async';

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/services.dart';

class ArtistPortraits {
  const ArtistPortraits();

  static const _channel = MethodChannel(
    'com.sphereticx.miusicx/artist_portraits',
  );

  Future<bool> downloadsEnabled() async =>
      await _channel.invokeMethod<bool>('enabled') ?? false;

  Future<void> setDownloadsEnabled(bool enabled) =>
      _channel.invokeMethod<void>('setEnabled', enabled);

  static final _cache = <String, ArtistPortrait>{};
  static final _pending = <String, Future<ArtistPortrait?>>{};
  static int _epoch = 0;
  static int _bytes = 0;
  static void clear() {
    _epoch++;
    _cache.clear();
    _bytes = 0;
  }

  ArtistPortrait? cached(String name) {
    final key = name.trim().toLowerCase();
    final image = _cache.remove(key);
    if (image != null) _cache[key] = image;
    return image;
  }

  // Keep only one native lookup in flight. Recheck visibility when a slot
  // opens so a fast scroll cannot leave a backlog of obsolete downloads.
  static Future<void> _tail = Future.value();
  static final _waiting = <String, List<bool Function()>>{};

  Future<ArtistPortrait?> portrait(
    String name, {
    required bool Function() visible,
  }) {
    final existing = cached(name);
    if (existing != null) return SynchronousFuture(existing);
    final key = name.trim().toLowerCase();
    (_waiting[key] ??= []).add(visible);
    return _pending.putIfAbsent(key, () async {
      final epoch = _epoch;
      final previous = _tail;
      final done = Completer<void>();
      _tail = done.future;
      try {
        await previous;
        if (epoch != _epoch || !_waiting[key]!.any((check) => check())) {
          return null;
        }
        final portrait = await _read(name);
        if (epoch != _epoch) return null;
        if (portrait != null) {
          _cache[key] = portrait;
          _bytes += portrait.bytes.lengthInBytes;
          while (_bytes > 4 * 1024 * 1024 || _cache.length > 80) {
            _bytes -= _cache.remove(_cache.keys.first)!.bytes.lengthInBytes;
          }
        }
        return portrait;
      } finally {
        _waiting.remove(key);
        _pending.remove(key);
        done.complete();
      }
    });
  }

  Future<ArtistPortrait?> _read(String name) async {
    final result = await _channel.invokeMapMethod<String, Object?>(
      'portrait',
      name,
    );
    if (result == null) return null;
    return ArtistPortrait(
      bytes: result['bytes']! as Uint8List,
      credit: result['credit']! as String,
      license: result['license']! as String,
      source: result['source']! as String,
    );
  }
}

class ArtistPortrait {
  const ArtistPortrait({
    required this.bytes,
    required this.credit,
    required this.license,
    required this.source,
  });

  final Uint8List bytes;
  final String credit;
  final String license;
  final String source;
}
