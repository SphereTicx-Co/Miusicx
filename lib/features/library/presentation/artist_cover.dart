import 'package:material_ui/material_ui.dart';

import '../../playlists/presentation/playlist_cover.dart';

import '../data/library_artwork.dart';
import '../domain/library_catalog.dart';

class ArtistCover extends StatelessWidget {
  const ArtistCover({
    super.key,
    required this.artist,
    this.size = 46,
    required this.artwork,
  });

  final LibraryArtist artist;
  final LibraryArtwork artwork;
  final double size;
  @override
  Widget build(BuildContext context) => PlaylistCover(
    key: ValueKey(artist.name),
    artwork: artwork.artist(artist.name, artist.songs),
    size: size,
    radius: size / 2,
  );
}
