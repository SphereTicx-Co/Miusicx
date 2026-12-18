import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import 'playback_controller.dart';

class PlaybackBackdrop extends StatelessWidget {
  const PlaybackBackdrop(this.colors, this.transition, {super.key});
  final List<int> colors;
  final Duration transition;
  @override
  Widget build(BuildContext context) {
    final tint = colors.isEmpty ? Inferno.red : Color(colors.first);
    final accent = colors.length > 1
        ? Color(colors[1])
        : colors.isEmpty
        ? Inferno.orange
        : tint;
    final blend = Color.lerp(tint, accent, .48)!;
    return AnimatedContainer(
      duration: transition,
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(Inferno.background, blend, .29)!,
            Color.lerp(Inferno.background, tint, .40)!,
            Color.lerp(Inferno.background, accent, .18)!,
            Color.lerp(Inferno.background, blend, .31)!,
          ],
          stops: const [0, .30, .67, 1],
        ),
      ),
    );
  }
}

class PlaybackSurface extends StatelessWidget {
  const PlaybackSurface(this.player, {required this.child, super.key});
  final PlaybackController player;
  final Widget child;
  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned.fill(
        child: RepaintBoundary(
          child: ListenableBuilder(
            listenable: player.controls,
            builder: (context, _) {
              final uri = player.state.trackUri;
              return FutureBuilder(
                future: uri == null ? null : player.originalArtwork(uri),
                builder: (context, snapshot) => Stack(
                  fit: StackFit.expand,
                  children: [
                    PlaybackBackdrop(
                      snapshot.data?.colors ?? const [],
                      Inferno.motion(context),
                    ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black87,
                            Colors.black45,
                            Colors.black87,
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
      child,
    ],
  );
}
