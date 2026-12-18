import 'dart:math' show max;

import 'package:flutter/services.dart' show PlatformException;

import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../../albums/domain/music_album.dart';
import '../../albums/presentation/albums_view.dart';
import '../../playback/presentation/mini_player.dart';
import '../../playback/presentation/now_playing_screen.dart';
import '../../playback/presentation/playback_controller.dart';
import '../../playlists/presentation/playlist_controller.dart';
import '../../playlists/presentation/playlists_view.dart';
import '../data/library_artwork.dart';
import '../domain/library_catalog.dart';
import '../domain/library_scan.dart';
import '../domain/local_track.dart';
import '../../playback/presentation/song_tools.dart';
import 'artist_screens.dart';
import 'browse_library.dart';
import 'collection_widgets.dart';
import 'indexed_collection.dart';
import '../domain/alphabet.dart';
import 'library_search.dart';
import 'track_results.dart';
import 'library_controller.dart';
import 'music_folders_screen.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, this.temporaryLaunch = false});
  final bool temporaryLaunch;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  final _controller = LibraryController();
  final _playback = PlaybackController();
  LibraryArtwork get _artwork => _playback.libraryArtwork;
  late final _updates = Listenable.merge([_controller, _controller.activity]);
  final _playlists = PlaylistController();
  var _destination = InfernoDestination.home;
  LibraryScan? _coverSource;
  final _sortKeys = <String, String>{};
  var _catalog = LibraryCatalog(const []);
  List<LocalTrack> get _songs => _catalog.tracks;
  List<Section> _sections = const [];
  List<MusicAlbum>? _albums;

  void _syncLibrary() {
    final result = _controller.result;
    if (result != null && !identical(_coverSource?.tracks, result.tracks)) {
      _artwork.updateTracks(
        result.delta?.updates ?? result.tracks,
        displaced: result.delta?.displaced,
      );
      _coverSource = result;
      _indexLibrary(result);
    }
  }

  void _indexLibrary(LibraryScan result) {
    final changed = result.delta?.ids;
    if (changed == null) {
      _sortKeys.clear();
    } else {
      for (final id in changed) {
        _sortKeys.remove(id);
      }
    }
    final patch = result.delta?.updates ?? result.tracks;
    for (final track in patch) {
      _sortKeys[track.id] = alphabetSortKey(track.title ?? 'Sin título');
    }
    String sortKey(LocalTrack track) => _sortKeys[track.id]!;
    final sorted = sortedByAlphabetKey(patch, sortKey);
    _catalog = LibraryCatalog(
      changed == null
          ? sorted
          : mergeOrdered(
              _songs.where((t) => !changed.contains(t.id)),
              sorted,
              sortKey,
            ),
    );
    _sections = sortedSections(_songs, sortKey);
    _albums = null;
  }

  final _homeScroll = ScrollController();
  int _lastActivityRevision = 0;
  Route<void>? _temporaryRoute;
  bool _startedLibrary = false;

  void _onActivityChanged() {
    if (_playback.state.temporary) {
      if (_temporaryRoute == null) {
        final route = MaterialPageRoute<void>(
          builder: (_) => PopScope(
            canPop: false,
            onPopInvokedWithResult: (popped, _) {
              if (!popped) _playback.closeTemporary();
            },
            child: NowPlayingScreen(controller: _playback),
          ),
        );
        _temporaryRoute = route;
        Navigator.of(context).push(route);
      }
      return;
    }
    final route = _temporaryRoute;
    if (route != null) {
      _temporaryRoute = null;
      if (route.isActive) Navigator.of(context).removeRoute(route);
    }
    if (!_startedLibrary) {
      _startedLibrary = true;
      _controller.scan();
    }
    final revision = _playback.state.activityRevision;
    if (revision == _lastActivityRevision) return;
    _lastActivityRevision = revision;
    _controller.refreshActivity();
  }

  void _play(List<LocalTrack> tracks, int index, {bool shuffled = false}) {
    _playback.playQueue(tracks, index, shuffled: shuffled);
  }

  Widget _detailDock(InfernoDestination selected) => InfernoDock(
    miniPlayer: MiniPlayer(controller: _playback),
    selected: selected,
    onDestination: (destination) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      _artwork.discardOffscreenRequests();
      if (destination == InfernoDestination.playlists) _playlists.load();
      setState(() => _destination = destination);
    },
  );

  void _push(Widget page) =>
      Navigator.of(context).push<void>(MaterialPageRoute(builder: (_) => page));

  void _openAlbum(MusicAlbum album) => _push(
    AlbumDetail(
      keyValue: album.key,
      library: _controller,
      artwork: _artwork,
      playback: _playback,
      dock: _detailDock(InfernoDestination.albums),
      onSearch: _search,
    ),
  );

  final _edits = ValueNotifier(0);
  Widget _live(Widget Function() build) => ValueListenableBuilder(
    valueListenable: _edits,
    builder: (_, revision, _) =>
        KeyedSubtree(key: ValueKey(revision), child: build()),
  );

  void _browse(bool folders) => _push(
    ValueListenableBuilder(
      valueListenable: _edits,
      builder: (_, revision, child) => BrowseLibrary(
        folders: folders,
        catalog: _catalog,
        roots: _controller.result?.folders ?? const [],
        playback: _playback,
        playlists: _playlists,
        dock: _detailDock(InfernoDestination.library),
      ),
    ),
  );

  void _openArtist(LibraryArtist artist) => _push(
    _live(
      () => ArtistDetail(
        artist:
            _catalog.artists.where((a) => a.name == artist.name).firstOrNull ??
            (name: artist.name, songs: const <LocalTrack>[]),
        activity: _controller.activity,
        playback: _playback,
        dock: _detailDock(InfernoDestination.library),
        onSearch: _search,
        onAlbum: _openAlbum,
      ),
    ),
  );

  void _openSettingsFromDetail() {
    Navigator.of(context).popUntil((route) => route.isFirst);
    _showSettings();
  }

  void _search() {
    if (_controller.busy || _controller.result == null) return;
    _playlists.load();
    _push(
      _live(
        () => LibrarySearch(
          catalog: _catalog,
          library: _controller,
          albums: _albums ??= MusicAlbum.group(_songs),
          playlists: _playlists,
          playback: _playback,
          dock: _detailDock(_destination),
          onSettings: _openSettingsFromDetail,
          onAlbum: _openAlbum,
          onArtist: _openArtist,
          onPlaylist: (list) => _push(
            PlaylistDetail(
              id: list.id,
              playlists: _playlists,
              library: _controller,
              artwork: _artwork,
              playback: _playback,
              dock: _detailDock(InfernoDestination.playlists),
              onSearch: _search,
            ),
          ),
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _playlists.bind(_controller);
    _playlists.load();
    _controller.addListener(_syncLibrary);
    _playback.browseTracks =
        (
          tracks,
          ids, {
          selectionOnly = false,
          hideSelection = false,
          hidePlayback = false,
        }) => _push(
          TrackResults(
            tracks,
            ids,
            _controller,
            _playback,
            _playlists,
            alphabetical: identical(tracks, _songs),
            selectionOnly: selectionOnly,
            hideSelection: hideSelection,
            hidePlayback: hidePlayback,
          ),
        );
    _playback.albumTargets = (uri) {
      final song = _songs.where((t) => t.uri.toString() == uri).firstOrNull;
      final key = song == null ? null : MusicAlbum.keyFor(song);
      return {
        if (key != null)
          for (final t in _songs)
            if (MusicAlbum.keyFor(t) == key) t.uri.toString(): t.title ?? '',
      };
    };
    _playback.songAction = (uri, action) async {
      final song = _songs.where((t) => t.uri.toString() == uri).firstOrNull;
      if (song == null && action == 'delete') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('La canción ya no está disponible en la biblioteca.'),
          ),
        );
        return;
      }
      if (song == null) throw StateError('Canción fuera de la biblioteca');
      if (action == 'delete') {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('¿Eliminar canción?'),
            content: Text(
              'Se eliminará «${song.title ?? "Sin título"}» del almacenamiento. Esto no se puede deshacer. Para autorizarlo, selecciona el mismo archivo en Android.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Eliminar del almacenamiento'),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
        String message;
        try {
          if (_controller.busy) {
            message = 'Espera a que termine la actualización.';
          } else {
            if (!await deleteSongFile(uri) || !mounted) return;
            await _controller.scan();
            if (!mounted) return;
            if (_controller.result != null) _edits.value++;
            message = _controller.result == null
                ? 'Archivo eliminado. Actualiza la biblioteca.'
                : 'Canción eliminada del almacenamiento.';
          }
        } on PlatformException catch (e) {
          message = e.message ?? 'No se pudo eliminar la canción.';
        }
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(message)));
        }
        return;
      }
      if (action == 'refresh') {
        await _controller.scan();
        if (!mounted) return;
        final result = _controller.result;
        if (result == null) {
          throw StateError('Guardado. No se pudo actualizar la biblioteca.');
        }
        _syncLibrary();
        _edits.value++;
        return;
      }
      if (action == 'append') {
        await _playback.append([song]);
        return;
      }
      if (action == 'list') {
        if (!_playlists.loaded) await _playlists.load();
        if (mounted) await choosePlaylist(context, _playlists, [song.id]);
        return;
      }
      if (action == 'album') {
        final key = MusicAlbum.keyFor(song);
        final album = key == null ? null : MusicAlbum.find(key, _songs);
        if (album == null) throw StateError('Sin álbum local');
        _openAlbum(album);
      } else {
        final artist = _catalog.artists.firstWhere(
          (a) => a.songs.contains(song),
        );
        _openArtist(artist);
      }
    };
    if (!widget.temporaryLaunch) {
      _startedLibrary = true;
      _controller.scan();
    }
    _playback.controls.addListener(_onActivityChanged);
    _playback.connect();
  }

  @override
  void dispose() {
    _edits.dispose();
    _homeScroll.dispose();
    _playback.controls.removeListener(_onActivityChanged);
    _playback.dispose();
    _playlists.dispose();
    _controller.removeListener(_syncLibrary);
    _controller.dispose();
    super.dispose();
  }

  void _showSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) {
          return MusicFoldersScreen(
            onCacheCleared: () => _artwork.clear(preserveTracks: true),
            controller: _controller,
            bottomNavigationBar: SafeArea(
              top: false,
              child: MiniPlayer(controller: _playback),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _updates,
    builder: (context, child) {
      final result = _controller.result;
      return Scaffold(
        bottomNavigationBar: InfernoDock(
          miniPlayer: MiniPlayer(controller: _playback),
          selected: _destination,
          onDestination: (destination) {
            if (destination == _destination) return;
            _artwork.discardOffscreenRequests();
            if (destination == InfernoDestination.playlists) _playlists.load();
            setState(() => _destination = destination);
          },
        ),
        appBar: AppBar(
          title: const InfernoWordmark(),
          actions: [
            if (_destination == InfernoDestination.home)
              TrackSelectionButton(
                _playback,
                () => _songs,
                enabled: !_controller.busy && _songs.isNotEmpty,
              ),
            IconButton(
              tooltip: 'Buscar música',
              onPressed: result == null || _controller.busy ? null : _search,
              icon: const Icon(LucideIcons.search, size: 21),
            ),
            IconButton(
              tooltip: 'Ajustes',
              onPressed: _controller.busy ? null : _showSettings,
              icon: const Icon(LucideIcons.settings, size: 21),
            ),
            const SizedBox(width: 6),
          ],
        ),
        body: SafeArea(
          child: RefreshIndicator(
            color: Inferno.red,
            backgroundColor: Inferno.surface,
            semanticsLabel: 'Actualizando biblioteca',
            onRefresh: () async {
              final message = await _controller.refresh();
              if (message != null && context.mounted) {
                ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(message)));
              }
            },
            child: TweenAnimationBuilder<double>(
              key: ValueKey(_destination),
              tween: Tween(begin: 0.0, end: 1.0),
              duration: Inferno.motion(context),
              curve: Curves.easeOut,
              builder: (_, value, child) =>
                  Opacity(opacity: value, child: child),
              child: switch (_destination) {
                InfernoDestination.home || InfernoDestination.albums
                    when _controller.busy && !_controller.refreshing =>
                  const Center(
                    child: CircularProgressIndicator(
                      semanticsLabel: 'Buscando canciones',
                    ),
                  ),
                InfernoDestination.home => _buildLibrary(result),
                InfernoDestination.albums => AlbumsView(
                  library: _controller,
                  albums: result == null
                      ? const []
                      : (_albums ??= MusicAlbum.group(result.tracks)),
                  artwork: _artwork,
                  detailDock: _detailDock(InfernoDestination.albums),
                  onSearch: _search,
                  playback: _playback,
                ),
                InfernoDestination.playlists => PlaylistsView(
                  playlists: _playlists,
                  library: _controller,
                  artwork: _artwork,
                  detailDock: _detailDock(InfernoDestination.playlists),
                  onSearch: _search,
                  playback: _playback,
                ),
                InfernoDestination.library => LibraryOverview(
                  onAlbum: _openAlbum,
                  onArtist: _openArtist,
                  playlists: _playlists,
                  onPlaylist: (id) => _push(
                    PlaylistDetail(
                      id: id,
                      playlists: _playlists,
                      library: _controller,
                      artwork: _artwork,
                      playback: _playback,
                      dock: _detailDock(InfernoDestination.playlists),
                      onSearch: _search,
                    ),
                  ),
                  result: result,
                  controller: _controller,
                  playback: _playback,
                  catalog: result == null ? LibraryCatalog(const []) : _catalog,
                  onArtists: () => _push(
                    _live(
                      () => ArtistsScreen(
                        catalog: _catalog,
                        activity: _controller.activity,
                        playback: _playback,
                        dock: _detailDock(InfernoDestination.library),
                        onSearch: _search,
                        onSettings: _openSettingsFromDetail,
                        onArtist: _openArtist,
                      ),
                    ),
                  ),
                  onFolders: _controller.busy ? null : () => _browse(true),
                  onGenres: () => _browse(false),
                ),
              },
            ),
          ),
        ),
      );
    },
  );

  Widget _buildLibrary(LibraryScan? result) {
    final error = _controller.error;
    if (result == null) {
      return _LibraryMessage(
        message: error ?? 'No se pudieron leer las carpetas.',
        action: FilledButton(
          onPressed: _controller.scan,
          child: const Text('Reintentar'),
        ),
      );
    }
    if (result.folders.isEmpty) {
      return _LibraryMessage(
        showMark: true,
        heading: 'Bienvenido a Miusicx',
        message:
            error ??
            'Elige una carpeta para ver tu música y la de sus subcarpetas.',
        action: FilledButton.icon(
          onPressed: _controller.addFolder,
          icon: const Icon(LucideIcons.folderPlus),
          label: const Text('Seleccionar carpeta'),
        ),
      );
    }

    final tracks = _songs;
    final collections = _catalog.collections(_controller.activity.value);
    final recent = collections.recent;
    final rowHeight =
        56.0 + max(0.0, MediaQuery.textScalerOf(context).scale(28) - 28);
    final incomplete = result.folders.any(
      (folder) => folder.status != FolderStatus.ready,
    );
    final warning =
        error ??
        (incomplete ? 'Revisa el acceso a tus carpetas en Ajustes.' : null);
    return InfernoWidth(
      child: IndexedCollection(
        storageKey: 'songs',
        physics: const AlwaysScrollableScrollPhysics(),
        controller: _homeScroll,
        sections: _sections,
        shuffle: tracks.isEmpty
            ? null
            : () => shuffleCollection(_playback, tracks),
        leading: [
          SliverToBoxAdapter(
            child: CollectionHeader(
              title: 'Inicio',
              subtitle:
                  '${songCount(tracks.length)} · ${folderCount(result.folders.length)}',
              actions: tracks.isEmpty
                  ? null
                  : CollectionPlayButton(tracks: tracks, playback: _playback),
            ),
          ),
          if (warning != null)
            SliverToBoxAdapter(child: CollectionSection(title: warning)),
          if (recent.isNotEmpty) ...[
            const SliverToBoxAdapter(
              child: CollectionSection(title: 'Escuchadas recientemente'),
            ),
            SliverToBoxAdapter(
              child: CollectionCoverStrip(
                tracks: recent.take(12).toList(),
                artwork: _artwork,
                emptyMessage: '',
                onPlay: (track) => _play(tracks, tracks.indexOf(track)),
              ),
            ),
          ],
          const SliverToBoxAdapter(
            child: CollectionSection(title: 'Todas las canciones'),
          ),
          if (tracks.isEmpty)
            const SliverToBoxAdapter(
              child: CollectionSection(
                title: 'No se encontraron canciones en las carpetas seleccionadas.',
              ),
            ),
        ],
        itemExtent: rowHeight,
        itemCount: tracks.length,
        itemBuilder: (context, i) {
          final track = tracks[i];
          void play() => _play(tracks, i);
          return Padding(
            padding: const EdgeInsets.only(left: Inferno.gutter, right: 4),
            child: LibraryTrackTile(
              scope: tracks,
              player: _playback,
              key: ValueKey(track.id),
              track: track,
              artwork: _artwork.track(track.uri),
              onPlay: play,
              compact: true,
            ),
          );
        },
      ),
    );
  }
}

class _LibraryMessage extends StatelessWidget {
  const _LibraryMessage({
    this.heading,
    required this.message,
    required this.action,
    this.showMark = false,
  });

  final String? heading;
  final String message;
  final Widget action;
  final bool showMark;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      const Positioned.fill(child: InfernoBackdrop()),
      InfernoWidth(
        maxWidth: 460,
        child: LayoutBuilder(
          builder: (context, space) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: space.maxHeight),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (showMark) ...[
                        Image.asset(
                          Inferno.mark,
                          width: 104,
                          height: 104,
                          cacheWidth: 260,
                          excludeFromSemantics: true,
                        ),
                        const SizedBox(height: 18),
                      ],
                      if (heading case final title?) ...[
                        Text(
                          title,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 10),
                      ],
                      Text(
                        message,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Inferno.muted),
                      ),
                      const SizedBox(height: 22),
                      action,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}
