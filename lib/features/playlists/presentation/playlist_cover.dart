import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../playback/presentation/playback_cover.dart';

class PlaylistCover extends StatelessWidget {
  const PlaylistCover({
    super.key,
    required this.artwork,
    required this.size,
    required this.radius,
  });

  final Future<List<Uint8List>> artwork;
  final double size;
  final double radius;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<Uint8List>>(
    future: artwork,
    builder: (context, snapshot) {
      final covers = snapshot.data ?? const <Uint8List>[];
      if (covers.length < 2) {
        return PlaybackCover(
          bytes: covers.firstOrNull,
          size: size,
          radius: radius,
          decodeToSize: true,
        );
      }
      const gap = 2.0;
      final tile = (size - gap) / 2;
      Widget cover(int index) => PlaybackCover(
        bytes: index < covers.length ? covers[index] : null,
        size: tile,
        radius: 0,
        decodeToSize: true,
      );
      return ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ColoredBox(
          color: Inferno.background,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: gap,
            children: [
              for (var row = 0; row < 2; row++)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: gap,
                  children: [cover(row * 2), cover(row * 2 + 1)],
                ),
            ],
          ),
        ),
      );
    },
  );
}
