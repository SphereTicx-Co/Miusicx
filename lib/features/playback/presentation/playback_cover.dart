import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';

class PlaybackCover extends StatelessWidget {
  const PlaybackCover({
    super.key,
    required this.bytes,
    required this.size,
    required this.radius,
    this.original = false,
    this.decodeToSize = false,
  });

  final Uint8List? bytes;
  final double size;
  final double radius;
  final bool original;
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
              : original
              ? _OriginalCoverImage(
                  bytes: image,
                  size: size,
                  fallback: fallback,
                )
              : Image(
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

class _OriginalCoverImage extends StatefulWidget {
  const _OriginalCoverImage({
    required this.bytes,
    required this.size,
    required this.fallback,
  });

  final Uint8List bytes;
  final double size;
  final Widget fallback;

  @override
  State<_OriginalCoverImage> createState() => _OriginalCoverImageState();
}

class _OriginalCoverImageState extends State<_OriginalCoverImage> {
  ResizeImage? _provider;

  @override
  Widget build(BuildContext context) {
    final pixels = (widget.size * MediaQuery.devicePixelRatioOf(context))
        .ceil();
    final previous = _provider;
    final source = MemoryImage(widget.bytes);
    if (previous?.width != pixels || previous?.imageProvider != source) {
      previous?.evict();
      _provider = ResizeImage(
        source,
        width: pixels,
        height: pixels,
        policy: ResizeImagePolicy.fit,
      );
    }
    return Image(
      image: _provider!,
      fit: BoxFit.contain,
      excludeFromSemantics: true,
      errorBuilder: (_, _, _) => widget.fallback,
    );
  }

  @override
  void dispose() {
    _provider?.evict();
    super.dispose();
  }
}
