import 'package:flutter/services.dart';

import '../domain/alphabet.dart';
import '../domain/local_track.dart';
import '../domain/library_activity.dart';
import '../domain/library_scan.dart';

class AndroidMusicLibrary {
  const AndroidMusicLibrary();

  static const _channel = MethodChannel('com.sphereticx.miusicx/music_library');

  Future<bool> albumGrid([bool? value]) async =>
      await _channel.invokeMethod<bool>('albumGrid', value) ?? true;

  Future<LibraryScan> scan({
    LibraryScan? previous,
    LibraryActivity? activity,
  }) async {
    final response = await _channel.invokeMapMethod<String, Object?>(
      'scan',
      previous?.revision == null ? null : {'revision': previous!.revision},
    );
    if (response == null) {
      throw const FormatException('Missing SAF library response');
    }

    final folders = (response['folders'] as List<Object?>)
        .cast<Map<Object?, Object?>>();
    final rows = (response['tracks'] as List<Object?>)
        .cast<Map<Object?, Object?>>();
    final incoming = LibraryScan(
      revision: response['revision'] as int?,
      activity: _activity(response['activity']),
      folders: List.unmodifiable(
        folders.map(
          (row) => MusicFolder(
            uri: Uri.parse(row['uri'] as String),
            name: row['name'] as String,
            status: switch (row['status']) {
              'ready' => FolderStatus.ready,
              'partial' => FolderStatus.partial,
              _ => FolderStatus.unavailable,
            },
          ),
        ),
      ),
      tracks: List.unmodifiable(
        rows.map((row) {
          final milliseconds = row['durationMs'] as int?;
          return LocalTrack(
            id: row['id'] as String,
            uri: Uri.parse(row['uri'] as String),
            title: row['title'] as String?,
            artist: row['artist'] as String?,
            album: row['album'] as String?,
            albumArtist: row['albumArtist'] as String?,
            trackNumber: row['trackNumber'] as int?,
            discNumber: row['discNumber'] as int?,
            genre: row['genre'] as String?,
            root: row['root'] as String?,
            path: (row['path'] as List?)?.cast<String>() ?? const [],
            year: row['year'] as int?,
            modified: row['modified'] as int?,
            size: row['size'] as int?,
            artVersion: row['artVersion'] as String?,
            duration: milliseconds == null || milliseconds < 0
                ? null
                : Duration(milliseconds: milliseconds),
          );
        }),
      ),
    );
    final removed = response['removed'];
    if (previous == null || removed is! List<Object?>) return incoming;
    final removedIds = removed.cast<String>().toSet();
    final ids = {...removedIds, for (final track in incoming.tracks) track.id};
    final sameFolders =
        previous.folders.length == incoming.folders.length &&
        incoming.folders.indexed.every((entry) {
          final a = previous.folders[entry.$1], b = entry.$2;
          return a.uri == b.uri && a.status == b.status && a.name == b.name;
        });
    final current = activity ?? previous.activity;
    final updates = incoming.activity;
    final merged = response['activity'] == null
        ? current
        : LibraryActivity(
            tracks: {...current.tracks, ...updates.tracks}
              ..removeWhere((id, _) => removedIds.contains(id)),
            listened: {...current.listened, ...updates.listened}
              ..removeWhere((id, _) => removedIds.contains(id)),
            favorites: updates.favorites,
          );
    final displaced = <Uri>{};
    final tracks = ids.isEmpty
        ? previous.tracks
        : List<LocalTrack>.unmodifiable(
            mergeOrdered<LocalTrack>(
              previous.tracks.where((track) {
                if (!ids.contains(track.id)) return true;
                displaced.add(track.uri);
                return false;
              }),
              incoming.tracks,
              (track) => (track.title ?? '').toLowerCase(),
            ),
          );
    return LibraryScan(
      revision: incoming.revision,
      delta: (ids: ids, updates: incoming.tracks, displaced: displaced),
      folders: sameFolders ? previous.folders : incoming.folders,
      tracks: tracks,
      activity: merged,
    );
  }

  Future<LibraryActivity> readActivity() async =>
      _activity(await _channel.invokeMapMethod<Object?, Object?>('activity'));

  LibraryActivity _activity(Object? value) {
    if (value is! Map) return const LibraryActivity();
    final tracks = value['tracks'] as Map<Object?, Object?>? ?? const {};
    final favorites = value['favorites'] as List<Object?>? ?? const [];
    return LibraryActivity(
      tracks: {
        for (final entry in tracks.entries)
          if (entry case MapEntry(
            key: final String id,
            value: [final int? added, final int? played, final int plays, ...],
          ))
            id: (added: added, played: played, plays: plays),
      },
      listened: {
        for (final entry in tracks.entries)
          if (entry case MapEntry(
            key: final String id,
            value: [_, _, _, final int ms, ...],
          ))
            id: ms,
      },
      favorites: favorites.whereType<String>().toSet(),
    );
  }

  Future<bool> pickFolder() async =>
      await _channel.invokeMethod<bool>('pickFolder') == true;

  Future<Uint8List?> artwork(
    Uri uri, {
    bool sharp = false,
    int? modified,
    int? size,
  }) async {
    try {
      return await _channel.invokeMethod<Uint8List>('artwork', {
        'uri': uri.toString(),
        if (sharp) 'sharp': true,
        'modified': ?modified,
        'size': ?size,
      });
    } on Exception {
      return null;
    }
  }

  Future<void> removeFolder(Uri uri) =>
      _channel.invokeMethod<void>('removeFolder', {'uri': uri.toString()});
}
