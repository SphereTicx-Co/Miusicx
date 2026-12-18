import 'dart:convert';

import '../../library/domain/local_track.dart';

typedef AlbumKey = ({String title, String artist});

class MusicAlbum {
  const MusicAlbum(this.key, this.title, this.artist, this.tracks);

  final AlbumKey key;
  final String title;
  final String? artist;
  final List<LocalTrack> tracks;

  static String favoriteId(AlbumKey key) =>
      'album:${jsonEncode([key.title, key.artist])}';

  static AlbumKey? keyFor(LocalTrack track) {
    final title = track.album?.trim();
    if (title == null || title.isEmpty || title == '<unknown>') return null;
    return (
      title: title.toLowerCase(),
      artist: (_artist(track) ?? '').toLowerCase(),
    );
  }

  static List<MusicAlbum> group(List<LocalTrack> tracks) {
    final groups = <AlbumKey, List<LocalTrack>>{};
    for (final track in tracks) {
      final key = keyFor(track);
      if (key != null) (groups[key] ??= []).add(track);
    }
    return [
      for (final entry in groups.entries) _fromGroup(entry.key, entry.value),
    ];
  }

  static MusicAlbum? find(AlbumKey key, List<LocalTrack> tracks) {
    final group = tracks.where((track) => keyFor(track) == key).toList();
    return group.isEmpty ? null : _fromGroup(key, group);
  }

  static MusicAlbum _fromGroup(AlbumKey key, List<LocalTrack> tracks) {
    final first = tracks.first;
    tracks.sort(_byTrackNumber);
    return MusicAlbum(
      key,
      first.album!.trim(),
      _artist(first),
      List.unmodifiable(tracks),
    );
  }

  static String? _artist(LocalTrack track) {
    for (final value in [track.albumArtist, track.artist]) {
      final artist = value?.trim();
      if (artist != null && artist.isNotEmpty && artist != '<unknown>') {
        return artist;
      }
    }
    return null;
  }

  static int _byTrackNumber(LocalTrack a, LocalTrack b) {
    final disc = (a.discNumber ?? 1).compareTo(b.discNumber ?? 1);
    if (disc != 0) return disc;
    final position = (a.trackNumber ?? 99999).compareTo(b.trackNumber ?? 99999);
    if (position != 0) return position;
    final title = (a.title ?? '').toLowerCase().compareTo(
      (b.title ?? '').toLowerCase(),
    );
    return title == 0 ? a.id.compareTo(b.id) : title;
  }
}
