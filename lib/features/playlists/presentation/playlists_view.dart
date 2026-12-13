import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../../library/data/library_artwork.dart';
import '../../library/domain/local_track.dart';
import '../../library/presentation/collection_widgets.dart';
import '../../library/presentation/library_controller.dart';
import '../../playback/presentation/mini_player.dart';
import '../../playback/presentation/playback_controller.dart';
import '../domain/local_playlist.dart';
import 'playlist_controller.dart';
import 'playlist_cover.dart';

class PlaylistsView extends StatelessWidget {
  const PlaylistsView({
    super.key,
    required this.playlists,
    required this.library,
    required this.artwork,
    required this.playback,
    this.detailDock,
    this.onSearch,
  });

  final PlaylistController playlists;
  final LibraryController library;
  final LibraryArtwork artwork;
  final PlaybackController playback;
  final Widget? detailDock;
  final VoidCallback? onSearch;

  void _open(BuildContext context, int id) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PlaylistDetail(
          id: id,
          playlists: playlists,
          library: library,
          artwork: artwork,
          playback: playback,
          dock: detailDock,
          onSearch: onSearch,
        ),
      ),
    );
  }

  Future<void> _create(BuildContext context) async {
    final name = await askPlaylistName(context, title: 'Crear nueva lista');
    if (name == null || !context.mounted) return;
    final id = await playlists.create(name);
    if (id != null && context.mounted) _open(context, id);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: playlists,
    builder: (context, child) {
      final lists = playlists.lists;
      final available = {
        for (final track in library.result?.tracks ?? const <LocalTrack>[])
          track.id: track,
      };
      return InfernoWidth(
        child: CustomScrollView(
          key: const PageStorageKey('playlists'),
          slivers: [
            SliverToBoxAdapter(
              child: CollectionHeader(
                title: 'Listas de reproducción',
                subtitle: playlists.loaded
                    ? '${lists.length == 1 ? '1 lista local' : '${lists.length} listas locales'}'
                          ' · ${songCount(lists.fold(0, (count, list) => count + list.trackIds.length))}'
                    : null,
              ),
            ),
            if (playlists.loaded)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: Material(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(Inferno.radius),
                    ),
                    color: Inferno.surface,
                    child: ListTile(
                      minTileHeight: 70,
                      leading: Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Inferno.selected,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(
                          LucideIcons.plus,
                          size: 21,
                          color: Inferno.red,
                        ),
                      ),
                      title: const Text('Crear nueva lista'),
                      subtitle: const Text('Organiza tus canciones favoritas'),
                      trailing: const Icon(LucideIcons.chevronRight, size: 18),
                      enabled: !playlists.busy,
                      onTap: playlists.busy ? null : () => _create(context),
                    ),
                  ),
                ),
              ),
            if (playlists.busy)
              const SliverToBoxAdapter(
                child: LinearProgressIndicator(
                  semanticsLabel: 'Guardando o cargando listas',
                ),
              ),
            if (playlists.error case final error?)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(Inferno.gutter),
                  child: Wrap(
                    spacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(error),
                      if (!playlists.loaded)
                        TextButton(
                          onPressed: playlists.load,
                          child: const Text('Reintentar'),
                        ),
                    ],
                  ),
                ),
              ),
            if (playlists.loaded && lists.isEmpty)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.all(Inferno.gutter),
                  child: Text('Todavía no hay listas de reproducción.'),
                ),
              ),
            if (lists.isNotEmpty)
              const SliverToBoxAdapter(
                child: CollectionSection(title: 'Tus listas'),
              ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                Inferno.gutter,
                0,
                Inferno.gutter,
                16,
              ),
              sliver: SliverList.builder(
                itemCount: lists.length,
                itemBuilder: (context, index) {
                  final list = lists[index];
                  return Column(
                    children: [
                      ListTile(
                        minTileHeight: 65,
                        contentPadding: EdgeInsets.zero,
                        leading: PlaylistCover(
                          artwork: artwork.playlist(
                            list.id,
                            list.trackIds.map((id) => available[id]).nonNulls,
                          ),
                          size: 51,
                          radius: 8,
                        ),
                        title: Text(
                          list.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(songCount(list.trackIds.length)),
                        trailing: _PlaylistMenu(
                          list: list,
                          enabled: !playlists.busy,
                          onSelected: (action) =>
                              _editPlaylist(context, playlists, list, action),
                        ),
                        onTap: () => _open(context, list.id),
                      ),
                      const Divider(),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}

enum _ListAction { addTracks, rename, delete }

class _PlaylistMenu extends StatelessWidget {
  final LocalPlaylist? list;
  const _PlaylistMenu({
    required this.list,
    required this.enabled,
    required this.onSelected,
    this.addTracks,
  });

  final bool enabled;
  final ValueChanged<_ListAction> onSelected;
  final bool? addTracks;

  @override
  Widget build(BuildContext context) => InfernoMenuButton<_ListAction>(
    tooltip: 'Opciones de la lista',
    enabled: enabled,
    header: InfernoPanelTitle(
      list?.name ?? 'Playlist',
      subtitle: songCount(list?.trackIds.length ?? 0),
      leading: const Icon(LucideIcons.listMusic, size: 28),
    ),
    onSelected: onSelected,
    options: (ctx) => [
      if (addTracks case final canAdd?)
        InfernoMenuLabel(
          LucideIcons.listPlus,
          'Añadir canciones',
          onTap: canAdd
              ? () => Navigator.pop(ctx, _ListAction.addTracks)
              : null,
        ),
      InfernoMenuLabel(
        LucideIcons.pencil,
        'Renombrar',
        onTap: () => Navigator.pop(ctx, _ListAction.rename),
      ),
      InfernoMenuButton.divider,
      InfernoMenuLabel(
        LucideIcons.trash2,
        'Eliminar lista',
        onTap: () => Navigator.pop(ctx, _ListAction.delete),
      ),
    ],
  );
}

Future<bool> _editPlaylist(
  BuildContext context,
  PlaylistController playlists,
  LocalPlaylist list,
  _ListAction action,
) async {
  if (action == _ListAction.rename) {
    final name = await askPlaylistName(
      context,
      title: 'Renombrar lista',
      initial: list.name,
    );
    if (name != null && context.mounted) await playlists.rename(list.id, name);
    return false;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('¿Eliminar esta lista?'),
      content: Text(
        'Se quitará «${list.name}». Los archivos musicales se conservarán.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Eliminar lista'),
        ),
      ],
    ),
  );
  return confirmed == true && context.mounted
      ? playlists.delete(list.id)
      : false;
}

class PlaylistDetail extends StatelessWidget {
  const PlaylistDetail({
    super.key,
    required this.id,
    required this.playlists,
    required this.library,
    required this.artwork,
    required this.playback,
    this.dock,
    this.onSearch,
  });

  final int id;
  final PlaylistController playlists;
  final LibraryController library;
  final LibraryArtwork artwork;
  final PlaybackController playback;
  final Widget? dock;
  final VoidCallback? onSearch;

  Future<void> _addTracks(
    BuildContext context,
    LocalPlaylist list,
    List<LocalTrack> tracks,
  ) async {
    final existing = list.trackIds.toSet();
    final candidates = tracks
        .where((track) => !existing.contains(track.id))
        .toList();
    final chosen = await Navigator.of(context).push<List<String>>(
      MaterialPageRoute(
        builder: (_) => _TrackPicker(tracks: candidates, playback: playback),
      ),
    );
    if (chosen != null && context.mounted) await playlists.add(id, chosen);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([playlists, library]),
    builder: (context, child) {
      final list = playlists.find(id);
      final libraryTracks = library.result?.tracks ?? const <LocalTrack>[];
      final available = {for (final track in libraryTracks) track.id: track};
      final playable =
          list?.trackIds.map((item) => available[item]).nonNulls.toList() ??
          const <LocalTrack>[];
      final editing = list != null && !playlists.busy;
      return Scaffold(
        appBar: AppBar(
          actions: [
            if (onSearch != null)
              IconButton(
                tooltip: 'Buscar música',
                onPressed: () => playback.browseTracks!(playable, {}),
                icon: const Icon(LucideIcons.search),
              ),
            _PlaylistMenu(
              list: list,
              enabled: editing,
              addTracks: !library.busy,
              onSelected: (action) async {
                if (list == null) return;
                if (action == _ListAction.addTracks) {
                  await _addTracks(context, list, libraryTracks);
                  return;
                }
                if (await _editPlaylist(context, playlists, list, action) &&
                    context.mounted) {
                  Navigator.of(context).pop();
                }
              },
            ),
          ],
        ),
        bottomNavigationBar:
            dock ??
            SafeArea(top: false, child: MiniPlayer(controller: playback)),
        body: SafeArea(
          child: list == null
              ? const Center(child: Text('Esta lista ya no existe.'))
              : InfernoWidth(
                  child: CollectionScrollView(
                    tracks: playable,
                    playback: playback,
                    slivers: [
                      SliverToBoxAdapter(
                        child: CollectionHeader(
                          coverAlignment: Alignment.center,
                          title: list.name,
                          subtitle: [
                            'Lista',
                            songCount(list.trackIds.length),
                            if (playable.length == list.trackIds.length)
                              ?collectionDuration(playable),
                          ].join(' · '),
                          cover: PlaylistCover(
                            artwork: artwork.playlist(id, playable),
                            size: 174,
                            radius: 15,
                          ),
                          actions: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              CollectionPlayButton(
                                tracks: playable,
                                playback: playback,
                              ),
                              if (playlists.error case final error?)
                                Text(error),
                            ],
                          ),
                        ),
                      ),
                      if (library.busy)
                        const SliverToBoxAdapter(
                          child: LinearProgressIndicator(
                            semanticsLabel: 'Actualizando canciones',
                          ),
                        ),
                      if (list.trackIds.isEmpty)
                        const SliverToBoxAdapter(
                          child: Padding(
                            padding: EdgeInsets.all(Inferno.gutter),
                            child: Text('La lista está vacía.'),
                          ),
                        ),
                      const SliverToBoxAdapter(
                        child: CollectionSection(title: 'Canciones'),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                        sliver: SliverReorderableList(
                          proxyDecorator: (child, _, _) => Material(
                            color: Inferno.surface,
                            borderRadius: BorderRadius.circular(8),
                            clipBehavior: Clip.antiAlias,
                            child: child,
                          ),
                          itemCount: list.trackIds.length,
                          onReorderItem: (from, to) {
                            if (editing) playlists.reorder(id, from, to);
                          },
                          itemBuilder: (context, index) {
                            final trackId = list.trackIds[index];
                            final track = available[trackId];
                            return LibraryTrackTile(
                              scope: playable,
                              player: playback,
                              key: ValueKey(trackId),
                              track: track,
                              artwork: track == null
                                  ? null
                                  : artwork.track(track.uri),
                              onPlay: track == null
                                  ? null
                                  : () => playback.playQueue(
                                      playable,
                                      playable.indexOf(track),
                                      shuffled: false,
                                    ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ReorderableDragStartListener(
                                    index: index,
                                    enabled: editing,
                                    child: const Tooltip(
                                      message:
                                          'Arrastrar para cambiar el orden',
                                      child: SizedBox(
                                        width: 48,
                                        height: 48,
                                        child: Icon(LucideIcons.gripVertical),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip:
                                        'Quitar ${track?.title ?? 'canción'} de la lista',
                                    onPressed: editing
                                        ? () => playlists.remove(id, trackId)
                                        : null,
                                    icon: const Icon(LucideIcons.x, size: 19),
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
        ),
      );
    },
  );
}

class _TrackPicker extends StatefulWidget {
  const _TrackPicker({required this.tracks, required this.playback});

  final List<LocalTrack> tracks;
  final PlaybackController playback;

  @override
  State<_TrackPicker> createState() => _TrackPickerState();
}

class _TrackPickerState extends State<_TrackPicker> {
  final _selected = <String>{};
  var _query = '';

  @override
  Widget build(BuildContext context) {
    final matches = _query.isEmpty
        ? widget.tracks
        : widget.tracks
              .where(
                (track) =>
                    '${track.title ?? ''} ${track.artist ?? ''} ${track.album ?? ''}'
                        .toLowerCase()
                        .contains(_query),
              )
              .toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Añadir canciones')),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            MiniPlayer(controller: widget.playback),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: FilledButton(
                onPressed: _selected.isEmpty
                    ? null
                    : () => Navigator.pop(context, _selected.toList()),
                child: Text(
                  _selected.isEmpty
                      ? 'Añadir'
                      : 'Añadir ${songCount(_selected.length)}',
                ),
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: InfernoWidth(
          child: Column(
            children: [
              if (widget.tracks.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: TextField(
                    onChanged: (value) =>
                        setState(() => _query = value.trim().toLowerCase()),
                    decoration: const InputDecoration(
                      labelText: 'Filtrar canciones',
                      prefixIcon: Icon(LucideIcons.search),
                    ),
                  ),
                ),
              Expanded(
                child: matches.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(20),
                        child: Text(
                          widget.tracks.isEmpty
                              ? 'No hay canciones nuevas disponibles para añadir.'
                              : 'No se encontraron coincidencias.',
                        ),
                      )
                    : ListView.builder(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        itemCount: matches.length,
                        itemBuilder: (_, index) {
                          final track = matches[index];
                          return CheckboxListTile(
                            value: _selected.contains(track.id),
                            title: Text(
                              track.title ?? 'Sin título',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              track.artist ?? 'Artista desconocido',
                            ),
                            onChanged: (checked) => setState(() {
                              if (checked == true) {
                                _selected.add(track.id);
                              } else {
                                _selected.remove(track.id);
                              }
                            }),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<String?> askPlaylistName(
  BuildContext context, {
  required String title,
  String initial = '',
}) {
  var name = initial;
  return showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        void submit(String value) {
          if (value.trim().isNotEmpty) Navigator.pop(context, value.trim());
        }

        return AlertDialog(
          title: Text(title),
          content: TextFormField(
            initialValue: initial,
            autofocus: true,
            maxLength: 80,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: 'Nombre'),
            onChanged: (value) => update(() => name = value),
            onFieldSubmitted: submit,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: name.trim().isEmpty ? null : () => submit(name),
              child: const Text('Guardar'),
            ),
          ],
        );
      },
    ),
  );
}
