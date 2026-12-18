import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../../albums/domain/music_album.dart';
import '../../playback/presentation/playback_controller.dart';

import '../domain/library_activity.dart';
import '../domain/library_catalog.dart';
import '../domain/local_track.dart';
import 'artist_cover.dart';
import 'collection_widgets.dart';
import 'indexed_collection.dart';
import '../domain/alphabet.dart';

enum _ArtistSort {
  all('Todos'),
  popular('Más escuchados'),
  added('Añadidos recientemente');

  const _ArtistSort(this.label);
  final String label;
}

class ArtistsScreen extends StatefulWidget {
  const ArtistsScreen({
    super.key,
    required this.catalog,
    required this.activity,
    required this.playback,
    required this.dock,
    required this.onSearch,
    required this.onSettings,
    required this.onArtist,
  });

  final LibraryCatalog catalog;
  final ValueNotifier<LibraryActivity> activity;
  final PlaybackController playback;
  final Widget dock;
  final VoidCallback onSearch;
  final VoidCallback onSettings;
  final ValueChanged<LibraryArtist> onArtist;

  @override
  State<ArtistsScreen> createState() => _ArtistsScreenState();
}

class _ArtistsScreenState extends State<ArtistsScreen> {
  var _sort = _ArtistSort.all;
  final _scroll = ScrollController();
  late final _alphabetic = alphabetical(widget.catalog.artists, (a) => a.name);
  late final _sections = sectionsOf(
    _alphabetic.map((a) => alphabetKey(a.name)),
  );
  late final _albums = {
    for (final artist in widget.catalog.artists)
      artist.name: artist.songs.map(MusicAlbum.keyFor).nonNulls.toSet().length,
  };

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  List<LibraryArtist> _ordered(LibraryActivity activity) {
    if (_sort == _ArtistSort.all) {
      return _alphabetic;
    }
    final ranked =
        [
          for (final (index, entry) in _alphabetic.indexed)
            (index: index, artist: entry, score: _score(entry, activity)),
        ]..sort((a, b) {
          final score = b.score.compareTo(a.score);
          return score == 0 ? a.index.compareTo(b.index) : score;
        });
    return [for (final entry in ranked) entry.artist];
  }

