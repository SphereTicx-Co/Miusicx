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

import '../../library/domain/alphabet.dart';
import '../../library/presentation/indexed_collection.dart';
import '../../library/data/android_music_library.dart';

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
  final _scroll = ScrollController();
  var _grid = true, _changed = false;
  late List<MusicAlbum> _albums;
  late List<Section> _sections;

  @override
  void initState() {
    super.initState();
    _sort();
    _preference();
  }

  Future<void> _preference([bool? grid]) async {
    if (grid != null) {
      setState(() {
        _changed = true;
        _grid = grid;
      });
    }
    try {
      final stored = await const AndroidMusicLibrary().albumGrid(grid);
      if (mounted && !_changed && stored != _grid) {
        setState(() => _grid = stored);
      }
    } on Exception {
      if (mounted && grid != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo guardar la vista.')),
        );
      }
    }
  }

  void _sort() {
    _albums = alphabetical(widget.albums, (a) => a.title);
    _sections = sectionsOf(_albums.map((a) => alphabetKey(a.title)));
  }

  @override
  void didUpdateWidget(AlbumsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.albums, oldWidget.albums)) _sort();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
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
    child: IndexedCollection(
      controller: _scroll,
      storageKey: 'albums',
      physics: const AlwaysScrollableScrollPhysics(),
      sections: _sections,
      itemCount: _albums.length,
      itemBuilder: (context, i) => AlbumTile(
        album: _albums[i],
        artwork: widget.artwork,
        onOpen: _open,
        grid: _grid,
      ),
      sliverBuilder: (_, count, builder) =>
          albumSliver(context, count, builder, grid: _grid),
      leading: [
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
                Material(
                  color: Inferno.surface,
                  borderRadius: BorderRadius.circular(9),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Vista de cuadrícula',
                        isSelected: _grid,
                        onPressed: () => _preference(true),
                        icon: Icon(
                          LucideIcons.layoutGrid,
                          size: 18,
                          color: _grid ? Inferno.red : Inferno.muted,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Vista de lista',
                        isSelected: !_grid,
                        onPressed: () => _preference(false),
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
              child: Text('Las canciones con nombre de álbum aparecen aquí.'),
            ),
          ),
      ],
    ),
  );
}

Widget albumSliver(
  BuildContext context,
  int count,
  IndexedWidgetBuilder builder, {
  bool grid = true,
}) => SliverPadding(
  padding: const EdgeInsets.symmetric(horizontal: Inferno.gutter),
  sliver: !grid
      ? SliverList.builder(itemCount: count, itemBuilder: builder)
      : SliverLayoutBuilder(
          builder: (context, constraints) {
            const gap = 10.0;
            final contentWidth = (constraints.crossAxisExtent).clamp(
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

            return SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisSpacing: gap,
                crossAxisSpacing: gap,
                mainAxisExtent: tileWidth + labelHeight,
              ),
              itemCount: count,
              itemBuilder: builder,
            );
          },
        ),
);

class AlbumTile extends StatelessWidget {
  const AlbumTile({
    super.key,
    required this.album,
    required this.artwork,
    required this.onOpen,
    this.grid = true,
  });
  final MusicAlbum album;
  final LibraryArtwork artwork;
  final ValueChanged<MusicAlbum> onOpen;
  final bool grid;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final coverSize = grid ? constraints.maxWidth : 58.0;
      final future = artwork.album(album.key, album.tracks);
      final cover = CollectionCover(
        artwork: future,
        size: coverSize,
        radius: 9,
        decodeToSize: true,
      );
      final artist = album.artist ?? 'Artista desconocido';
      final count = songCount(album.tracks.length);
      final typography = Theme.of(context).textTheme;
      if (!grid) {
        return ListTile(
          leading: cover,
          minTileHeight: 65,
          contentPadding: EdgeInsets.zero,
          title: Text(
            album.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            '$artist · $count',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(LucideIcons.chevronRight),
          onTap: () => onOpen(album),
        );
      }

      return Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => onOpen(album),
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
    },
  );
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
        CollectionFavorite(
          id: MusicAlbum.favoriteId(keyValue),
          activity: library.activity,
          playback: playback,
        ),
        TrackSelectionButton(
          playback,
          () =>
              MusicAlbum.find(
                keyValue,
                library.result?.tracks ?? const [],
              )?.tracks ??
              const [],
        ),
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
              hidePlayback: true,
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
