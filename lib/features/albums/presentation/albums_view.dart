import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../../library/data/library_artwork.dart';
import '../../library/presentation/collection_widgets.dart';
import '../../library/presentation/library_controller.dart';
import '../../playback/presentation/mini_player.dart';
import '../../playback/presentation/playback_controller.dart';
import '../domain/music_album.dart';

enum _AlbumSort {
  name('A–Z'),
  artist('Artistas'),
  tracks('Más canciones');

  const _AlbumSort(this.label);
  final String label;
}

class AlbumsView extends StatefulWidget {
  const AlbumsView({
    super.key,
    required this.library,
    required this.albums,
    required this.artwork,
    required this.playback,
    this.detailDock,
    this.onSearch,
  });

  final LibraryController library;
  final List<MusicAlbum> albums;
  final LibraryArtwork artwork;
  final PlaybackController playback;
  final Widget? detailDock;
  final VoidCallback? onSearch;

  @override
  State<AlbumsView> createState() => _AlbumsViewState();
}

class _AlbumsViewState extends State<AlbumsView> {
  var _sort = _AlbumSort.name;
  var _grid = true;
  late List<MusicAlbum> _albums = _sortedAlbums([...widget.albums]);

  @override
  void didUpdateWidget(covariant AlbumsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.albums, oldWidget.albums)) {
      _albums = _sortedAlbums([...widget.albums]);
    }
  }

  List<MusicAlbum> _sortedAlbums(List<MusicAlbum> albums) {
    int byName(MusicAlbum a, MusicAlbum b) {
      final title = a.key.title.compareTo(b.key.title);
      return title == 0 ? a.key.artist.compareTo(b.key.artist) : title;
    }

    return albums..sort((a, b) {
      final comparison = switch (_sort) {
        _AlbumSort.name => 0,
        _AlbumSort.artist => a.key.artist.compareTo(b.key.artist),
        _AlbumSort.tracks => b.tracks.length.compareTo(a.tracks.length),
      };
      return comparison == 0 ? byName(a, b) : comparison;
    });
  }

  void _open(MusicAlbum album) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => AlbumDetail(
          keyValue: album.key,
          library: widget.library,
          artwork: widget.artwork,
          playback: widget.playback,
          dock: widget.detailDock,
          onSearch: widget.onSearch,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => InfernoWidth(
    child: LayoutBuilder(
      builder: (context, constraints) {
        const padding = Inferno.gutter;
        const gap = 10.0;
        final contentWidth = (constraints.maxWidth - padding * 2).clamp(
          1.0,
          double.infinity,
        );
        final columns = (contentWidth / 98).floor().clamp(1, 4);
        final tileWidth = (contentWidth - (columns - 1) * gap) / columns;
        final scaler = MediaQuery.textScalerOf(context);
        final labelHeight =
            scaler.scale(15) * 1.5 +
            scaler.scale(13) * 1.5 +
            scaler.scale(11) * 1.5 +
            8;
        return CustomScrollView(
          key: const PageStorageKey('albums'),
          scrollCacheExtent: const ScrollCacheExtent.pixels(100),
          slivers: [
            SliverToBoxAdapter(
              child: CollectionHeader(
                title: 'Álbumes',
                subtitle:
                    '${_albums.length == 1 ? '1 álbum' : '${_albums.length} álbumes'}'
                    ' · ${songCount(_albums.fold(0, (count, album) => count + album.tracks.length))}',
                actions: Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    for (final sort in _AlbumSort.values)
                      ChoiceChip(
                        label: Text(sort.label),
                        selected: sort == _sort,
                        showCheckmark: false,
                        side: BorderSide.none,
                        backgroundColor: Inferno.surface,
                        selectedColor: Inferno.red,
                        labelStyle: Theme.of(context).textTheme.labelSmall
                            ?.copyWith(
                              color: sort == _sort
                                  ? Inferno.background
                                  : Inferno.ink,
                            ),
                        labelPadding: const EdgeInsets.symmetric(horizontal: 5),
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        onSelected: (_) => setState(() {
                          _sort = sort;
                          _sortedAlbums(_albums);
                        }),
                      ),
                    Material(
                      color: Inferno.surface,
                      borderRadius: BorderRadius.circular(9),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Vista de cuadrícula',
                            isSelected: _grid,
                            onPressed: () => setState(() => _grid = true),
                            icon: Icon(
                              LucideIcons.layoutGrid,
                              size: 18,
                              color: _grid ? Inferno.red : Inferno.muted,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Vista de lista',
                            isSelected: !_grid,
                            onPressed: () => setState(() => _grid = false),
                            icon: Icon(
                              LucideIcons.list,
                              size: 18,
                              color: !_grid ? Inferno.red : Inferno.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (_albums.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(Inferno.gutter),
                  child: Text(
                    'Las canciones con nombre de álbum aparecen aquí.',
                  ),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(padding, 0, padding, 16),
              sliver: _grid
                  ? SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: columns,
                        mainAxisSpacing: gap,
                        crossAxisSpacing: gap,
                        mainAxisExtent: tileWidth + labelHeight,
                      ),
                      itemCount: _albums.length,
                      itemBuilder: (_, index) =>
                          _albumItem(context, _albums[index], tileWidth),
                    )
                  : SliverList.builder(
                      itemCount: _albums.length,
                      itemBuilder: (_, index) =>
                          _albumItem(context, _albums[index], 58),
                    ),
            ),
          ],
        );
      },
    ),
  );

  Widget _albumItem(BuildContext context, MusicAlbum album, double coverSize) {
    final future = widget.artwork.album(album.key, album.tracks);
    final cover = CollectionCover(
      artwork: future,
      size: coverSize,
      radius: 9,
      decodeToSize: true,
    );
    final artist = album.artist ?? 'Artista desconocido';
    final count = songCount(album.tracks.length);
    final typography = Theme.of(context).textTheme;
    if (!_grid) {
      return ListTile(
        leading: cover,
        minTileHeight: 65,
        contentPadding: EdgeInsets.zero,
        title: Text(album.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '$artist · $count',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(LucideIcons.chevronRight),
        onTap: () => _open(album),
      );
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _open(album),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            cover,
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    album.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.titleMedium,
                  ),
                  Text(
                    artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.bodyMedium?.copyWith(
                      color: Inferno.muted,
                    ),
                  ),
                  Text(
                    count,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.labelSmall?.copyWith(
                      color: Inferno.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class AlbumDetail extends StatelessWidget {
  const AlbumDetail({
    super.key,
    required this.keyValue,
    required this.library,
    required this.artwork,
    required this.playback,
    this.dock,
    this.onSearch,
  });

  final AlbumKey keyValue;
  final LibraryController library;
  final LibraryArtwork artwork;
  final PlaybackController playback;
  final Widget? dock;
  final VoidCallback? onSearch;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      actions: [
        if (onSearch != null)
          IconButton(
            tooltip: 'Buscar música',
            onPressed: () => playback.browseTracks!(
              MusicAlbum.find(
                    keyValue,
                    library.result?.tracks ?? const [],
                  )?.tracks ??
                  const [],
              {},
            ),
            icon: const Icon(LucideIcons.search),
          ),
      ],
    ),
    bottomNavigationBar:
        dock ?? SafeArea(top: false, child: MiniPlayer(controller: playback)),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: library,
        builder: (context, child) {
          if (library.busy) {
            return const Center(
              child: CircularProgressIndicator(
                semanticsLabel: 'Actualizando álbum',
              ),
            );
          }
          final album = MusicAlbum.find(
            keyValue,
            library.result?.tracks ?? const [],
          );
          if (album == null) {
            return const Center(
              child: Text('Este álbum ya no está disponible.'),
            );
          }
          final tracks = album.tracks;
          return InfernoWidth(
            child: CollectionScrollView(
              tracks: tracks,
              playback: playback,
              slivers: [
                SliverToBoxAdapter(
                  child: CollectionHeader(
                    coverAlignment: Alignment.center,
                    title: album.title,
                    subtitle: [
                      album.artist ?? 'Artista desconocido',
                      'Álbum',
                      if (tracks.first.year case final year?) '$year',
                      songCount(tracks.length),
                      ?collectionDuration(tracks),
                    ].join(' · '),
                    cover: CollectionCover(
                      artwork: artwork.album(album.key, tracks),
                      decodeToSize: true,
                      size: 174,
                      radius: 15,
                    ),
                    actions: CollectionPlayButton(
                      tracks: tracks,
                      playback: playback,
                    ),
                  ),
                ),
                const SliverToBoxAdapter(
                  child: CollectionSection(title: 'Canciones'),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  sliver: SliverList.builder(
                    itemCount: tracks.length,
                    itemBuilder: (context, index) {
                      final track = tracks[index];
                      return LibraryTrackTile(
                        scope: tracks,
                        player: playback,
                        key: ValueKey(track.id),
                        track: track,
                        number: track.trackNumber ?? index + 1,
                        onPlay: () =>
                            playback.playQueue(tracks, index, shuffled: false),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );
}
