import '../../albums/domain/music_album.dart';
import '../../playlists/presentation/playlist_controller.dart';
import '../domain/library_activity.dart';

import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../../playback/presentation/mini_player.dart';
import '../../playback/presentation/playback_queue_sheet.dart';
import '../../playback/presentation/playback_controller.dart';
import '../domain/library_scan.dart';
import '../domain/library_catalog.dart';
import '../domain/local_track.dart';
import 'cache_settings.dart';
import '../../playback/data/music_lookup.dart';
import '../../playback/data/android_playback.dart';
import 'collection_widgets.dart';
import 'library_controller.dart';

class MusicFoldersScreen extends StatelessWidget {
  const MusicFoldersScreen({
    super.key,
    required this.controller,
    this.bottomNavigationBar,
    this.onCacheCleared,
  });

  final LibraryController controller;
  final Widget? bottomNavigationBar;
  final VoidCallback? onCacheCleared;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ajustes')),
    bottomNavigationBar: bottomNavigationBar,
    body: SafeArea(
      child: MusicFoldersContent(
        controller: controller,
        onCacheCleared: onCacheCleared,
      ),
    ),
  );
}

class MusicFoldersContent extends StatelessWidget {
  const MusicFoldersContent({
    super.key,
    required this.controller,
    this.onCacheCleared,
  });
  final VoidCallback? onCacheCleared;

  final LibraryController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, child) {
      final folders = controller.result?.folders ?? const <MusicFolder>[];
      return InfernoWidth(
        child: _FolderList(
          controller: controller,
          folders: folders,
          onCacheCleared: onCacheCleared,
        ),
      );
    },
  );
}

class _FolderList extends StatelessWidget {
  const _FolderList({
    required this.controller,
    required this.folders,
    this.onCacheCleared,
  });
  final VoidCallback? onCacheCleared;

  final LibraryController controller;
  final List<MusicFolder> folders;

