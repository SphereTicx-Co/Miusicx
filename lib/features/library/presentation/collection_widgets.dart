import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../../playback/presentation/playback_controller.dart';
import '../../playback/presentation/playback_cover.dart';
import '../data/library_artwork.dart';
import '../domain/local_track.dart';
import '../domain/library_activity.dart';
import 'selectable_track.dart';
import 'indexed_collection.dart';

String songCount(int count) => count == 1 ? '1 canción' : '$count canciones';
String albumCount(int count) => count == 1 ? '1 álbum' : '$count álbumes';

String? collectionDuration(Iterable<LocalTrack> tracks) {
  var total = Duration.zero;
  for (final track in tracks) {
    final duration = track.duration;
    if (duration == null) return null;
    total += duration;
  }
  return total > Duration.zero ? formatMediaTime(total) : null;
}

String folderCount(int count) => count == 1 ? '1 carpeta' : '$count carpetas';

class CollectionHeader extends StatelessWidget {
  const CollectionHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions,
    this.cover,
    this.titleAlignment = CrossAxisAlignment.start,
    this.coverAlignment = Alignment.centerLeft,
  });

  final String title;
  final String? subtitle;
  final Widget? actions;
  final Widget? cover;
  final Alignment coverAlignment;
  final CrossAxisAlignment titleAlignment;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Inferno.gutter, 9, Inferno.gutter, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (cover case final image?) ...[
          Align(alignment: coverAlignment, child: image),
          const SizedBox(height: 14),
        ],
        Align(
          alignment: titleAlignment == CrossAxisAlignment.center
              ? Alignment.center
              : Alignment.centerLeft,
          child: InfernoHeading(
            title: title,
            subtitle: subtitle,
            centered: titleAlignment == CrossAxisAlignment.center,
          ),
        ),
        if (actions case final controls?) ...[
          const SizedBox(height: 14),
          controls,
        ],
      ],
    ),
  );
}

class CollectionSection extends StatelessWidget {
  const CollectionSection({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(Inferno.gutter, 9, Inferno.gutter, 5),
    child: Semantics(
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
    ),
  );
}

class CollectionCover extends StatelessWidget {
  const CollectionCover({
    super.key,
    this.artwork,
    required this.size,
    this.radius = 12,
    this.decodeToSize = true,
  });

  final Future<Uint8List?>? artwork;
  final double size;
  final double radius;
  final bool decodeToSize;

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List?>(
    future: artwork,
    builder: (context, image) => PlaybackCover(
      bytes: image.data,
      size: size,
      radius: radius,
      decodeToSize: decodeToSize,
    ),
  );
}

void shuffleCollection(PlaybackController playback, List<LocalTrack> tracks) {
  if (tracks.isEmpty) return;
  playback.playQueue(tracks, Random().nextInt(tracks.length), shuffled: true);
}

class CollectionScrollView extends StatelessWidget {
  const CollectionScrollView({
    super.key,
    required this.tracks,
    required this.playback,
    required this.slivers,
    this.controller,
    this.scrollCacheExtent,
    this.keyboardDismissBehavior,
  });
  final List<LocalTrack> tracks;
  final PlaybackController playback;
  final List<Widget> slivers;
  final ScrollController? controller;
  final ScrollCacheExtent? scrollCacheExtent;
  final ScrollViewKeyboardDismissBehavior? keyboardDismissBehavior;
  @override
  Widget build(BuildContext context) => ShuffleOverlay(
    action: tracks.isEmpty ? null : () => shuffleCollection(playback, tracks),
    child: CustomScrollView(
      controller: controller,
      scrollCacheExtent: scrollCacheExtent,
      keyboardDismissBehavior: keyboardDismissBehavior,
      slivers: [
        ...slivers,
        if (tracks.isNotEmpty)
          const SliverToBoxAdapter(child: SizedBox(height: 84)),
      ],
    ),
  );
}

class CollectionPlayButton extends StatelessWidget {
  const CollectionPlayButton({
    super.key,
    required this.tracks,
    required this.playback,
  });
  final List<LocalTrack> tracks;
  final PlaybackController playback;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton.icon(
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 48),
        shape: const StadiumBorder(),
        textStyle: Theme.of(context).textTheme.titleMedium,
      ),
      onPressed: tracks.isEmpty
          ? null
          : () => playback.playQueue(tracks, 0, shuffled: false),
      icon: const Icon(LucideIcons.play, size: 20),
      label: const Text('Reproducir'),
    ),
  );
}

class TrackSelectionButton extends StatelessWidget {
  const TrackSelectionButton(
    this.player,
    this.tracks, {
    super.key,
    this.enabled = true,
  });
  final PlaybackController player;
  final List<LocalTrack> Function() tracks;
  final bool enabled;
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Seleccionar',
    icon: const Icon(LucideIcons.listChecks),
    onPressed: !enabled || player.browseTracks == null
        ? null
        : () {
            final scope = tracks();
            player.browseTracks!(scope, {}, selectionOnly: true);
          },
  );
}

class LibraryTrackTile extends StatelessWidget {
  final List<LocalTrack>? scope;
  final PlaybackController? player;
  const LibraryTrackTile({
    this.scope,
    this.player,
    super.key,
    required this.track,
    this.artwork,
    this.onPlay,
    this.trailing,
    this.compact = false,
    this.menu,
    this.number,
    this.description,
  });

  final LocalTrack? track;
  final Future<Uint8List?>? artwork;
  final VoidCallback? onPlay;
  final Widget? trailing;
  final bool compact;
  final Widget? menu;
  final int? number;
  final String? description;

