import 'dart:async';
import 'dart:math';
import 'dart:typed_data';

import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../../albums/domain/music_album.dart';
import '../../albums/presentation/albums_view.dart';
import '../../playback/presentation/playback_controller.dart';
import '../../playlists/domain/local_playlist.dart';
import '../../playlists/presentation/playlist_cover.dart';
import '../../playlists/presentation/playlist_controller.dart';
import '../domain/library_catalog.dart';
import '../domain/local_track.dart';
import 'artist_cover.dart';
import 'track_filters.dart';
import 'library_controller.dart';
import 'collection_widgets.dart';

final _querySpaces = RegExp(r'\s+');

class LibrarySearch extends StatefulWidget {
  const LibrarySearch({
    super.key,
    required this.catalog,
    required this.library,
    required this.albums,
    required this.playlists,
    required this.playback,
    required this.dock,
    required this.onSettings,
    required this.onAlbum,
    required this.onArtist,
    required this.onPlaylist,
  });

  final LibraryCatalog catalog;
  final LibraryController library;
  final List<MusicAlbum> albums;
  final PlaylistController playlists;
  final PlaybackController playback;
  final Widget dock;
  final VoidCallback onSettings;
  final ValueChanged<MusicAlbum> onAlbum;
  final ValueChanged<LibraryArtist> onArtist;
  final ValueChanged<LocalPlaylist> onPlaylist;

  @override
  State<LibrarySearch> createState() => _LibrarySearchState();
}

