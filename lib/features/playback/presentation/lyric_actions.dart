import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../domain/lyrics.dart';

Future<bool> confirmLyric(
  BuildContext context,
  String title,
  String detail,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class TimeSteps extends StatelessWidget {
  const TimeSteps(this.adjust, {super.key, this.reset});
  final ValueChanged<int> adjust;
  final VoidCallback? reset;
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    children: [
      for (final ms in [-500, -100, 100, 500])
        TextButton(
          style: TextButton.styleFrom(foregroundColor: Inferno.ink),
          onPressed: () => adjust(ms),
          child: Text('${ms > 0 ? "+" : ""}$ms'),
        ),
      if (reset != null)
        TextButton(onPressed: reset, child: const Text('Restablecer')),
    ],
  );
}

Future<LyricStyle?> chooseStyle(BuildContext context, LyricStyle initial) {
  var size = initial.size, bold = initial.bold, center = initial.center;
  return showModalBottomSheet<LyricStyle>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Así se verá tu letra',
                textAlign: center ? TextAlign.center : TextAlign.left,
                style: verseStyle((size: size, bold: bold, center: center)),
              ),
              const SizedBox(height: 18),
              Text('Tamaño · $size'),
              Slider(
                min: 16,
                max: 36,
                divisions: 20,
                value: size.toDouble(),
                onChanged: (n) => update(() => size = n.round()),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Negrita'),
                value: bold,
                onChanged: (v) => update(() => bold = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Centrar versos'),
                value: center,
                onChanged: (v) => update(() => center = v),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, (
                  size: size,
                  bold: bold,
                  center: center,
                )),
                child: const Text('Aplicar a todas las canciones'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

TextStyle verseStyle(LyricStyle style) => Inferno.verse.copyWith(
  fontSize: style.size.toDouble(),
  fontWeight: style.bold ? FontWeight.w600 : FontWeight.w400,
);
