import 'package:flutter/widgets.dart';

class SongTitle extends StatefulWidget {
  const SongTitle(
    this.title, {
    super.key,
    required this.trackUri,
    required this.style,
  });

  final String title;
  final String? trackUri;
  final TextStyle? style;

  @override
  State<SongTitle> createState() => _SongTitleState();
}

class _SongTitleState extends State<SongTitle> {
  final _text = TextPainter(maxLines: 1);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    final style = widget.style;
    final fallback = Text(
      title,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
    if (MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      return fallback;
    }
    final defaults = DefaultTextStyle.of(context);
    var effective = defaults.style.merge(style);
    if (MediaQuery.boldTextOf(context)) {
      effective = effective.merge(const TextStyle(fontWeight: FontWeight.bold));
    }
    final painter = _text
      ..text = TextSpan(text: title, style: effective)
      ..textDirection = Directionality.of(context)
      ..textScaler = MediaQuery.textScalerOf(context)
      ..locale = Localizations.maybeLocaleOf(context)
      ..textHeightBehavior = defaults.textHeightBehavior
      ..layout();
    // SliverFillRemaining queries the line height before laying out the row.
    return SizedBox(
      height: painter.height,
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (painter.width <= constraints.maxWidth) return fallback;
          return Semantics(
            label: title,
            child: _ScrollingTitle(
              key: ValueKey((widget.trackUri, title, painter.width)),
              painter: painter,
            ),
          );
        },
      ),
    );
  }
}

class _ScrollingTitle extends StatefulWidget {
  const _ScrollingTitle({super.key, required this.painter});

  final TextPainter painter;

  @override
  State<_ScrollingTitle> createState() => _ScrollingTitleState();
}

class _ScrollingTitleState extends State<_ScrollingTitle>
    with SingleTickerProviderStateMixin {
  static const _speed = 32.0;
  static const _gap = 32.0;
  double get _period => widget.painter.width + _gap;

  late final _motion = AnimationController(vsync: this)
    ..repeat(
      period: Duration(
        microseconds: (_period * Duration.microsecondsPerSecond / _speed)
            .round(),
      ),
    );

  @override
  void dispose() {
    _motion.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      size: Size(double.infinity, widget.painter.height),
      painter: _TitlePainter(widget.painter, _motion, _period),
    ),
  );
}

class _TitlePainter extends CustomPainter {
  _TitlePainter(this.text, this.motion, this.period) : super(repaint: motion);

  final TextPainter text;
  final Animation<double> motion;
  final double period;

  @override
  void paint(Canvas canvas, Size size) {
    final x = -motion.value * period;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    text.paint(canvas, Offset(x, 0));
    if (x + period < size.width) {
      text.paint(canvas, Offset(x + period, 0));
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TitlePainter oldDelegate) => true;
}
