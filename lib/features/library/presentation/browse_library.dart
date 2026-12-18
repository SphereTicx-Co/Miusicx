import 'dart:convert';

import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../../playback/data/android_playback.dart';
import '../../playback/presentation/playback_controller.dart';
import '../../playback/presentation/song_tools.dart';
import '../../playlists/presentation/playlist_controller.dart';
import '../../playlists/presentation/playlist_cover.dart';
import '../domain/library_catalog.dart';
import '../domain/library_scan.dart';
import '../domain/local_track.dart';
import 'collection_widgets.dart';

class BrowseLibrary extends StatefulWidget {
  const BrowseLibrary({
    super.key,
    required this.folders,
    required this.catalog,
    required this.roots,
    required this.playback,
    required this.playlists,
    required this.dock,
  });
  final bool folders;
  final LibraryCatalog catalog;
  final List<MusicFolder> roots;
  final PlaybackController playback;
  final PlaylistController playlists;
  final Widget dock;
  @override
  State<BrowseLibrary> createState() => _BrowseLibraryState();
}

class _BrowseLibraryState extends State<BrowseLibrary> {
  static const engine = AndroidPlayback();
  final path = <String>[];
  late IndexedFolder root;
  late List<MapEntry<String, MusicGenre>> genres;
  bool recursive = false;
  bool loading = false;

  void _index() {
    if (widget.folders) {
      root = IndexedFolder.build({
        for (final folder in widget.roots) folder.uri.toString(): folder.name,
      }, widget.catalog.tracks);
    } else {
      genres = widget.catalog.genres.entries.toList();
      if (!widget.catalog.genres.containsKey(path.firstOrNull)) path.clear();
    }
  }

  @override
  void initState() {
    super.initState();
    _index();
    if (widget.folders) {
      loading = true;
      _restore();
    }
  }

