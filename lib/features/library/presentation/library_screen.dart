import 'dart:math' show max;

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
import 'collection_widgets.dart';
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

  void _indexLibrary(LibraryScan result) {
    final ordered = [
      for (final track in result.tracks)
        (track: track, title: _normalized(track.title?.trim() ?? 'Sin título')),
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

  Future<void> _search() async {
    final songs = _songs;
    final track = await showSearch<LocalTrack?>(
      context: context,
      delegate: _SongSearch(songs: songs, artwork: _artwork),
    );
    if (!mounted || track == null) return;
    final index = _songs.indexWhere((song) => song.id == track.id);
    if (index >= 0) _play(_songs, index);
  }

  @override
  void initState() {
    super.initState();
    _controller.scan();
    _playback.controls.addListener(_onActivityChanged);
    _playback.connect();
  }

  @override
  void dispose() {
    _homeScroll.dispose();
    _playback.controls.removeListener(_onActivityChanged);
    _playback.dispose();
    _playlists.dispose();
    _controller.dispose();
    super.dispose();
  }

  void _showSettings() {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) {
          return MusicFoldersScreen(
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
      if (result != null && !identical(_coverSource, result)) {
        _artwork.updateTracks(result.tracks);
        _coverSource = result;
        _indexLibrary(result);
      }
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
              playback: _playback,
            ),
            InfernoDestination.playlists => PlaylistsView(
              playlists: _playlists,
              library: _controller,
              artwork: _artwork,
              playback: _playback,
            ),
            InfernoDestination.library => LibraryOverview(
              result: result,
              controller: _controller,
              playback: _playback,
              catalog: result == null ? LibraryCatalog(const []) : _catalog,
              onFolders: _controller.busy ? null : _showSettings,
            ),
          },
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
                    child: Wrap(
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
                            onSelected: (_) => setState(() => _filter = filter),
                          ),
                      ],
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
                SliverPadding(
                  padding: EdgeInsetsDirectional.only(
                    start: Inferno.gutter,
                    end: letters.isEmpty ? Inferno.gutter : 0,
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
                        menu: PopupMenuButton<bool>(
                          tooltip: 'Opciones de ${track.title ?? 'canción'}',
                          icon: const Icon(
                            LucideIcons.ellipsisVertical,
                            size: 17,
                          ),
                          onSelected: (playNow) {
                            if (playNow) {
                              play();
                            } else {
                              showDialog<void>(
                                context: context,
                                builder: (context) => AlertDialog(
                                  title: Text(track.title ?? 'Sin título'),
                                  content: Text(
                                    [
                                      track.artist,
                                      track.album,
                                      track.year?.toString(),
                                    ].nonNulls.join(' · '),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(context),
                                      child: const Text('Cerrar'),
                                    ),
                                  ],
                                ),
                              );
                            }
                          },
                          itemBuilder: (context) => const [
                            PopupMenuItem(
                              value: true,
                              child: Text('Reproducir desde aquí'),
                            ),
                            PopupMenuItem(
                              value: false,
                              child: Text('Información'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          if (letters.isNotEmpty)
            Align(
              alignment: Alignment.bottomCenter,
              child: FractionallySizedBox(
                heightFactor: .64,
                child: SizedBox(
                  width: 28,
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    primary: false,
                    shrinkWrap: true,
                    itemExtent: max(
                      20.0,
                      MediaQuery.textScalerOf(context).scale(13),
                    ),
                    itemCount: letters.length,
                    itemBuilder: (context, i) {
                      final letter = letters[i];
                      return Semantics(
                        button: true,
                        label: 'Ir a $letter',
                        child: InkWell(
                          onTap: () {
                            if (_filter != _HomeFilter.alphabetic) {
                              setState(() => _filter = _HomeFilter.alphabetic);
                            }
                            WidgetsBinding.instance.addPostFrameCallback((_) {
                              if (!_homeScroll.hasClients) return;
                              final position = _homeScroll.position;
                              final first = max(
                                0.0,
                                position.maxScrollExtent +
                                    position.viewportDimension -
                                    tracks.length * rowHeight -
                                    12,
                              );
                              _homeScroll.jumpTo(
                                (first + _alphabetIndex[letter]! * rowHeight)
                                    .clamp(0.0, position.maxScrollExtent),
                              );
                            });
                          },
                          child: Center(
                            child: Text(
                              letter,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

enum _HomeFilter {
  all('Todas'),
  recent('Recientes'),
  mostPlayed('Más escuchadas'),
  alphabetic('A–Z');

  const _HomeFilter(this.label);
  final String label;
}

const _accented = 'áéíóúüñàèìòùäëïöâêîôû';
final _accentPattern = RegExp('[$_accented]');
final _querySpaces = RegExp(r'\s+');

String _normalized(String text) {
  const plain = 'aeiouunaeiouaeioaeiou';
  return text.toLowerCase().replaceAllMapped(
    _accentPattern,
    (match) => plain[_accented.indexOf(match[0]!)],
  );
}

class _SongSearch extends SearchDelegate<LocalTrack?> {
  _SongSearch({required this.songs, required this.artwork})
    : super(searchFieldLabel: 'Buscar música');

  final List<LocalTrack> songs;
  final LibraryArtwork artwork;
  late final _entries = [
    for (final track in songs)
      (
        track: track,
        text: _normalized(
          [track.title, track.artist, track.album].nonNulls.join(' '),
        ),
      ),
  ];
  String? _previousQuery;
  List<LocalTrack> _matches = const [];

  List<LocalTrack> _find(String input) {
    final normalized = _normalized(input.trim());
    if (normalized == _previousQuery) return _matches;
    _previousQuery = normalized;
    if (normalized.isEmpty) return _matches = songs;
    final terms = normalized.split(_querySpaces);
    return _matches = [
      for (final entry in _entries)
        if (terms.every(entry.text.contains)) entry.track,
    ];
  }

  @override
  Widget buildLeading(BuildContext context) => IconButton(
    tooltip: 'Cerrar búsqueda',
    icon: const Icon(LucideIcons.arrowLeft),
    onPressed: () => close(context, null),
  );

  @override
  List<Widget> buildActions(BuildContext context) => [
    if (query.isNotEmpty)
      IconButton(
        tooltip: 'Borrar búsqueda',
        icon: const Icon(LucideIcons.x),
        onPressed: () => query = '',
      ),
  ];

  @override
  Widget buildResults(BuildContext context) => buildSuggestions(context);

  @override
  Widget buildSuggestions(BuildContext context) {
    final matches = _find(query);
    if (matches.isEmpty) {
      return const Center(child: Text('No se encontraron canciones.'));
    }
    return InfernoWidth(
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(horizontal: Inferno.gutter),
        itemCount: matches.length,
        itemBuilder: (context, i) {
          final track = matches[i];
          return LibraryTrackTile(
            track: track,
            artwork: artwork.track(track.uri),
            onPlay: () => close(context, track),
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
