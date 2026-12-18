import 'library_activity.dart';
import '../../albums/domain/music_album.dart';
import 'local_track.dart';

typedef LibraryArtist = ({String name, List<LocalTrack> songs});

class LibraryCatalog {
  LibraryCatalog(this.tracks);

  final List<LocalTrack> tracks;
  late final duplicates = _duplicates();

  List<LocalTrack> _duplicates() {
    final groups = <(int, int, String), List<LocalTrack>>{};
    for (final track in tracks) {
      final size = track.size ?? 0;
      final ms = track.duration?.inMilliseconds ?? 0;
      final artist = track.artist?.trim().toLowerCase() ?? '';
      if (size <= 0 || ms <= 0) continue;
      groups.putIfAbsent((size, ms, artist), () => []).add(track);
    }
    return [
      for (final group in groups.values)
        if (group.length > 1) ...group,
    ];
  }

  late final genres = groupGenres(tracks);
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

class MusicGenre {
  MusicGenre(this.name);
  final String name;
  final songs = <LocalTrack>[];
  late final albums = songs.map(MusicAlbum.keyFor).nonNulls.toSet().length;
}

Map<String, MusicGenre> groupGenres(List<LocalTrack> tracks) {
  final groups = <String, MusicGenre>{};
  final spaces = RegExp(r'\s+');
  final separators = RegExp(r'[;\x00]+');
  const missing = {
    '',
    'unknown',
    '<unknown>',
    'unknown genre',
    'desconocido',
    'sin género',
    'sin genero',
    'género desconocido',
    'n/a',
    'null',
    '(255)',
  };
  for (final song in tracks) {
    final labels = <String, String>{};
    for (final raw in (song.genre ?? '').split(separators)) {
      final label = raw.trim().replaceAll(spaces, ' ');
      final key = label.toLowerCase();
      if (!missing.contains(key)) labels[key] = label;
    }
    if (labels.isEmpty) labels[''] = 'Sin género';
    labels.forEach((key, name) {
      groups.putIfAbsent(key, () => MusicGenre(name)).songs.add(song);
    });
  }
  final keys = groups.keys.toList()..sort();
  return {for (final key in keys) key: groups[key]!};
}

class IndexedFolder {
  IndexedFolder(this.name);
  final String name;
  final children = <String, IndexedFolder>{};
  final songs = <LocalTrack>[];
  final subtree = <LocalTrack>[];
  late final ordered = children.entries.toList()
    ..sort(
      (a, b) =>
          a.value.name.toLowerCase().compareTo(b.value.name.toLowerCase()),
    );

  static IndexedFolder build(
    Map<String, String> roots,
    List<LocalTrack> tracks,
  ) {
    final root = IndexedFolder('Carpetas');
    roots.forEach((id, name) => root.children[id] = IndexedFolder(name));
    for (final track in tracks) {
      var node = root.children[track.root];
      if (node == null) continue;
      root.subtree.add(track);
      node.subtree.add(track);
      for (var i = 0; i + 1 < track.path.length; i += 2) {
        node = node!.children.putIfAbsent(
          track.path[i],
          () => IndexedFolder(track.path[i + 1]),
        );
        node.subtree.add(track);
      }
      node!.songs.add(track);
    }
    return root;
  }
}
