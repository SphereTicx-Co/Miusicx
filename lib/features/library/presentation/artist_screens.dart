import 'dart:async';

import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../../albums/domain/music_album.dart';
import '../../playback/presentation/playback_controller.dart';
import '../../playback/presentation/playback_cover.dart';
import '../data/artist_portraits.dart';
import '../domain/library_activity.dart';
import '../domain/library_catalog.dart';
import '../domain/local_track.dart';
import 'collection_widgets.dart';
import 'library_search.dart' show normalizeLibraryText;

enum _ArtistSort {
  all('Todos'),
  alphabetic('A–Z'),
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
  final _portraits = const ArtistPortraits();
  int _portraitRevision = 0;

  Future<void> _showPortraitSettings() async {
    try {
      final enabled = await _portraits.downloadsEnabled();
      if (!mounted) return;
      final selected = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Imágenes de artistas'),
          content: const Text(
            'Miusicx consulta el nombre del artista en Wikimedia cuando hay '
            'Internet y guarda los retratos verificados para verlos sin conexión.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(!enabled),
              child: Text(
                enabled ? 'Desactivar descargas' : 'Activar descargas',
              ),
            ),
          ],
        ),
      );
      if (selected == null || !mounted) return;
      await _portraits.setDownloadsEnabled(selected);
      if (mounted) setState(() => _portraitRevision++);
    } on Exception {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo cambiar la descarga de imágenes.'),
        ),
      );
    }
  }

  final _scroll = ScrollController();
  late final _alphabetic = [
    for (final artist in widget.catalog.artists)
      (key: normalizeLibraryText(artist.name), artist: artist),
  ]..sort((a, b) => a.key.compareTo(b.key));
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
    if (_sort == _ArtistSort.all || _sort == _ArtistSort.alphabetic) {
      return [for (final entry in _alphabetic) entry.artist];
    }
    final ranked =
        [
          for (final (index, entry) in _alphabetic.indexed)
            (
              index: index,
              artist: entry.artist,
              score: _score(entry.artist, activity),
            ),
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
      final letters = <String, int>{};
      if (_sort == _ArtistSort.all || _sort == _ArtistSort.alphabetic) {
        for (final (index, entry) in _alphabetic.indexed) {
          final match = RegExp(r'^[a-z]').stringMatch(entry.key);
          letters.putIfAbsent(match?.toUpperCase() ?? '#', () => index);
        }
      }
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
              tooltip: 'Imágenes de artistas',
              onPressed: _showPortraitSettings,
              icon: const Icon(LucideIcons.image, size: 21),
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
                      : Row(
                          children: [
                            Expanded(
                              child: ListView.builder(
                                controller: _scroll,
                                scrollCacheExtent:
                                    const ScrollCacheExtent.pixels(0),
                                padding: const EdgeInsets.only(
                                  left: Inferno.gutter,
                                  right: 6,
                                ),
                                itemExtent: extent,
                                itemCount: artists.length,
                                itemBuilder: (context, index) {
                                  final artist = artists[index];
                                  return ListTile(
                                    contentPadding: EdgeInsets.zero,
                                    leading: _ArtistPortraitCover(
                                      key: ValueKey((
                                        artist.name,
                                        _portraitRevision,
                                      )),
                                      name: artist.name,
                                      portraits: _portraits,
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
                            if (letters.length > 1)
                              SizedBox(
                                width: 48,
                                child: ListView(
                                  children: [
                                    for (final entry in letters.entries)
                                      TextButton(
                                        style: TextButton.styleFrom(
                                          padding: EdgeInsets.zero,
                                        ),
                                        onPressed: () {
                                          if (!_scroll.hasClients) return;
                                          _scroll.jumpTo(
                                            (entry.value * extent).clamp(
                                              0.0,
                                              _scroll.position.maxScrollExtent,
                                            ),
                                          );
                                        },
                                        child: Text(entry.key),
                                      ),
                                  ],
                                ),
                              ),
                          ],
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

class _ArtistPortraitCover extends StatefulWidget {
  const _ArtistPortraitCover({
    super.key,
    required this.name,
    required this.portraits,
  });

  final String name;
  final ArtistPortraits portraits;

  @override
  State<_ArtistPortraitCover> createState() => _ArtistPortraitCoverState();
}

class _ArtistPortraitCoverState extends State<_ArtistPortraitCover> {
  Timer? _dwell;
  ArtistPortrait? _portrait;
  late String _name;

  @override
  void initState() {
    super.initState();
    _request();
  }

  @override
  void didUpdateWidget(_ArtistPortraitCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.name != oldWidget.name) _request();
  }

  void _request() {
    _dwell?.cancel();
    final name = _name = widget.name;
    _portrait = widget.portraits.cached(name);
    if (_portrait != null) return;
    _dwell = Timer(const Duration(milliseconds: 350), () async {
      try {
        final portrait = await widget.portraits.portrait(name);
        if (mounted && _name == name && portrait != null) {
          setState(() => _portrait = portrait);
        }
      } on Exception {
        // Keep the default artwork if the Android channel is unavailable.
      }
    });
  }

  @override
  void dispose() {
    _dwell?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final portrait = _portrait;
    if (portrait == null) return const CollectionCover(size: 46, radius: 23);
    return IconButton(
      tooltip: 'Créditos de la imagen de ${widget.name}',
      onPressed: () => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(widget.name),
          content: SingleChildScrollView(
            child: SelectableText(
              [
                if (portrait.credit.isNotEmpty) portrait.credit,
                '${portrait.license} · Miniatura recortada',
                portrait.source,
              ].join('\n\n'),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cerrar'),
            ),
          ],
        ),
      ),
      padding: EdgeInsets.zero,
      icon: PlaybackCover(
        bytes: portrait.bytes,
        size: 46,
        radius: 23,
        decodeToSize: true,
      ),
    );
  }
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
          IconButton(
            tooltip: 'Buscar música',
            onPressed: widget.onSearch,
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
              return CustomScrollView(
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
                      cover: CollectionCover(
                        artwork: artwork.album(('artist', artist.name), tracks),
                        size: 138,
                        radius: 69,
                      ),
                      actions: CollectionPlayButtons(
                        tracks: tracks,
                        playback: widget.playback,
                        paired: true,
                        primaryLabel: 'Reproducir',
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
          track: track,
          artwork: widget.playback.libraryArtwork.track(track.uri),
          onPlay: () => widget.playback.playQueue(tracks, i, shuffled: false),
        );
      },
    ),
  );
}
