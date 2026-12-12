import 'package:flutter/foundation.dart';
import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';

class InfernoWordmark extends StatelessWidget {
  const InfernoWordmark({super.key});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Image.asset(
        Inferno.mark,
        width: 25,
        height: 25,
        excludeFromSemantics: true,
      ),
      const SizedBox(width: 8),
      const Flexible(
        child: Text('Miusicx', maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
    ],
  );
}

class InfernoWidth extends StatelessWidget {
  const InfernoWidth({
    super.key,
    required this.child,
    this.maxWidth = Inferno.maxWidth,
  });

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

String formatMediaTime(Duration duration) {
  final hours = duration.inHours;
  final parts = duration.inMinutes % 60;
  final minutes = hours > 0
      ? parts.toString().padLeft(2, '0')
      : parts.toString();
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
}

class InfernoHeading extends StatelessWidget {
  const InfernoHeading({
    super.key,
    required this.title,
    this.subtitle,
    this.centered = false,
  });

  final String title;
  final String? subtitle;
  final bool centered;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: centered
        ? CrossAxisAlignment.center
        : CrossAxisAlignment.start,
    children: [
      Semantics(
        header: true,
        child: Text(
          title,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: Theme.of(context).textTheme.headlineMedium
              ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.65),
        ),
      ),
      if (subtitle case final text?) ...[
        const SizedBox(height: 3),
        Text(
          text,
          textAlign: centered ? TextAlign.center : TextAlign.start,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: Inferno.muted),
        ),
      ],
    ],
  );
}

class InfernoBackdrop extends StatelessWidget {
  const InfernoBackdrop({super.key, this.artwork});

  final Uint8List? artwork;

  @override
  Widget build(BuildContext context) {
    final bytes = artwork;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (bytes != null)
              Opacity(
                opacity: 0.31,
                child: Image.memory(
                  bytes,
                  cacheWidth: 16,
                  cacheHeight: 16,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => const SizedBox.shrink(),
                ),
              ),
            const CustomPaint(painter: InfernoRibbons()),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0x080D0909),
                    Color(0x300D0909),
                    Inferno.background,
                  ],
                  stops: [0, 0.62, 1],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class InfernoRibbons extends CustomPainter {
  const InfernoRibbons({this.color, this.accent});

  final Color? color;
  final Color? accent;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bounds = Offset.zero & size;
    final wave = Path()
      ..moveTo(0, h * .88)
      ..cubicTo(w * .26, h * .91, w * .47, h * .20, w * .70, h * .37)
      ..cubicTo(w * .83, h * .44, w * .92, h * .77, w, h * .35)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      wave,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [
            color?.withValues(alpha: .34) ?? const Color(0x56FF3030),
            color?.withValues(alpha: .42) ?? const Color(0x6BC62919),
            color?.withValues(alpha: .03) ?? const Color(0x06180A09),
          ],
          stops: const [0, .48, 1],
        ).createShader(bounds),
    );
    final crest = Path()
      ..moveTo(0, h)
      ..cubicTo(w * .3, h * .98, w * .50, h * .42, w * .72, h * .57)
      ..cubicTo(w * .84, h * .60, w * .93, h * .79, w, h * .64);
    canvas.drawPath(
      crest,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            accent?.withValues(alpha: .76) ?? const Color(0xD6FF7849),
            color?.withValues(alpha: .30) ?? const Color(0x4DFF3030),
          ],
        ).createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(InfernoRibbons oldDelegate) =>
      color != oldDelegate.color || accent != oldDelegate.accent;
}

enum InfernoDestination { home, albums, playlists, library }

class InfernoDock extends StatelessWidget {
  const InfernoDock({
    super.key,
    required this.miniPlayer,
    required this.selected,
    required this.onDestination,
  });

  final Widget miniPlayer;
  final InfernoDestination selected;
  final ValueChanged<InfernoDestination> onDestination;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    maintainBottomViewPadding: true,
    child: InfernoWidth(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          miniPlayer,
          Material(
            color: Inferno.panel,
            shape: const Border(top: BorderSide(color: Inferno.rule)),
            child: Row(
              children: [
                _Destination(
                  icon: LucideIcons.house,
                  label: 'Inicio',
                  selected: selected == InfernoDestination.home,
                  onTap: () => onDestination(InfernoDestination.home),
                ),
                _Destination(
                  icon: LucideIcons.disc,
                  label: 'Álbumes',
                  selected: selected == InfernoDestination.albums,
                  onTap: () => onDestination(InfernoDestination.albums),
                ),
                _Destination(
                  icon: LucideIcons.listMusic,
                  label: 'Listas',
                  selected: selected == InfernoDestination.playlists,
                  onTap: () => onDestination(InfernoDestination.playlists),
                ),
                _Destination(
                  icon: LucideIcons.library,
                  label: 'Biblioteca',
                  selected: selected == InfernoDestination.library,
                  onTap: () => onDestination(InfernoDestination.library),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _Destination extends StatelessWidget {
  const _Destination({
    required this.icon,
    required this.label,
    this.selected = false,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Inferno.red : Inferno.muted;
    return Expanded(
      child: Semantics(
        selected: selected,
        enabled: selected || onTap != null,
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Container(
            constraints: const BoxConstraints(minHeight: 50),
            padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: color),
                const SizedBox(height: 3),
                Text(
                  label,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class InfernoMenuLabel extends StatelessWidget {
  const InfernoMenuLabel(this.icon, this.label, {super.key});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 12,
    children: [
      Icon(icon, size: 18),
      Flexible(
        child: Text(
          label,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w500,
            color: DefaultTextStyle.of(context).style.color,
          ),
        ),
      ),
    ],
  );
}
