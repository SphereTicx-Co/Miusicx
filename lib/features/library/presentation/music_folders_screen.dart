import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../../playback/presentation/mini_player.dart';
import '../../playback/presentation/playback_controller.dart';
import '../domain/library_scan.dart';
import '../domain/local_track.dart';
import 'collection_widgets.dart';
import 'library_controller.dart';

class MusicFoldersScreen extends StatelessWidget {
  const MusicFoldersScreen({
    super.key,
    required this.controller,
    this.bottomNavigationBar,
  });

  final LibraryController controller;
  final Widget? bottomNavigationBar;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ajustes')),
    bottomNavigationBar: bottomNavigationBar,
    body: SafeArea(child: MusicFoldersContent(controller: controller)),
  );
}

class MusicFoldersContent extends StatelessWidget {
  const MusicFoldersContent({super.key, required this.controller});

  final LibraryController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, child) {
      final folders = controller.result?.folders ?? const <MusicFolder>[];
      return InfernoWidth(
        child: _FolderList(controller: controller, folders: folders),
      );
    },
  );
}

class _FolderList extends StatelessWidget {
  const _FolderList({required this.controller, required this.folders});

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
    ],
  );
}

class LibraryOverview extends StatelessWidget {
  const LibraryOverview({
    super.key,
    required this.result,
    required this.tracks,
    required this.controller,
    required this.playback,
    this.onFolders,
  });

  final LibraryScan? result;
  final List<LocalTrack> tracks;
  final LibraryController controller;
  final PlaybackController playback;
  final VoidCallback? onFolders;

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

  List<LocalTrack> _favorites() {
    final ids = controller.activity.value.favorites;
    return [
      for (final track in tracks)
        if (ids.contains(track.id)) track,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final typography = Theme.of(context).textTheme;
    final folders = result?.folders.length;
    final songs = result?.tracks.length;
    final activity = controller.activity.value;
    final added = activity.recentlyAdded(tracks);
    final popular = activity.mostPlayed(tracks);
    final favorites = _favorites();
    final artists = <String, ({String name, List<LocalTrack> songs})>{};
    for (final track in tracks) {
      final tag = track.artist?.trim();
      final display =
          tag == null || tag.isEmpty || tag.toLowerCase() == '<unknown>'
          ? 'Artista desconocido'
          : tag;
      artists
          .putIfAbsent(display.toLowerCase(), () => (name: display, songs: []))
          .songs
          .add(track);
    }
    final sortedArtists = artists.values.toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    void openAdded() => _open(
      context,
      'Añadidas recientemente',
      () => controller.activity.value.recentlyAdded(tracks),
    );
    final tiles = <(IconData, String, String?, VoidCallback?)>[
      (
        LucideIcons.folder,
        'Carpetas locales',
        folders == null ? null : folderCount(folders),
        onFolders,
      ),
      (
        LucideIcons.mic,
        'Artistas',
        sortedArtists.length == 1
            ? '1 artista'
            : '${sortedArtists.length} artistas',
        () => Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (context) => Scaffold(
              appBar: AppBar(title: const Text('Artistas')),
              bottomNavigationBar: SafeArea(
                top: false,
                child: MiniPlayer(controller: playback),
              ),
              body: SafeArea(
                child: InfernoWidth(
                  child: sortedArtists.isEmpty
                      ? const Center(
                          child: Text('Aún no hay canciones en la biblioteca.'),
                        )
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(
                            horizontal: Inferno.gutter,
                          ),
                          itemCount: sortedArtists.length,
                          itemBuilder: (context, i) {
                            final artist = sortedArtists[i];
                            return ListTile(
                              leading: const Icon(LucideIcons.mic),
                              title: Text(artist.name),
                              subtitle: Text(songCount(artist.songs.length)),
                              trailing: const Icon(
                                LucideIcons.chevronRight,
                                size: 18,
                              ),
                              onTap: () => _open(
                                context,
                                artist.name,
                                () => artist.songs,
                              ),
                            );
                          },
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
      (
        LucideIcons.chartNoAxesCombined,
        'Más escuchadas',
        songCount(popular.length),
        () => _open(
          context,
          'Más escuchadas',
          () => controller.activity.value.mostPlayed(tracks),
        ),
      ),
      (
        LucideIcons.clock,
        'Añadidas recientemente',
        songCount(added.length),
        openAdded,
      ),
    ];
    return InfernoWidth(
      child: ListView(
        key: const PageStorageKey('library-overview'),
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
          const CollectionSection(title: 'Colecciones inteligentes'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Inferno.gutter),
            child: Material(
              color: Inferno.surface,
              borderRadius: BorderRadius.circular(Inferno.radius),
              child: ListTile(
                leading: const Icon(LucideIcons.heart),
                title: const Text('Favoritas'),
                subtitle: Text(songCount(favorites.length)),
                trailing: const Icon(LucideIcons.chevronRight, size: 18),
                onTap: () => _open(context, 'Favoritas', _favorites),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LibraryTracks extends StatelessWidget {
  const _LibraryTracks({
    required this.title,
    required this.songs,
    required this.activity,
    required this.playback,
  });

  final String title;
  final List<LocalTrack> Function() songs;
  final Listenable activity;
  final PlaybackController playback;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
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
            return CustomScrollView(
              slivers: [
                SliverToBoxAdapter(
                  child: CollectionHeader(
                    title: songCount(tracks.length),
                    actions: CollectionPlayButtons(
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
                      return LibraryTrackTile(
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