  @override
  Widget build(BuildContext context) => CustomScrollView(
    key: const PageStorageKey('settings-folders'),
    slivers: [
      SliverToBoxAdapter(
        child: CollectionHeader(
          title: 'Carpetas musicales',
          subtitle: folderCount(folders.length),
          actions: LayoutBuilder(
            builder: (context, constraints) {
              final typography = Theme.of(context).textTheme;
              final actions = [
                (
                  LucideIcons.folderPlus,
                  'Añadir carpeta',
                  controller.addFolder,
                ),
                (LucideIcons.refreshCw, 'Volver a escanear', controller.scan),
              ];
              final sideBySide =
                  constraints.maxWidth >= 260 &&
                  MediaQuery.textScalerOf(context).scale(15) <= 22;
              return Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  for (final (icon, label, onTap) in actions)
                    SizedBox(
                      width: sideBySide
                          ? (constraints.maxWidth - 10) / 2
                          : constraints.maxWidth,
                      child: Material(
                        color: Inferno.surface,
                        borderRadius: BorderRadius.circular(Inferno.radius),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: controller.busy ? null : onTap,
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  icon,
                                  size: 20,
                                  color: controller.busy
                                      ? Inferno.muted
                                      : Inferno.red,
                                ),
                                const SizedBox(height: 9),
                                Text(label, style: typography.titleMedium),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
      if (controller.error case final error?)
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.all(Inferno.gutter),
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        ),
      if (controller.busy)
        const SliverToBoxAdapter(
          child: LinearProgressIndicator(
            semanticsLabel: 'Actualizando carpetas',
          ),
        ),
      if (folders.isEmpty && !controller.busy)
        const SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.all(Inferno.gutter),
            child: Text('Aún no has añadido carpetas.'),
          ),
        ),
      if (folders.isNotEmpty)
        SliverToBoxAdapter(
          child: CollectionSection(
            title: 'Carpetas locales · ${folders.length}',
          ),
        ),
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        sliver: SliverList.builder(
          itemCount: folders.length,
          itemBuilder: (context, index) {
            final folder = folders[index];
            final status = switch (folder.status) {
              FolderStatus.ready => null,
              FolderStatus.partial => 'No se pudo leer toda la carpeta.',
              FolderStatus.unavailable =>
                'Sin acceso. Vuelve a añadir la carpeta.',
            };
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: Inferno.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(Inferno.radius),
                ),
                child: ListTile(
                  minTileHeight: 60,
                  leading: const Icon(LucideIcons.folder, color: Inferno.red),
                  title: Text(folder.name),
                  subtitle: status == null ? null : Text(status),
                  trailing: IconButton(
                    tooltip: 'Quitar ${folder.name}',
                    onPressed: controller.busy
                        ? null
                        : () => controller.removeFolder(folder.uri),
                    icon: const Icon(LucideIcons.x),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      const SliverToBoxAdapter(child: _ShuffleSettings()),
      const SliverToBoxAdapter(child: _OfflineSetting()),
      SliverToBoxAdapter(child: CacheSettings(onCleared: onCacheCleared)),
    ],
  );
}

class LibraryOverview extends StatelessWidget {
  const LibraryOverview({
    super.key,
    required this.result,
    required this.catalog,
    required this.controller,
    required this.playback,
    this.onFolders,
    required this.onArtists,
    required this.onGenres,
    required this.playlists,
    required this.onArtist,
    required this.onAlbum,
    required this.onPlaylist,
  });

  final LibraryScan? result;
  final LibraryCatalog catalog;
  final LibraryController controller;
  final PlaybackController playback;
  final VoidCallback? onFolders;
  final VoidCallback onArtists;
  final VoidCallback onGenres;
  final PlaylistController playlists;
  final ValueChanged<LibraryArtist> onArtist;
  final ValueChanged<MusicAlbum> onAlbum;
  final ValueChanged<int> onPlaylist;

  void _favorites(BuildContext context) {
    final ids = controller.activity.value.favorites;
    final items = <(IconData, String, VoidCallback)>[
      for (final artist in catalog.artists)
        if (ids.contains('artist:${artist.name.toLowerCase()}'))
          (LucideIcons.mic, artist.name, () => onArtist(artist)),
      for (final album in MusicAlbum.group(catalog.tracks))
        if (ids.contains(MusicAlbum.favoriteId(album.key)))
          (
            LucideIcons.disc3,
            '${album.title} · ${album.artist ?? "Sin artista"}',
            () => onAlbum(album),
          ),
      for (final list in playlists.lists)
        if (list.favorite)
          (LucideIcons.listMusic, list.name, () => onPlaylist(list.id)),
    ];
    void songs() => _open(context, 'Favoritas', () => _collections.favorites);
    if (items.isEmpty) {
      songs();
      return;
    }
    items.insert(0, (LucideIcons.heart, 'Canciones favoritas', songs));
    showInfernoPanel<void>(
      context,
      builder: (ctx) => ListView.builder(
        shrinkWrap: true,
        itemCount: items.length,
        itemBuilder: (_, i) {
          final (icon, title, open) = items[i];
          return InfernoMenuLabel(
            icon,
            title,
            onTap: () {
              Navigator.pop(ctx);
              open();
            },
          );
        },
      ),
    );
  }

  void _open(
    BuildContext context,
    String title,
    List<LocalTrack> Function() songs,
  ) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _LibraryTracks(
          title: title,
          songs: songs,
          activity: controller.activity,
          playback: playback,
        ),
      ),
    );
  }

  LibraryCollections get _collections =>
      catalog.collections(controller.activity.value);

  @override
  Widget build(BuildContext context) {
    final typography = Theme.of(context).textTheme;
    final folders = result?.folders.length;
    final songs = result?.tracks.length;
    final collections = _collections;
    final added = collections.added;
    final sortedArtists = catalog.artists;
    void openAdded() =>
        _open(context, 'Añadidas recientemente', () => _collections.added);
    final tiles = <(IconData, String, String?, VoidCallback?)>[
      (
        LucideIcons.folder,
        'Carpetas',
        folders == null ? null : folderCount(folders),
        onFolders,
      ),
      (
        LucideIcons.mic,
        'Artistas',
        sortedArtists.length == 1
            ? '1 artista'
            : '${sortedArtists.length} artistas',
        onArtists,
      ),
      (
        LucideIcons.tag,
        'Géneros',
        catalog.genres.length == 1
            ? '1 género'
            : '${catalog.genres.length} géneros',
        onGenres,
      ),
      (
        LucideIcons.chartNoAxesCombined,
        'Más escuchadas',
        songCount(collections.popular.length),
        () => _open(context, 'Más escuchadas', () => _collections.popular),
      ),
      (
        LucideIcons.clock,
        'Historial',
        songCount(collections.recent.length),
        () => _open(context, 'Historial', () => _collections.recent),
      ),
      (
        LucideIcons.history,
        'Tiempo escuchado',
        formatMediaTime(
          Duration(
            milliseconds: collections.activity.listened.values.fold<int>(
              0,
              (a, b) => a + b,
            ),
          ),
        ),
        () => _open(context, 'Estadísticas', () => _collections.popular),
      ),
    ];
    return InfernoWidth(
      child: ListView(
        key: const PageStorageKey('library-overview'),
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          CollectionHeader(
            title: 'Biblioteca',
            subtitle: songs == null
                ? 'Tu colección local'
                : 'Tu colección local · ${songCount(songs)}',
            actions: Column(
              spacing: 10,
              children: [
                for (var row = 0; row < tiles.length; row += 2)
                  IntrinsicHeight(
                    child: Row(
                      spacing: 10,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (icon, title, subtitle, onTap)
                            in tiles.skip(row).take(2))
                          Expanded(
                            child: Semantics(
                              button: true,
                              enabled: onTap != null,
                              child: Material(
                                color: Inferno.surface,
                                borderRadius: BorderRadius.circular(
                                  Inferno.radius,
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: onTap,
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Icon(
                                          icon,
                                          size: 20,
                                          color: Inferno.red,
                                        ),
                                        const SizedBox(height: 10),
                                        Text(
                                          title,
                                          style: typography.titleMedium,
                                        ),
                                        Text(
                                          subtitle ?? '—',
                                          style: typography.labelSmall
                                              ?.copyWith(color: Inferno.muted),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Inferno.gutter),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Añadidas recientemente'),
              trailing: const Icon(LucideIcons.chevronRight, size: 18),
              onTap: openAdded,
            ),
          ),
          CollectionCoverStrip(
            tracks: added.take(12).toList(),
            artwork: playback.libraryArtwork,
            emptyMessage: 'Aún no hay canciones añadidas.',
            onPlay: (track) => playback.playQueue(
              added,
              added.indexOf(track),
              shuffled: false,
            ),
          ),
          if (!playback.state.hasTrack)
            ListTile(
              leading: const Icon(LucideIcons.listMusic),
              title: const Text('Colas de reproducción'),
              onTap: () => showPlaybackQueue(
                context,
                playback,
                footer: SafeArea(
                  top: false,
                  child: MiniPlayer(controller: playback),
                ),
              ),
            ),
          const CollectionSection(title: 'Colecciones inteligentes'),
          if (catalog.duplicates.isNotEmpty)
            ListTile(
              leading: const Icon(LucideIcons.copy),
              title: const Text('Posibles duplicados'),
              subtitle: Text(songCount(catalog.duplicates.length)),
              onTap: () => _open(
                context,
                'Posibles duplicados',
                () => catalog.duplicates,
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Inferno.gutter),
            child: Material(
              color: Inferno.surface,
              borderRadius: BorderRadius.circular(Inferno.radius),
              child: ListTile(
                leading: const Icon(LucideIcons.heart),
                title: const Text('Favoritas'),
                subtitle: Text(songCount(collections.favorites.length)),
                trailing: const Icon(LucideIcons.chevronRight, size: 18),
                onTap: () => _favorites(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LibraryTracks extends StatelessWidget {
  bool get _hasSelection =>
      const {'Historial', 'Estadísticas', 'Más escuchadas'}.contains(title);
  const _LibraryTracks({
    required this.title,
    required this.songs,
    required this.activity,
    required this.playback,
  });

  final String title;
  final List<LocalTrack> Function() songs;
  final ValueNotifier<LibraryActivity> activity;
  final PlaybackController playback;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: [
        if (_hasSelection) TrackSelectionButton(playback, songs),
        IconButton(
          tooltip: 'Buscar y filtrar',
          icon: const Icon(LucideIcons.search),
          onPressed: () =>
              playback.browseTracks!(songs(), {}, hidePlayback: _hasSelection),
        ),
      ],
    ),
    bottomNavigationBar: SafeArea(
      top: false,
      child: MiniPlayer(controller: playback),
    ),
    body: SafeArea(
      child: InfernoWidth(
        child: ListenableBuilder(
          listenable: activity,
          builder: (context, _) {
            final tracks = songs();
            if (tracks.isEmpty) {
              return const Center(
                child: Text('Aún no hay canciones en esta colección.'),
              );
            }
            return CollectionScrollView(
              tracks: tracks,
              playback: playback,
              slivers: [
                SliverToBoxAdapter(
                  child: CollectionHeader(
                    title: songCount(tracks.length),
                    actions: CollectionPlayButton(
                      tracks: tracks,
                      playback: playback,
                    ),
                  ),
                ),
                SliverPadding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Inferno.gutter,
                  ),
                  sliver: SliverList.builder(
                    itemCount: tracks.length,
                    itemBuilder: (context, i) {
                      final track = tracks[i];
                      String? description;
                      if (title == 'Historial') {
                        final date = DateTime.fromMillisecondsSinceEpoch(
                          activity.value.tracks[track.id]!.played!,
                        );
                        final local = MaterialLocalizations.of(context);
                        description =
                            '${local.formatShortDate(date)} · ${local.formatTimeOfDay(TimeOfDay.fromDateTime(date))}';
                      } else if (title == 'Estadísticas') {
                        final data = activity.value;
                        description =
                            '${data.tracks[track.id]?.plays ?? 0} reproducciones · ${formatMediaTime(Duration(milliseconds: data.listened[track.id] ?? 0))}';
                      }
                      if (title == 'Posibles duplicados') {
                        final document = track.uri.pathSegments.last;
                        return ListTile(
                          title: Text(track.title ?? 'Sin título'),
                          subtitle: Text('$document · ${track.size} bytes'),
                          leading: const Icon(LucideIcons.play),
                          onTap: () =>
                              playback.playQueue(tracks, i, shuffled: false),
                        );
                      }
                      return LibraryTrackTile(
                        scope: tracks,
                        description: description,
                        player: playback,
                        key: ValueKey(track.id),
                        track: track,
                        artwork: playback.libraryArtwork.track(track.uri),
                        onPlay: () =>
                            playback.playQueue(tracks, i, shuffled: false),
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _ShuffleSettings extends StatefulWidget {
  const _ShuffleSettings();
  @override
  State<_ShuffleSettings> createState() => _ShuffleSettingsState();
}

class _ShuffleSettingsState extends State<_ShuffleSettings> {
  static const engine = AndroidPlayback();
  bool? dynamicMode;
  bool saving = false;
  @override
  void initState() {
    super.initState();
    _update();
  }

  Future<void> _update([bool? next]) async {
    setState(() => saving = true);
    try {
      if (next != null) await engine.setDynamic(next);
      final value = next ?? await engine.dynamicMode();
      if (mounted) setState(() => dynamicMode = value);
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo acceder al modo aleatorio.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      const CollectionSection(title: 'Modo aleatorio'),
      for (final mode in [true, false])
        ListTile(
          leading: Icon(
            dynamicMode == mode ? LucideIcons.circleCheck : LucideIcons.circle,
            color: dynamicMode == mode ? Inferno.red : Inferno.muted,
          ),
          selected: dynamicMode == mode,
          title: Text(mode ? 'Dinámico' : 'Clásico'),
          subtitle: Text(
            mode
                ? 'Anterior vuelve al historial. Siguiente elige de nuevo.'
                : 'Mantiene el mismo orden mezclado.',
          ),
          onTap: saving ? null : () => _update(mode),
        ),
    ],
  );
}

class _OfflineSetting extends StatefulWidget {
  const _OfflineSetting();
  @override
  State<_OfflineSetting> createState() => _OfflineSettingState();
}

class _OfflineSettingState extends State<_OfflineSetting> {
  bool? enabled;
  @override
  void initState() {
    super.initState();
    read();
  }

  Future<void> read() async {
    try {
      final value = await MusicLookup.offline();
      if (mounted) setState(() => enabled = value);
    } on Exception {
      return;
    }
  }

  @override
  Widget build(BuildContext context) => SwitchListTile(
    title: const Text('Modo sin conexión'),
    subtitle: const Text('Bloquea búsquedas y descargas de imágenes y letras.'),
    value: enabled ?? true,
    onChanged: enabled == null
        ? null
        : (value) async {
            try {
              await MusicLookup.setOffline(value);
              if (mounted) setState(() => enabled = value);
            } on Exception {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('No se pudo cambiar el modo de conexión.'),
                  ),
                );
              }
            }
          },
  );
}