  int _score(LibraryArtist artist, LibraryActivity activity) {
    var score = 0;
    for (final track in artist.songs) {
      final entry = activity.tracks[track.id];
      if (entry == null) continue;
      if (_sort == _ArtistSort.popular) {
        score += entry.plays;
      } else if ((entry.added ?? 0) > score) {
        score = entry.added!;
      }
    }
    return score;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: widget.activity,
    builder: (context, activity, _) {
      final artists = _ordered(activity);
      final byName = _sort == _ArtistSort.all;
      final extent = MediaQuery.textScalerOf(context).scale(15) * 3 + 30;
      return Scaffold(
        appBar: AppBar(
          title: const InfernoWordmark(),
          actions: [
            IconButton(
              tooltip: 'Buscar música',
              onPressed: widget.onSearch,
              icon: const Icon(LucideIcons.search, size: 21),
            ),
            IconButton(
              tooltip: 'Ajustes',
              onPressed: widget.onSettings,
              icon: const Icon(LucideIcons.settings, size: 21),
            ),
          ],
        ),
        bottomNavigationBar: widget.dock,
        body: SafeArea(
          child: InfernoWidth(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CollectionHeader(
                  title: 'Artistas',
                  subtitle:
                      '${artists.length == 1 ? '1 artista' : '${artists.length} artistas'} · ${songCount(widget.catalog.tracks.length)}',
                ),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: Inferno.gutter,
                  ),
                  child: Row(
                    spacing: 8,
                    children: [
                      for (final sort in _ArtistSort.values)
                        ChoiceChip(
                          label: Text(sort.label),
                          selected: sort == _sort,
                          onSelected: (_) {
                            if (_scroll.hasClients) _scroll.jumpTo(0);
                            setState(() => _sort = sort);
                          },
                        ),
                    ],
                  ),
                ),
                if (artists.isNotEmpty)
                  const CollectionSection(title: 'Lista de artistas'),
                Expanded(
                  child: artists.isEmpty
                      ? const Center(
                          child: Text('Aún no hay artistas en la biblioteca.'),
                        )
                      : IndexedCollection(
                          controller: _scroll,
                          sections: byName ? _sections : const [],
                          itemExtent: extent,
                          itemCount: artists.length,
                          itemBuilder: (context, index) {
                            final artist = artists[index];
                            return ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: Inferno.gutter,
                              ),
                              leading: ArtistCover(
                                key: ValueKey(artist.name),
                                artist: artist,
                                artwork: widget.playback.libraryArtwork,
                              ),
                              title: Text(
                                artist.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              subtitle: Text(
                                '${songCount(artist.songs.length)} · ${albumCount(_albums[artist.name]!)}',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              trailing: const Icon(
                                LucideIcons.chevronRight,
                                size: 18,
                              ),
                              onTap: () => widget.onArtist(artist),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class ArtistDetail extends StatefulWidget {
  const ArtistDetail({
    super.key,
    required this.artist,
    required this.activity,
    required this.playback,
    required this.dock,
    required this.onSearch,
    required this.onAlbum,
  });

  final LibraryArtist artist;
  final ValueNotifier<LibraryActivity> activity;
  final PlaybackController playback;
  final Widget dock;
  final VoidCallback onSearch;
  final ValueChanged<MusicAlbum> onAlbum;

  @override
  State<ArtistDetail> createState() => _ArtistDetailState();
}

class _ArtistDetailState extends State<ArtistDetail> {
  late final _albums = MusicAlbum.group(widget.artist.songs);
  late final _duration = collectionDuration(widget.artist.songs);

  @override
  Widget build(BuildContext context) {
    final artist = widget.artist;
    final tracks = artist.songs;
    final artwork = widget.playback.libraryArtwork;
    return Scaffold(
      appBar: AppBar(
        actions: [
          CollectionFavorite(
            id: 'artist:${artist.name.toLowerCase()}',
            activity: widget.activity,
            playback: widget.playback,
          ),
          IconButton(
            tooltip: 'Buscar música',
            onPressed: () =>
                widget.playback.browseTracks!(tracks, {}, hidePlayback: true),
            icon: const Icon(LucideIcons.search, size: 21),
          ),
        ],
      ),
      bottomNavigationBar: widget.dock,
      body: SafeArea(
        child: InfernoWidth(
          child: ValueListenableBuilder(
            valueListenable: widget.activity,
            builder: (context, activity, _) {
              final popular = activity.mostPlayed(tracks).take(3).toList();
              return CollectionScrollView(
                tracks: tracks,
                playback: widget.playback,
                slivers: [
                  SliverToBoxAdapter(
                    child: CollectionHeader(
                      coverAlignment: Alignment.center,
                      titleAlignment: CrossAxisAlignment.center,
                      title: artist.name,
                      subtitle: [
                        songCount(tracks.length),
                        albumCount(_albums.length),
                        ?_duration,
                      ].join(' · '),
                      cover: ArtistCover(
                        artist: artist,
                        artwork: artwork,
                        size: 138,
                      ),
                      actions: CollectionPlayButton(
                        tracks: tracks,
                        playback: widget.playback,
                      ),
                    ),
                  ),
                  if (popular.isNotEmpty) ...[
                    const SliverToBoxAdapter(
                      child: CollectionSection(title: 'Canciones populares'),
                    ),
                    _songs(popular),
                  ],
                  if (_albums.isNotEmpty)
                    SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          CollectionSection(
                            title: 'Álbumes · ${albumCount(_albums.length)}',
                          ),
                          SizedBox(
                            height: 86,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(
                                horizontal: Inferno.gutter,
                              ),
                              itemCount: _albums.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (context, i) {
                                final album = _albums[i];
                                return SizedBox(
                                  width: 186,
                                  child: Card(
                                    color: Inferno.surface,
                                    child: ListTile(
                                      leading: CollectionCover(
                                        artwork: artwork.album(
                                          album.key,
                                          album.tracks,
                                        ),
                                        size: 40,
                                        radius: 7,
                                      ),
                                      title: Text(
                                        album.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      subtitle: Text(
                                        songCount(album.tracks.length),
                                      ),
                                      onTap: () => widget.onAlbum(album),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SliverToBoxAdapter(
                    child: CollectionSection(title: 'Canciones'),
                  ),
                  _songs(tracks),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _songs(List<LocalTrack> tracks) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: Inferno.gutter),
    sliver: SliverList.builder(
      itemCount: tracks.length,
      itemBuilder: (context, i) {
        final track = tracks[i];
        return LibraryTrackTile(
          scope: tracks,
          player: widget.playback,
          track: track,
          artwork: widget.playback.libraryArtwork.track(track.uri),
          onPlay: () => widget.playback.playQueue(tracks, i, shuffled: false),
        );
      },
    ),
  );
}
