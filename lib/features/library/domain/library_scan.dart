import 'local_track.dart';
import 'library_activity.dart';

enum FolderStatus { ready, partial, unavailable }

class MusicFolder {
  const MusicFolder({
    required this.uri,
    required this.name,
    required this.status,
  });

  final Uri uri;
  final String name;
  final FolderStatus status;
}

class LibraryScan {
  const LibraryScan({
    required this.folders,
    required this.tracks,
    this.revision,
    this.delta,
    this.activity = const LibraryActivity(),
  });

  final List<MusicFolder> folders;
  final List<LocalTrack> tracks;
  final LibraryActivity activity;
  final int? revision;
  // Null means a complete snapshot. Otherwise includes removed IDs as well.
  final ({Set<String> ids, List<LocalTrack> updates, Set<Uri> displaced})?
  delta;
}
