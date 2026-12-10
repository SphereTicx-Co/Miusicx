import 'dart:convert';

import 'package:flutter/services.dart';

import '../domain/local_playlist.dart';

class AndroidPlaylistStore {
  const AndroidPlaylistStore();

  static const _channel = MethodChannel('com.sphereticx.miusicx/playlists');

  Future<List<LocalPlaylist>> read() async {
    final source = await _channel.invokeMethod<String>('read');
    if (source == null) {
      throw const FormatException('Faltan los datos de las listas');
    }
    final values = jsonDecode(source) as List<Object?>;
    final ids = <int>{};
    return List.unmodifiable(
      values.map((value) {
        final map = value as Map<String, Object?>;
        final id = map['id'] as int;
        final name = map['name'] as String;
        if (!ids.add(id) || name.trim().isEmpty) {
          throw const FormatException('Lista inválida');
        }
        final tracks = (map['tracks'] as List<Object?>).cast<String>().toSet();
        return LocalPlaylist(
          id: id,
          name: name,
          trackIds: List.unmodifiable(tracks),
        );
      }),
    );
  }

  Future<void> write(List<LocalPlaylist> lists) =>
      _channel.invokeMethod<void>('write', {
        'data': jsonEncode([
          for (final list in lists)
            {'id': list.id, 'name': list.name, 'tracks': list.trackIds},
        ]),
      });
}
