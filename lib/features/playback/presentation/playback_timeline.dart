import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import 'playback_controller.dart';

class PlaybackTimeline extends StatefulWidget {
  const PlaybackTimeline({
    super.key,
    required this.controller,
    this.format = formatMediaTime,
  });

  final PlaybackController controller;
  final String Function(Duration) format;

  @override
  State<PlaybackTimeline> createState() => _PlaybackTimelineState();
}

class _PlaybackTimelineState extends State<PlaybackTimeline> {
  double? _drag;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: ListenableBuilder(
      listenable: widget.controller,
      builder: (context, child) {
        final state = widget.controller.state;
        final maximum = state.duration.inMilliseconds.toDouble();
        final position = (_drag ?? state.position.inMilliseconds.toDouble())
            .clamp(0.0, maximum);
        final enabled = state.canSeek;
        final timeStyle = Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: Inferno.muted);
        return Column(
          children: [
            Semantics(
              label: 'Posición de reproducción',
              child: Slider(
                padding: const EdgeInsets.symmetric(horizontal: 0),
                value: position,
                max: maximum == 0 ? 1 : maximum,
                onChanged: enabled
                    ? (value) => setState(() => _drag = value)
                    : null,
                onChangeEnd: enabled
                    ? (value) {
                        widget.controller.seek(
                          Duration(milliseconds: value.round()),
                        );
                        setState(() => _drag = null);
                      }
                    : null,
                semanticFormatterCallback: (value) =>
                    widget.format(Duration(milliseconds: value.round())),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  widget.format(Duration(milliseconds: position.round())),
                  style: timeStyle,
                ),
                Text(
                  maximum == 0 ? '—' : widget.format(state.duration),
                  style: timeStyle,
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