  @override
  void didUpdateWidget(BrowseLibrary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.catalog != widget.catalog) _index();
  }

  Future<void> _restore() async {
    try {
      final saved = await engine.lastFolder();
      if (saved != null && mounted) {
        path.addAll((jsonDecode(saved) as List).whereType<String>());
      }
    } on Exception {
      path.clear();
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _navigate([String? id]) async {
    setState(() {
      recursive = false;
      if (id == null) {
        path.removeLast();
      } else {
        path.add(id);
      }
    });
    if (widget.folders) {
      try {
        await engine.rememberFolder(jsonEncode(path));
      } on Exception {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('No se pudo guardar la ubicación.')),
          );
        }
      }
    }
  }

  Widget _menu(List<LocalTrack> tracks) => InfernoMenuButton<String>(
    header: InfernoPanelTitle(
      tracks.length == 1
          ? tracks.first.title ?? 'Sin título'
          : songCount(tracks.length),
      leading: const Icon(LucideIcons.listMusic),
    ),
    tooltip: 'Opciones de ${songCount(tracks.length)}',
    options: (ctx) => [
      InfernoMenuLabel(
        LucideIcons.listMusic,
        'Añadir a la cola',
        onTap: () => Navigator.pop(ctx, 'queue'),
      ),
      InfernoMenuLabel(
        LucideIcons.listPlus,
        'Añadir a playlist',
        onTap: () => Navigator.pop(ctx, 'list'),
      ),
      if (tracks.length == 1)
        InfernoMenuLabel(
          LucideIcons.trash2,
          'Eliminar canción',
          onTap: () => Navigator.pop(ctx, 'delete'),
        ),
    ],
    onSelected: (action) async {
      if (action == 'delete') {
        await widget.playback.songAction?.call(
          tracks.single.uri.toString(),
          'delete',
        );
        return;
      }
      if (action == 'queue') {
        await widget.playback.append(tracks);
        return;
      }
      try {
        if (!widget.playlists.loaded) await widget.playlists.load();
        if (mounted) {
          await choosePlaylist(
            context,
            widget.playlists,
            tracks.map((t) => t.id).toList(),
          );
        }
      } on StateError catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(error.message)));
        }
      }
    },
  );

  Widget _genreTile(MapEntry<String, MusicGenre> entry) {
    final genre = entry.value;
    return ListTile(
      key: ValueKey(entry.key),
      leading: PlaylistCover(
        artwork: widget.playback.libraryArtwork.artist(
          'genre:${entry.key}',
          genre.songs,
        ),
        size: 52,
        radius: 10,
      ),
      title: Text(genre.name),
      subtitle: Text(
        '${songCount(genre.songs.length)} · ${albumCount(genre.albums)}',
      ),
      trailing: const Icon(LucideIcons.chevronRight, size: 18),
      onTap: () => _navigate(entry.key),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return Scaffold(
        bottomNavigationBar: widget.dock,
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    IndexedFolder? node;
    final names = <String>[];
    if (widget.folders) {
      node = root;
      for (final id in path) {
        final child = node!.children[id];
        if (child == null) break;
        names.add(child.name);
        node = child;
      }
      path.length = names.length;
    }
    final index = !widget.folders && path.isEmpty;
    final genre = widget.folders
        ? null
        : widget.catalog.genres[path.firstOrNull];
    final direct = genre?.songs ?? node?.songs ?? const <LocalTrack>[];
    final children = node?.ordered ?? const <MapEntry<String, IndexedFolder>>[];
    final songs = node != null && (recursive || path.isEmpty)
        ? node.subtree
        : direct;
    final title = genre?.name ?? node?.name ?? 'Géneros';
    return PopScope(
      canPop: path.isEmpty,
      onPopInvokedWithResult: (popped, result) {
        if (!popped && path.isNotEmpty) _navigate();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(
            onPressed: () {
              if (path.isEmpty) {
                Navigator.pop(context);
              } else {
                _navigate();
              }
            },
          ),
          title: Text(widget.folders ? 'Carpetas' : 'Géneros'),
          actions: [
            IconButton(
              tooltip: 'Buscar y filtrar',
              icon: const Icon(LucideIcons.search),
              onPressed: () => widget.playback.browseTracks!(
                index ? widget.catalog.tracks : songs,
                {},
                hidePlayback: widget.folders && path.isEmpty,
              ),
            ),
            if (songs.isNotEmpty) _menu(songs),
          ],
        ),
        bottomNavigationBar: widget.dock,
        body: SafeArea(
          child: InfernoWidth(
            child: CollectionScrollView(
              tracks: widget.folders && path.isEmpty ? const [] : songs,
              playback: widget.playback,
              key: PageStorageKey(jsonEncode(path)),
              slivers: [
                if (index)
                  SliverList.builder(
                    itemCount: genres.length,
                    itemBuilder: (_, i) => _genreTile(genres[i]),
                  )
                else ...[
                  SliverToBoxAdapter(
                    child: CollectionHeader(
                      title: title,
                      subtitle: [
                        if (names.isNotEmpty) names.join(' / '),
                        if (node != null) folderCount(children.length),
                        songCount(songs.length),
                        if (genre != null) albumCount(genre.albums),
                      ].join(' · '),
                      actions: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (path.isNotEmpty && children.isNotEmpty)
                            SwitchListTile.adaptive(
                              contentPadding: EdgeInsets.zero,
                              title: const Text('Incluir subcarpetas'),
                              value: recursive,
                              onChanged: (v) => setState(() => recursive = v),
                            ),
                          if (songs.isNotEmpty &&
                              (!widget.folders || path.isNotEmpty))
                            CollectionPlayButton(
                              tracks: songs,
                              playback: widget.playback,
                            ),
                        ],
                      ),
                    ),
                  ),
                  SliverList.builder(
                    itemCount: children.length,
                    itemBuilder: (_, i) {
                      final entry = children[i];
                      final folder = entry.value;
                      return ListTile(
                        leading: const Icon(
                          LucideIcons.folder,
                          color: Inferno.red,
                        ),
                        title: Text(folder.name),
                        subtitle: Text(
                          '${folderCount(folder.children.length)} · ${songCount(folder.subtree.length)}',
                        ),
                        trailing: const Icon(
                          LucideIcons.chevronRight,
                          size: 18,
                        ),
                        onTap: () => _navigate(entry.key),
                      );
                    },
                  ),
                  if (path.isNotEmpty)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: Inferno.gutter,
                      ),
                      sliver: SliverList.builder(
                        itemCount: songs.length,
                        itemBuilder: (_, i) {
                          final song = songs[i];
                          return LibraryTrackTile(
                            scope: songs,
                            player: widget.playback,
                            key: ValueKey(song.id),
                            track: song,
                            artwork: widget.playback.libraryArtwork.track(
                              song.uri,
                            ),
                            trailing: _menu([song]),
                            onPlay: () => widget.playback.playQueue(
                              songs,
                              i,
                              shuffled: false,
                            ),
                          );
                        },
                      ),
                    ),
                ],
                if (index ? genres.isEmpty : songs.isEmpty && children.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Text('No hay canciones indexadas aquí.'),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