class _LibrarySearchState extends State<LibrarySearch> {
  final _criteria = TrackFilters();
  TrackIndex? _indexData;
  int _revision = 0;
  bool _loading = false;
  Future<void> _openFilters() async {
    _focus.unfocus();
    _applyQuery();
    if (_indexData == null) {
      setState(() => _loading = true);
      try {
        while (mounted) {
          final revision = _revision;
          final data = await buildTrackIndex(
            widget.catalog.tracks,
            widget.library,
            widget.playlists,
          );
          if (!mounted) return;
          if (revision == _revision) {
            _indexData = data;
            break;
          }
        }
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    }
    if (!mounted) return;
    await _criteria.show(context, _indexData!, _filtersChanged, search: true);
  }

  void _filtersChanged() {
    if (!mounted) return;
    _resetScroll();
    setState(_updateSongs);
  }

  final _input = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  List<LocalTrack> _songsShown = const [];
  late final _songs = _index(
    widget.catalog.tracks,
    (track) => [track.title, track.artist, track.album].nonNulls.join(' '),
  );
  late final _albums = _index(
    widget.albums,
    (album) => [album.title, album.artist].nonNulls.join(' '),
  );
  late final _artists = _index(widget.catalog.artists, (artist) => artist.name);
  late final _tracksById = {
    for (final track in widget.catalog.tracks) track.id: track,
  };
  List<LocalPlaylist>? _listSource;
  List<({LocalPlaylist item, String text})> _lists = const [];
  String? _query;
  List<LocalTrack> _matchedSongs = const [];
  List<MusicAlbum> _matchedAlbums = const [];
  List<LibraryArtist> _matchedArtists = const [];
  List<LocalPlaylist> _matchedLists = const [];

  List<({T item, String text})> _index<T>(
    List<T> items,
    String Function(T) label,
  ) => [
    for (final item in items)
      (item: item, text: normalizeLibraryText(label(item))),
  ];

  final _albumImages = <AlbumKey, Future<Uint8List?>>{};

  Future<Uint8List?> _albumImage(MusicAlbum album) {
    final cached = _albumImages[album.key];
    if (cached != null) return cached;
    if (_albumImages.length >= 16) _albumImages.remove(_albumImages.keys.first);
    final artwork = widget.playback.libraryArtwork;
    return _albumImages[album.key] = Future.microtask(
      () => artwork.album(album.key, album.tracks),
    );
  }

  Timer? _debounce;
  String _term = '';

  @override
  void initState() {
    super.initState();
    widget.playlists.addListener(_listsChanged);
    widget.library.activity.addListener(_activityChanged);
    _match('');
  }

  void _activityChanged() {
    if (_criteria.order != SongOrder.all || _criteria.active.isNotEmpty) {
      setState(_updateSongs);
    }
  }

  void _listsChanged() {
    _revision++;
    setState(() => _match(_term));
    if (_indexData != null) {
      final revision = _revision;
      buildTrackIndex(
        widget.catalog.tracks,
        widget.library,
        widget.playlists,
      ).then((data) {
        if (mounted && revision == _revision) {
          setState(() {
            _indexData = data;
            _updateSongs();
          });
        }
      });
    }
  }

  void _applyQuery() {
    _debounce?.cancel();
    if (_term == _input.text.trim()) return;
    _resetScroll();
    setState(() {
      _term = _input.text.trim();
      _match(_term);
    });
  }

  void _match(String query) {
    final normalized = normalizeLibraryText(query.trim());
    final source = widget.playlists.lists;
    if (_query == normalized && identical(_listSource, source)) return;
    if (!identical(_listSource, source)) {
      _listSource = source;
      _lists = _index(source, (list) => list.name);
    }
    _query = normalized;
    if (normalized.isEmpty) {
      _matchedSongs = widget.catalog.tracks;
      _matchedAlbums = widget.albums;
      _matchedArtists = widget.catalog.artists;
      _matchedLists = source;
      _updateSongs();
      return;
    }
    final terms = normalized.split(_querySpaces);
    List<T> find<T>(List<({T item, String text})> entries) => [
      for (final entry in entries)
        if (terms.every(entry.text.contains)) entry.item,
    ];
    _matchedSongs = find(_songs);
    _matchedAlbums = find(_albums);
    _matchedArtists = find(_artists);
    _matchedLists = find(_lists);
    _updateSongs();
  }

  void _updateSongs() {
    if (!_criteria.shows(SearchType.songs) || _matchedSongs.isEmpty) {
      _songsShown = const [];
      return;
    }
    final activity = widget.library.activity.value;
    final collections = widget.catalog.collections(activity);
    final source = switch (_criteria.order) {
      SongOrder.all => _matchedSongs,
      SongOrder.recent => collections.recent,
      SongOrder.popular => collections.popular,
    };
    final matches = _criteria.active.isEmpty
        ? null
        : _criteria.matcher(_indexData!, activity.favorites);
    final restrict = _criteria.order != SongOrder.all && _term.isNotEmpty
        ? _matchedSongs.toSet()
        : null;
    if (matches == null && restrict == null) {
      _songsShown = source;
      return;
    }
    _songsShown = [
      for (final t in source)
        if ((restrict == null || restrict.contains(t)) &&
            (matches == null || matches(_positions[t.id]!, t)))
          t,
    ];
  }

  late final _positions = {
    for (final (i, t) in widget.catalog.tracks.indexed) t.id: i,
  };

  void _resetScroll() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    widget.library.activity.removeListener(_activityChanged);
    widget.playlists.removeListener(_listsChanged);
    _input.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _term;
    final shows = _criteria.shows;
    final songs = _songsShown;
    final ranked = _criteria.order != SongOrder.all;
    final albums = shows(SearchType.albums)
        ? _matchedAlbums
        : const <MusicAlbum>[];
    final artists = shows(SearchType.artists)
        ? _matchedArtists
        : const <LibraryArtist>[];
    final lists = shows(SearchType.lists)
        ? _matchedLists
        : const <LocalPlaylist>[];
    final count = songs.length + albums.length + artists.length + lists.length;
    final artwork = widget.playback.libraryArtwork;
    final preview = albums.isNotEmpty || artists.isNotEmpty || lists.isNotEmpty
        ? min(4, songs.length)
        : songs.length;
    final height =
        56.0 + max(0.0, MediaQuery.textScalerOf(context).scale(28) - 28);
    Widget songTile(BuildContext context, int i) {
      final track = songs[i];
      return SizedBox(
        height: height,
        child: LibraryTrackTile(
          scope: songs,
          player: widget.playback,
          compact: true,
          track: track,
          artwork: artwork.track(track.uri),
          onPlay: () {
            FocusScope.of(context).unfocus();
            widget.playback.playQueue(songs, i, shuffled: false);
          },
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        centerTitle: true,
        title: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: TextField(
            controller: _input,
            focusNode: _focus,
            textAlignVertical: TextAlignVertical.center,
            textInputAction: TextInputAction.search,
            style: Theme.of(context).textTheme.bodyMedium,
            onChanged: (_) {
              _debounce?.cancel();
              if (_input.text.trim().isEmpty) return _applyQuery();
              setState(() {});
              _debounce = Timer(const Duration(milliseconds: 160), _applyQuery);
            },
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: Inferno.surface,
              hintText: 'Buscar música',
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              prefixIcon: const Icon(LucideIcons.search, size: 18),
              prefixIconConstraints: const BoxConstraints(minWidth: 40),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide.none,
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: const BorderSide(color: Inferno.red),
              ),
              suffixIconConstraints: const BoxConstraints.tightFor(
                width: 44,
                height: 40,
              ),
              suffixIcon: _input.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Borrar búsqueda',
                      onPressed: () {
                        _input.clear();
                        _applyQuery();
                      },
                      icon: const Icon(LucideIcons.x, size: 18),
                    ),
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Filtros',
            icon: Icon(
              LucideIcons.slidersHorizontal,
              color: _criteria.isFiltered ? Inferno.red : null,
            ),
            onPressed: _loading ? null : _openFilters,
          ),
          IconButton(
            tooltip: 'Ajustes',
            onPressed: widget.onSettings,
            icon: const Icon(LucideIcons.settings, size: 20),
          ),
        ],
      ),
      bottomNavigationBar: widget.dock,
      body: SafeArea(
        child: InfernoWidth(
          child: CollectionScrollView(
            tracks: const [],
            playback: widget.playback,
            controller: _scroll,
            scrollCacheExtent: const ScrollCacheExtent.pixels(100),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              if (_loading)
                const SliverToBoxAdapter(child: LinearProgressIndicator()),
              if (query.isEmpty &&
                  count == 0 &&
                  (!shows(SearchType.lists) ||
                      (!widget.playlists.busy &&
                          widget.playlists.error == null)))
                const SliverToBoxAdapter(
                  child: CollectionSection(
                    title: 'No hay elementos en esta categoría.',
                  ),
                ),
              if (query.isNotEmpty)
                SliverToBoxAdapter(
                  child: CollectionHeader(
                    title: 'Resultados para «$query»',
                    subtitle: count == 1
                        ? '1 resultado encontrado'
                        : '$count resultados encontrados',
                  ),
                ),
              if (shows(SearchType.lists) &&
                  (widget.playlists.busy || widget.playlists.error != null))
                SliverToBoxAdapter(
                  child: widget.playlists.busy
                      ? const Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: Inferno.gutter,
                          ),
                          child: Text('Cargando listas…'),
                        )
                      : TextButton(
                          onPressed: widget.playlists.load,
                          child: Text('${widget.playlists.error} Reintentar'),
                        ),
                ),
              _section(
                ranked ? _criteria.order.label : 'Canciones',
                preview,
                songTile,
              ),
              if (albums.isNotEmpty) ...[
                const SliverToBoxAdapter(
                  child: CollectionSection(title: 'Álbumes'),
                ),
                if (_criteria.type == SearchType.albums)
                  albumSliver(
                    context,
                    albums.length,
                    (_, i) => AlbumTile(
                      album: albums[i],
                      artwork: artwork,
                      onOpen: (album) =>
                          _open(context, () => widget.onAlbum(album)),
                    ),
                  )
                else
                  SliverToBoxAdapter(
                    child: SizedBox(
                      height: max(
                        68.0,
                        MediaQuery.textScalerOf(context).scale(40) + 24,
                      ),
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(
                          horizontal: Inferno.gutter,
                        ),
                        itemCount: albums.length,
                        itemExtent: 224,
                        itemBuilder: (context, i) {
                          final album = albums[i];
                          return ListTile(
                            contentPadding: const EdgeInsets.only(right: 12),
                            leading: CollectionCover(
                              artwork: _albumImage(album),
                              size: 44,
                              radius: 8,
                            ),
                            title: Text(
                              album.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              [
                                album.artist,
                                songCount(album.tracks.length),
                              ].nonNulls.join(' · '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            onTap: () =>
                                _open(context, () => widget.onAlbum(album)),
                          );
                        },
                      ),
                    ),
                  ),
              ],
              _section('Artistas', artists.length, (context, i) {
                final artist = artists[i];
                return ListTile(
                  leading: ArtistCover(artist: artist, artwork: artwork),
                  title: Text(artist.name),
                  subtitle: Text(songCount(artist.songs.length)),
                  onTap: () => _open(context, () => widget.onArtist(artist)),
                );
              }),
              _section('Listas', lists.length, (context, i) {
                final list = lists[i];
                return ListTile(
                  leading: PlaylistCover(
                    artwork: artwork.playlist(
                      list.id,
                      list.trackIds.map((id) => _tracksById[id]).nonNulls,
                    ),
                    size: 44,
                    radius: 8,
                  ),
                  title: Text(list.name),
                  subtitle: Text(songCount(list.trackIds.length)),
                  onTap: () => _open(context, () => widget.onPlaylist(list)),
                );
              }),
              if (preview < songs.length)
                _section(
                  'Más canciones',
                  songs.length - preview,
                  (context, i) => songTile(context, i + preview),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context, VoidCallback action) {
    FocusScope.of(context).unfocus();
    action();
  }

  Widget _section(String title, int count, IndexedWidgetBuilder item) =>
      SliverMainAxisGroup(
        slivers: [
          if (count > 0)
            SliverToBoxAdapter(child: CollectionSection(title: title)),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: Inferno.gutter),
            sliver: SliverList.builder(itemCount: count, itemBuilder: item),
          ),
        ],
      );
}
