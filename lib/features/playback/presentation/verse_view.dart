import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:lucide_flutter/lucide_flutter.dart';

import '../../../app/theme/app_theme.dart';
import '../domain/lyrics.dart';
import 'playback_controller.dart';
import 'lyric_actions.dart';

class VerseView extends StatefulWidget {
  const VerseView(
    this.player,
    this.timeline, {
    super.key,
    this.delay = 0,
    this.style = defaultLyrics,
  });
  final PlaybackController player;
  final Timeline timeline;
  final int delay;
  final LyricStyle style;
  @override
  State<VerseView> createState() => _VerseState();
}

class _VerseState extends State<VerseView> {
  final scroll = ScrollController();
  final active = ValueNotifier(-1);
  bool manual = false;
  Timer? resume;
  double height = 0;
  LyricStyle? lastStyle;
  void recover() {
    resume?.cancel();
    if (manual) setState(() => manual = false);
    follow();
  }

  void waitForIdle() {
    resume?.cancel();
    resume = Timer(const Duration(seconds: 5), recover);
  }

  final offsets = <double>[0];
  double width = 0;
  TextScaler? scaler;
  late TextStyle style;
  @override
  void initState() {
    super.initState();
    widget.player.addListener(tick);
    tick();
  }

  @override
  void didUpdateWidget(VerseView old) {
    super.didUpdateWidget(old);
    tick();
  }

  @override
  void dispose() {
    widget.player.removeListener(tick);
    resume?.cancel();
    scroll.dispose();
    active.dispose();
    super.dispose();
  }

  void tick() {
    final next = widget.timeline.active(
      widget.player.state.position.inMilliseconds - widget.delay,
    );
    if (active.value == next) return;
    active.value = next;
    if (!manual) follow();
  }

  double extent(int i) {
    while (offsets.length <= i + 1) {
      final v = widget.timeline.lines[offsets.length - 1];
      final painter = TextPainter(
        text: TextSpan(text: v.text.isEmpty ? '♪' : v.text, style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler!,
      )..layout(maxWidth: width);
      offsets.add(offsets.last + painter.height.ceil() + 26);
      painter.dispose();
    }
    return offsets[i + 1] - offsets[i];
  }

  void follow() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !scroll.hasClients || manual) return;
      final i = active.value;
      final target = i < 0
          ? 0.0
          : extent(i) / 2 +
                offsets[i] -
                scroll.position.viewportDimension * .11;
      final end = target.clamp(0.0, scroll.position.maxScrollExtent);
      if (MediaQuery.disableAnimationsOf(context) ||
          (scroll.offset - end).abs() > scroll.position.viewportDimension * 3) {
        scroll.jumpTo(end);
      } else {
        scroll.animateTo(
          end,
          duration: const Duration(milliseconds: 360),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context);
      if (width != box.maxWidth - 48 ||
          scale != scaler ||
          height != box.maxHeight ||
          widget.style != lastStyle) {
        width = (box.maxWidth - 48).clamp(1.0, double.infinity);
        scaler = scale;
        lastStyle = widget.style;
        height = box.maxHeight;
        style = verseStyle(widget.style);
        offsets
          ..clear()
          ..add(0);
        follow();
      }
      final sync = widget.timeline.indices.isNotEmpty;
      return Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (sync &&
                  (n is ScrollStartNotification && n.dragDetails != null ||
                      n is ScrollUpdateNotification && n.dragDetails != null)) {
                resume?.cancel();
                if (!manual) setState(() => manual = true);
              }
              if (manual && n is ScrollEndNotification) waitForIdle();
              return false;
            },
            child: ListView.builder(
              controller: scroll,
              padding: EdgeInsets.fromLTRB(
                24,
                box.maxHeight * (sync ? .32 : .08),
                24,
                box.maxHeight * (sync ? .65 : .08),
              ),
              itemCount: widget.timeline.lines.length,
              itemExtentBuilder: (i, _) =>
                  i < widget.timeline.lines.length ? extent(i) : null,
              itemBuilder: (_, i) {
                final verse = widget.timeline.lines[i];
                return ValueListenableBuilder(
                  valueListenable: active,
                  builder: (_, index, _) => InkWell(
                    onTap: verse.ms == null
                        ? null
                        : () {
                            resume?.cancel();
                            if (manual) setState(() => manual = false);
                            active.value = i;
                            widget.player.seek(
                              Duration(
                                milliseconds: (verse.ms! + widget.delay).clamp(
                                  0,
                                  2147483647,
                                ),
                              ),
                            );
                            follow();
                          },
                    child: Align(
                      alignment: widget.style.center
                          ? Alignment.center
                          : Alignment.centerLeft,
                      child: AnimatedDefaultTextStyle(
                        duration: Inferno.motion(context),
                        style: style.copyWith(
                          color: !sync || index == i
                              ? Inferno.ink
                              : Inferno.ink.withValues(
                                  alpha: index >= 0 && i < index ? .48 : .64,
                                ),
                        ),
                        child: Text(
                          verse.text.isEmpty ? '♪' : verse.text,
                          textAlign: widget.style.center
                              ? TextAlign.center
                              : TextAlign.left,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          if (manual)
            Positioned(
              bottom: 10,
              right: 18,
              child: FilledButton.icon(
                onPressed: recover,
                icon: const Icon(LucideIcons.locate),
                label: const Text('Verso actual'),
              ),
            ),
        ],
      );
    },
  );
}
