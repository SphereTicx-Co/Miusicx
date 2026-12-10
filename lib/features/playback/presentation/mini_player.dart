import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import 'now_playing_screen.dart';
import 'playback_controller.dart';
import 'playback_cover.dart';

class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key, required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller.controls,
    builder: (context, child) {
      final state = controller.state;
      final error = controller.error;
      if (!state.hasTrack && error == null) return const SizedBox.shrink();

      final typography = Theme.of(context).textTheme;
      return InfernoWidth(
        child: Material(
          color: Inferno.surface,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: InkWell(
                      onTap: state.hasTrack
                          ? () => Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) =>
                                    NowPlayingScreen(controller: controller),
                              ),
                            )
                          : null,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          Inferno.gutter,
                          7,
                          4,
                          7,
                        ),
                        child: Row(
                          spacing: 9,
                          children: [
                            PlaybackCover(
                              bytes: controller.artwork,
                              size: 41,
                              radius: 7,
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    state.title ??
                                        (state.hasTrack
                                            ? 'Sin título'
                                            : 'Reproducción'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: typography.titleMedium,
                                  ),
                                  Text(
                                    error ??
                                        (state.artist ?? 'Artista desconocido'),
                                    maxLines: error == null ? 1 : 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: typography.bodyMedium?.copyWith(
                                      color: Inferno.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (state.hasTrack) ...[
                    PlaybackToggle(controller: controller),
                    IconButton(
                      tooltip: 'Canción siguiente',
                      onPressed: state.canNext ? controller.next : null,
                      icon: const Icon(LucideIcons.skipForward, size: 18),
                    ),
                    const SizedBox(width: 4),
                  ],
                ],
              ),
              if (state.hasTrack)
                RepaintBoundary(
                  child: ListenableBuilder(
                    listenable: controller,
                    builder: (context, _) {
                      final current = controller.state;
                      final total = current.duration.inMilliseconds;
                      return LinearProgressIndicator(
                        value: total > 0
                            ? (current.position.inMilliseconds / total).clamp(
                                0.0,
                                1.0,
                              )
                            : 0.0,
                        color: Inferno.red,
                        backgroundColor: Inferno.track,
                        borderRadius: BorderRadius.zero,
                        minHeight: 2,
                        semanticsLabel: 'Progreso',
                        semanticsValue: total > 0
                            ? '${formatMediaTime(current.position)} de ${formatMediaTime(current.duration)}'
                            : null,
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      );
    },
  );
}
