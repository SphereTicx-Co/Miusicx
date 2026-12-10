import 'library_activity.dart';
import 'local_track.dart';

typedef LibraryArtist = ({String name, List<LocalTrack> songs});

class LibraryCatalog {
  LibraryCatalog(this.tracks);

  final List<LocalTrack> tracks;
  late final artists = _groupArtists();
  LibraryCollections? _collections;

  LibraryCollections collections(LibraryActivity activity) {
    final previous = _collections;
    if (previous != null && identical(previous.activity, activity)) {
      return previous;
    }
    return _collections = LibraryCollections(tracks, activity);
  }

  List<LibraryArtist> _groupArtists() {
    final groups = <String, LibraryArtist>{};
    for (final track in tracks) {
      final tag = track.artist?.trim();
      final display =
          tag == null || tag.isEmpty || tag.toLowerCase() == '<unknown>'
          ? 'Artista desconocido'
          : tag;
      groups
          .putIfAbsent(display.toLowerCase(), () => (name: display, songs: []))
          .songs
          .add(track);
    }
    final keys = groups.keys.toList()..sort();
    return [for (final key in keys) groups[key]!];
  }
}

class LibraryCollections {
  LibraryCollections(this._tracks, this.activity);

  final List<LocalTrack> _tracks;
  final LibraryActivity activity;
  late final added = activity.recentlyAdded(_tracks);
  late final recent = activity.recentlyPlayed(_tracks);
  late final popular = activity.mostPlayed(_tracks);
  late final favorites = [
    for (final track in _tracks)
      if (activity.favorites.contains(track.id)) track,
  ];
}
