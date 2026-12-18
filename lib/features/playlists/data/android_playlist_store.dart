import 'dart:convert';

import 'package:flutter/services.dart';

import '../domain/local_playlist.dart';

class AndroidPlaylistStore {
  const AndroidPlaylistStore();

  static const _channel = MethodChannel('com.sphereticx.miusicx/playlists');

  Future<Map<String, dynamic>?> pick() =>
      _channel.invokeMapMethod<String, dynamic>('import', <String, Object>{});
  Future<bool?> export(String name, String text) =>
      _channel.invokeMethod<bool>('export', {'name': name, 'text': text});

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
        final tracks = (map['tracks'] as List<Object?>).cast<String>();
        return LocalPlaylist(
          id: id,
          name: name,
          favorite: map['favorite'] == true,
          rule: map['rule'] == null
              ? null
              : SmartRule.from(map['rule'] as Map<String, Object?>),
          trackIds: List.unmodifiable(tracks),
        );
      }),
    );
  }

  Future<void> write(List<LocalPlaylist> lists) =>
      _channel.invokeMethod<void>('write', {
        'data': jsonEncode([
          for (final list in lists)
            {
              'id': list.id,
              'name': list.name,
              'tracks': list.rule == null ? list.trackIds : const <String>[],
              'favorite': list.favorite,
              'rule': list.rule?.toJson(),
            },
        ]),
      });
}
