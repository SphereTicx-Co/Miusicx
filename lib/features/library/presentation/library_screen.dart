import 'dart:math' show max, min;

import 'package:flutter/rendering.dart' show SliverConstraints;
import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../../albums/domain/music_album.dart';
import '../../albums/presentation/albums_view.dart';
import '../../playback/presentation/mini_player.dart';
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
import 'library_search.dart';
import 'library_controller.dart';
import 'music_folders_screen.dart';

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});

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
  var _catalog = LibraryCatalog(const []);
  List<LocalTrack> get _songs => _catalog.tracks;
  final _alphabetIndex = <String, int>{};
  List<String> _letters = const [];
  List<MusicAlbum>? _albums;

  void _syncLibrary() {
    final result = _controller.result;
    if (result != null && !identical(_coverSource, result)) {
      _artwork.updateTracks(result.tracks);
      _coverSource = result;
      _indexLibrary(result);
    }
  }

  void _indexLibrary(LibraryScan result) {
    final ordered = [
      for (final track in result.tracks)
        (
          track: track,
          title: normalizeLibraryText(track.title?.trim() ?? 'Sin título'),
        ),
    ]..sort((a, b) => a.title.compareTo(b.title));
    _alphabetIndex.clear();
    for (var i = 0; i < ordered.length; i++) {
      final title = ordered[i].title;
      final first = title.isEmpty ? 0 : title.codeUnitAt(0);
      final letter = first >= 97 && first <= 122 ? title[0].toUpperCase() : '#';
      _alphabetIndex.putIfAbsent(letter, () => i);
    }
    _letters = _alphabetIndex.keys.toList()..sort();
    _catalog = LibraryCatalog([for (final entry in ordered) entry.track]);
    _albums = null;
  }

  final _homeScroll = ScrollController();
  String? _pendingLetter;
  double? _layoutSongsStart;

  void _jumpToLetter(String letter, double rowHeight) {
    if (_filter == _HomeFilter.alphabetic && _pendingLetter == null) {
      _jumpSongs(letter, rowHeight);
      return;
    }
    _pendingLetter = letter;
    if (_filter != _HomeFilter.alphabetic) {
      setState(() => _filter = _HomeFilter.alphabetic);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _pendingLetter != letter) return;
      _pendingLetter = null;
      if (_filter == _HomeFilter.alphabetic) _jumpSongs(letter, rowHeight);
    });
  }

  void _jumpSongs(String letter, double rowHeight) {
    final start = _layoutSongsStart;
    final index = _alphabetIndex[letter];
    if (start == null || index == null || !_homeScroll.hasClients) return;
    final position = _homeScroll.position;
    _homeScroll.jumpTo(
      (start + index * rowHeight).clamp(0.0, position.maxScrollExtent),
    );
  }

  Widget _markSongsStart(BuildContext context, SliverConstraints constraints) {
    _layoutSongsStart = constraints.precedingScrollExtent;
    return const SliverToBoxAdapter();
  }

  var _filter = _HomeFilter.all;
  int _lastActivityRevision = 0;

  void _onActivityChanged() {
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
    _controller.addListener(_syncLibrary);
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
      if (song == null) throw StateError('Canción fuera de la biblioteca');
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
    _controller.scan();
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
          child: TweenAnimationBuilder<double>(
            key: ValueKey(_destination),
            tween: Tween(begin: 0.0, end: 1.0),
            duration: Inferno.motion(context),
            curve: Curves.easeOut,
            builder: (_, value, child) => Opacity(opacity: value, child: child),
            child: switch (_destination) {
              InfernoDestination.home ||
              InfernoDestination.albums when _controller.busy => const Center(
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
    final shown = switch (_filter) {
      _HomeFilter.recent => recent,
      _HomeFilter.mostPlayed => collections.popular,
      _HomeFilter.all => result.tracks,
      _HomeFilter.alphabetic => tracks,
    };
    final showIndex =
        _filter == _HomeFilter.all || _filter == _HomeFilter.alphabetic;
    final letters = showIndex ? _letters : const <String>[];
    final rowHeight =
        56.0 + max(0.0, MediaQuery.textScalerOf(context).scale(28) - 28);
    final incomplete = result.folders.any(
      (folder) => folder.status != FolderStatus.ready,
    );
    final warning =
        error ??
        (incomplete ? 'Revisa el acceso a tus carpetas en Ajustes.' : null);
    return InfernoWidth(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: CustomScrollView(
              key: const PageStorageKey('songs'),
              controller: _homeScroll,
              scrollCacheExtent: const ScrollCacheExtent.pixels(200),
              slivers: [
                SliverToBoxAdapter(
                  child: CollectionHeader(
                    title: 'Inicio',
                    subtitle:
                        '${songCount(tracks.length)} · ${folderCount(result.folders.length)}',
                    actions: tracks.isEmpty
                        ? null
                        : CollectionPlayButtons(
                            tracks: tracks,
                            playback: _playback,
                            primaryLabel: 'Reproducir',
                            paired: true,
                          ),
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
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Inferno.gutter,
                    ),
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        spacing: 6,
                        children: [
                          for (final filter in _HomeFilter.values)
                            ChoiceChip(
                              selected: _filter == filter,
                              showCheckmark: false,
                              backgroundColor: Inferno.surface,
                              selectedColor: Inferno.red,
                              side: BorderSide.none,
                              labelPadding: const EdgeInsets.symmetric(
                                horizontal: 3,
                              ),
                              label: Text(filter.label),
                              labelStyle: Theme.of(context).textTheme.labelSmall
                                  ?.copyWith(
                                    color: _filter == filter
                                        ? Inferno.background
                                        : Inferno.ink,
                                  ),
                              onSelected: (_) =>
                                  setState(() => _filter = filter),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: CollectionSection(
                    title: showIndex ? 'Todas las canciones' : _filter.label,
                  ),
                ),
                if (shown.isEmpty)
                  SliverToBoxAdapter(
                    child: CollectionSection(
                      title: tracks.isEmpty
                          ? 'No se encontraron canciones en las carpetas seleccionadas.'
                          : 'Aún no hay reproducciones registradas.',
                    ),
                  ),
                if (letters.isNotEmpty)
                  SliverLayoutBuilder(builder: _markSongsStart),
                SliverPadding(
                  padding: EdgeInsetsDirectional.only(
                    start: Inferno.gutter,
                    end: letters.isEmpty ? Inferno.gutter : 4,
                    bottom: 12,
                  ),
                  sliver: SliverFixedExtentList.builder(
                    itemExtent: rowHeight,
                    itemCount: shown.length,
                    itemBuilder: (context, i) {
                      final track = shown[i];
                      void play() => _play(shown, i);
                      return LibraryTrackTile(
                        key: ValueKey(track.id),
                        track: track,
                        artwork: _artwork.track(track.uri),
                        onPlay: play,
                        compact: true,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          if (letters.isNotEmpty)
            SizedBox(
              width: 36,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: LayoutBuilder(
                  builder: (context, constraints) => Center(
                    child: _SongAlphabet(
                      letters: letters,
                      extent: min(22.0, constraints.maxHeight / letters.length),
                      onLetter: (letter) => _jumpToLetter(letter, rowHeight),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SongAlphabet extends StatefulWidget {
  const _SongAlphabet({
    required this.letters,
    required this.extent,
    required this.onLetter,
  });

  final List<String> letters;
  final double extent;
  final ValueChanged<String> onLetter;

  @override
  State<_SongAlphabet> createState() => _SongAlphabetState();
}

class _SongAlphabetState extends State<_SongAlphabet> {
  String? _active;
  int? _pointer;
  double _origin = 0;
  double _extent = 0;

  void _select(PointerEvent event) {
    final index = ((event.position.dy - _origin) / _extent).floor().clamp(
      0,
      widget.letters.length - 1,
    );
    final letter = widget.letters[index];
    if (letter == _active) return;
    setState(() => _active = letter);
    widget.onLetter(letter);
  }

  void _end(PointerEvent event) {
    if (event.pointer != _pointer) return;
    setState(() {
      _pointer = null;
      _active = null;
    });
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.opaque,
    onPointerDown: (event) {
      if (_pointer != null) return;
      _pointer = event.pointer;
      _origin = event.position.dy - event.localPosition.dy;
      _extent = widget.extent;
      _select(event);
    },
    onPointerMove: (event) {
      if (_pointer == event.pointer) _select(event);
    },
    onPointerUp: _end,
    onPointerCancel: _end,
    child: SizedBox(
      width: 36,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final letter in widget.letters)
            Semantics(
              button: true,
              label: 'Ir a $letter',
              onTap: () => widget.onLetter(letter),
              excludeSemantics: true,
              child: SizedBox(
                height: widget.extent,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      letter,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 12,
                        height: 1,
                        fontWeight: FontWeight.w600,
                        color: _active == letter
                            ? Inferno.orange
                            : Inferno.muted,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

enum _HomeFilter {
  all('Todas'),
  recent('Recientes'),
  mostPlayed('Más escuchadas'),
  alphabetic('A–Z');

  const _HomeFilter(this.label);
  final String label;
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
        child: Center(
          child: SingleChildScrollView(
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
    ],
  );
}
