import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';

class PlaybackCover extends StatelessWidget {
  const PlaybackCover({
    super.key,
    required this.bytes,
    required this.size,
    required this.radius,
    this.decodeToSize = false,
  });

  final Uint8List? bytes;
  final double size;
  final double radius;
  final bool decodeToSize;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final fallback = Center(
      child: Image.asset(
        Inferno.mark,
        width: size * 0.52,
        height: size * 0.52,
        excludeFromSemantics: true,
      ),
    );
    final image = bytes;
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ColoredBox(
          color: colors.surface,
          child: image == null
              ? fallback
              : Image(
                  gaplessPlayback: true,
                  image: decodeToSize
                      ? ResizeImage(
                          MemoryImage(image),
                          width: (size * MediaQuery.devicePixelRatioOf(context))
                              .ceil(),
                          height:
                              (size * MediaQuery.devicePixelRatioOf(context))
                                  .ceil(),
                          policy: ResizeImagePolicy.fit,
                        )
                      : MemoryImage(image),
                  fit: BoxFit.cover,
                  excludeFromSemantics: true,
                  errorBuilder: (context, error, stackTrace) => fallback,
                ),
        ),
      ),
    );
  }
}