  @override
  Widget build(BuildContext context) {
    final song = track;
    final rows = scope;
    final open = player?.browseTracks;
    if (song == null || rows == null || open == null) return _content(context);
    return SelectableTrack(
      track: song,
      tracks: rows,
      select: (ids) => open(rows, ids),
      child: _content(context),
    );
  }

  Widget _content(BuildContext context) {
    final song = track;
    final duration = song?.duration;
    if (compact && song != null) {
      final type = Theme.of(context).textTheme;
      return Column(
        children: [
          Expanded(
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: onPlay,
                    child: Row(
                      spacing: 9,
                      children: [
                        CollectionCover(artwork: artwork, size: 42, radius: 7),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                song.title ?? 'Sin título',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.titleMedium,
                              ),
                              Text(
                                song.artist ?? 'Artista desconocido',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.bodyMedium?.copyWith(
                                  color: Inferno.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (duration != null)
                          Text(
                            formatMediaTime(duration),
                            style: type.labelSmall?.copyWith(
                              color: Inferno.muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (menu != null || onPlay != null)
                  SizedBox(
                    width: 48,
                    child:
                        menu ??
                        _trackMenu(context, song, onPlay!, artwork, player),
                  ),
              ],
            ),
          ),
          const Divider(indent: 54),
        ],
      );
    }
    final details = song == null
        ? 'Vuelve a autorizar su carpeta para reproducirla.'
        : '${song.artist ?? 'Artista desconocido'} · ${song.album ?? 'Álbum desconocido'}';
    return Column(
      children: [
        ListTile(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          minTileHeight: 54,
          contentPadding: EdgeInsets.zero,
          onTap: onPlay,
          leading: number == null
              ? CollectionCover(artwork: artwork, size: 42, radius: 7)
              : Text(
                  number.toString().padLeft(2, '0'),
                  style: Theme.of(context).textTheme.labelSmall,
                ),

          title: Text(
            song == null ? 'Canción sin acceso' : (song.title ?? 'Sin título'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          subtitle: Text(
            description ?? details,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          trailing:
              trailing ??
              (duration == null
                  ? null
                  : Text(
                      formatMediaTime(duration),
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: Inferno.muted),
                    )),
        ),
        const Divider(indent: 54),
      ],
    );
  }
}

class CollectionCoverStrip extends StatelessWidget {
  const CollectionCoverStrip({
    super.key,
    this.tracks = const [],
    this.artwork,
    this.onPlay,
    required this.emptyMessage,
  });

  final List<LocalTrack> tracks;
  final LibraryArtwork? artwork;
  final ValueChanged<LocalTrack>? onPlay;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).textTheme;
    final empty = tracks.isEmpty;
    final labels = MediaQuery.textScalerOf(context).scale(28) * 1.45;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          height: empty ? 79 : 91 + labels.ceilToDouble(),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Inferno.gutter),
            itemCount: empty ? 4 : tracks.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, i) {
              if (empty) {
                return const ExcludeSemantics(
                  child: CollectionCover(size: 79, radius: 8),
                );
              }
              final track = tracks[i];
              return SizedBox(
                width: 84,
                child: InkWell(
                  onTap: onPlay == null ? null : () => onPlay!(track),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CollectionCover(
                        size: 84,
                        radius: 8,
                        decodeToSize: true,
                        artwork: artwork?.track(track.uri, sharp: true),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        track.title ?? 'Sin título',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.titleMedium,
                      ),
                      Text(
                        track.artist ?? 'Artista desconocido',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.bodyMedium?.copyWith(color: Inferno.muted),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        if (empty)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              Inferno.gutter,
              6,
              Inferno.gutter,
              4,
            ),
            child: Text(
              emptyMessage,
              style: type.bodyMedium?.copyWith(color: Inferno.muted),
            ),
          ),
      ],
    );
  }
}

Widget _trackMenu(
  BuildContext context,
  LocalTrack track,
  VoidCallback play,
  Future<Uint8List?>? artwork,
  PlaybackController? player,
) => InfernoMenuButton<String>(
  header: InfernoPanelTitle(
    track.title ?? 'Sin título',
    subtitle: [track.artist, track.album].nonNulls.join(' · '),
    leading: CollectionCover(artwork: artwork, size: 60, radius: 10),
  ),
  tooltip: 'Opciones de ${track.title ?? 'canción'}',

  onSelected: (action) {
    if (action == 'delete') {
      player?.songAction?.call(track.uri.toString(), 'delete');
    } else if (action == 'play') {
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
  options: (ctx) => [
    InfernoMenuLabel(
      LucideIcons.play,
      'Reproducir desde aquí',
      onTap: () => Navigator.pop(ctx, 'play'),
    ),
    InfernoMenuLabel(
      LucideIcons.info,
      'Información',
      onTap: () => Navigator.pop(ctx, 'info'),
    ),
    if (player?.songAction != null)
      InfernoMenuLabel(
        LucideIcons.trash2,
        'Eliminar canción',
        onTap: () => Navigator.pop(ctx, 'delete'),
      ),
  ],
);

class CollectionFavorite extends StatelessWidget {
  const CollectionFavorite({
    super.key,
    required this.id,
    required this.activity,
    required this.playback,
  });
  final String id;
  final ValueListenable<LibraryActivity> activity;
  final PlaybackController playback;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: activity,
    builder: (context, data, _) {
      final selected = data.favorites.contains(id);
      return IconButton(
        tooltip: selected ? 'Quitar de favoritos' : 'Marcar como favorito',
        icon: Icon(
          selected ? LucideIcons.heartMinus : LucideIcons.heart,
          color: selected ? Inferno.red : null,
        ),
        onPressed: () async {
          try {
            await playback.favorites([id], !selected);
          } on Exception {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('No se pudo actualizar favoritos.'),
                ),
              );
            }
          }
        },
      );
    },
  );
}
