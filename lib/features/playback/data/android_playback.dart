import 'package:flutter/services.dart';

import '../../library/domain/local_track.dart';
import '../domain/playback_state.dart';

class AndroidPlayback {
  const AndroidPlayback();

  static const _commands = MethodChannel('com.sphereticx.miusicx/playback');
  static const _events = EventChannel('com.sphereticx.miusicx/playback_state');

  Future<void> connect() => _commands.invokeMethod<void>('connect');

  Stream<PlaybackState> get states => _events.receiveBroadcastStream().map((
    event,
  ) {
    final data = event as Map<Object?, Object?>;
    return PlaybackState(
      temporary: data['temporary'] == true,
      status: PlaybackStatus.values.byName(data['status'] as String),
      title: data['title'] as String?,
      artist: data['artist'] as String?,
      album: data['album'] as String?,
      year: data['year'] as int?,
      favorite: data['favorite'] == true,
      activityRevision: data['activityRevision'] as int? ?? 0,
      queueRevision: data['queueRevision'] as int? ?? 0,
      trackUri: data['trackUri'] as String?,
      artworkPending: data['artworkPending'] == true,
      artworkAvailable: data['artworkAvailable'] == true,
      originalArtworkAvailable: data['originalArtworkAvailable'] == true,
      hasTrack: data['hasTrack'] as bool,
      index: data['index'] as int,
      count: data['count'] as int,
      canPrevious: data['canPrevious'] == true,
      canNext: data['canNext'] == true,
      repeat: PlaybackRepeat.values.byName(data['repeat'] as String? ?? 'off'),
      shuffled: data['shuffled'] == true,
      sleepMs: data['sleepMs'] as int? ?? 0,
      sleepSongs: data['sleepSongs'] as int? ?? 0,
      sleepFade: data['sleepFade'] as int? ?? 0,
      position: Duration(milliseconds: data['positionMs'] as int),
      duration: Duration(milliseconds: data['durationMs'] as int),
      awaitingFocus: data['awaitingFocus'] == true,
      error: data['error'] as String?,
    );
  });

  Future<String?> recentSleep() =>
      _commands.invokeMethod<String>('recentSleep');
  Future<void> sleep(int minutes, int count, int fade) =>
      _commands.invokeMethod<void>('sleep', {
        'minutes': minutes,
        'count': count,
        'fade': fade,
      });
  Future<void> playQueue(
    List<LocalTrack> tracks,
    int index, {
    bool? shuffled,
  }) => _commands.invokeMethod<void>('playQueue', {
    'index': index,
    'shuffled': ?shuffled,
    'tracks': _encode(tracks),
  });

  static List<Map<String, String?>> _encode(List<LocalTrack> tracks) => [
    for (final track in tracks)
      {
        'uri': track.uri.toString(),
        'title': track.title,
        'artist': track.artist,
        'album': track.album,
        'year': track.year?.toString(),
        'durationMs': track.duration?.inMilliseconds.toString(),
      },
  ];

  Future<void> append(List<LocalTrack> tracks, {bool next = false}) => _commands
      .invokeMethod<void>('append', {'tracks': _encode(tracks), 'next': next});
  Future<void> favorites(List<String> ids, bool enabled) => _commands
      .invokeMethod<void>('favorites', {'ids': ids, 'enabled': enabled});
  Future<bool?> dynamicMode() => _commands.invokeMethod<bool>('dynamicMode');
  Future<void> setDynamic(bool enabled) =>
      _commands.invokeMethod<void>('setDynamic', enabled);
  Future<String?> lastFolder() => _commands.invokeMethod<String>('lastFolder');
  Future<void> rememberFolder(String path) =>
      _commands.invokeMethod<void>('rememberFolder', path);

  Future<void> playQueued(int slot, int queueRevision) =>
      _commands.invokeMethod<void>('playQueued', {
        'slot': slot,
        'queueRevision': queueRevision,
      });

  Future<void> editQueue(
    String action,
    int revision, {
    String? id,
    String? name,
    int? from,
    int? to,
  }) => _commands.invokeMethod<void>('editQueue', {
    'action': action,
    'revision': revision,
    'id': id,
    'name': name,
    'from': from,
    'to': to,
  });

  Future<void> clearQueue() => _commands.invokeMethod<void>('clearQueue');
  Future<void> pause() => _commands.invokeMethod<void>('pause');
  Future<void> resume() => _commands.invokeMethod<void>('resume');
  Future<void> stop() => _commands.invokeMethod<void>('stop');
  Future<void> closeTemporary(String token) =>
      _commands.invokeMethod<void>('closeTemporary', token);
  Future<void> previous() => _commands.invokeMethod<void>('previous');
  Future<void> next() => _commands.invokeMethod<void>('next');
  Future<void> seek(Duration position) => _commands.invokeMethod<void>('seek', {
    'milliseconds': position.inMilliseconds,
  });
  Future<void> cycleRepeat() => _commands.invokeMethod<void>('cycleRepeat');
  Future<void> toggleShuffle() => _commands.invokeMethod<void>('toggleShuffle');
  Future<Uint8List?> artwork(String uri) =>
      _commands.invokeMethod<Uint8List>('artwork', {'uri': uri});

  Future<PlaybackArtwork?> originalArtwork(String uri) async {
    final data = await _commands.invokeMapMethod<String, Object?>(
      'originalArtwork',
      {'uri': uri},
    );
    final bytes = data?['bytes'] as Uint8List?;
    return bytes == null
        ? null
        : PlaybackArtwork(
            bytes,
            (data!['colors'] as List<Object?>).cast<int>(),
          );
  }

  Future<PlaybackQueue> readQueue() async {
    final snapshot = await _commands.invokeMapMethod<String, Object?>('queue');
    final rows = (snapshot?['entries'] as List<Object?>?) ?? const [];
    return (
      names: (snapshot?['names'] as Map?)?.cast<String, String>() ?? const {},
      current: snapshot?['current'] as String? ?? 'main',
      stopAfter: snapshot?['stopAfter'] == true,
      revision: snapshot?['revision'] as int? ?? -1,
      entries: [
        for (final row in rows.whereType<Map<Object?, Object?>>())
          PlaybackQueueItem(
            row['title'] as String?,
            row['artist'] as String?,
            uri: row['uri'] is String
                ? Uri.tryParse(row['uri'] as String)
                : null,
          ),
      ],
    );
  }

  Future<void> favorite(String uri, bool enabled) => _commands
      .invokeMethod<void>('favorite', {'uri': uri, 'enabled': enabled});
}
