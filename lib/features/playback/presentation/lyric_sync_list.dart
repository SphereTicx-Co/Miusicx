import 'package:flutter/rendering.dart' show RenderSliverMultiBoxAdaptor;
import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../domain/lyric_edit.dart';
import '../domain/lyrics.dart';
import 'playback_controller.dart';

String lyricClock(int ms) {
  final stamp = timestamp(ms);
  return stamp.substring(1, stamp.length - 1);
}

class LyricSyncList extends StatefulWidget {
  const LyricSyncList({
    super.key,
    required this.edit,
    required this.player,
    required this.uri,
    required this.delay,
    required this.select,
    required this.changeTime,
  });
  final LyricEdit edit;
  final PlaybackController player;
  final String uri;
  final int delay;
  final ValueChanged<int> select, changeTime;
  @override
  State<LyricSyncList> createState() => _SyncListState();
}

class _SyncListState extends State<LyricSyncList> {
  final scroll = ScrollController();
  final list = GlobalKey();
  final active = ValueNotifier(-1);

  @override
  void initState() {
    super.initState();
    widget.player.addListener(tick);
    tick();
    reveal();
  }

  @override
  void didUpdateWidget(LyricSyncList old) {
    super.didUpdateWidget(old);
    if (widget.edit != old.edit) {
      tick();
      if (widget.edit.index != old.edit.index ||
          widget.edit.rows.length != old.edit.rows.length) {
        reveal();
      }
    }
  }

  @override
  void dispose() {
    widget.player.removeListener(tick);
    active.dispose();
    scroll.dispose();
    super.dispose();
  }

  void tick() {
    final state = widget.player.state;
    active.value = state.trackUri == widget.uri
        ? widget.edit.timeline.active(
            state.position.inMilliseconds - widget.delay,
          )
        : -1;
  }

  // La lista mide cada verso según el texto y la escala del dispositivo.
  void reveal([int attempt = 0]) {
    final edit = widget.edit;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          edit != widget.edit ||
          !scroll.hasClients ||
          edit.rows.isEmpty) {
        return;
      }
      final sliver =
          list.currentContext?.findRenderObject()
              as RenderSliverMultiBoxAdaptor?;
      if (sliver == null || sliver.firstChild == null) return;
      final target = edit.index == edit.lines.length
          ? edit.rows.length - 1
          : edit.rows.indexOf(edit.index);
      if (target < 0) return;
      for (
        var child = sliver.firstChild;
        child != null;
        child = sliver.childAfter(child)
      ) {
        if (sliver.indexOf(child) != target) continue;
        scroll.position.ensureVisible(
          child,
          alignment: child.size.height > scroll.position.viewportDimension
              ? 0
              : .32,
          duration: Inferno.motion(context),
          curve: Curves.easeOutCubic,
        );
        return;
      }
      // Al volver de la vista previa la selección puede estar fuera de la caché.
      if (attempt >= 6) return;
      final position = scroll.position;
      final first = sliver.firstChild!;
      final last = sliver.lastChild!;
      final start = sliver.childScrollOffset(first)!;
      final end = sliver.childScrollOffset(last)! + last.size.height;
      final estimate =
          start +
          (target - sliver.indexOf(first)) * (end - start) / sliver.childCount;
      scroll.jumpTo(estimate.clamp(0.0, position.maxScrollExtent));
      reveal(attempt + 1);
    });
  }

  @override
  Widget build(BuildContext context) {
    final edit = widget.edit;
    final rows = edit.rows;
    final count = edit.timeline.indices.length;
    final progress = rows.isEmpty ? 0.0 : count / rows.length;
    final theme = Theme.of(context).textTheme;
    if (rows.isEmpty) {
      return const Center(
        child: Text('Escribe los versos en Texto para empezar.'),
      );
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '$count de ${rows.length} sincronizados',
                      style: theme.labelMedium,
                    ),
                  ),
                  Text(
                    '${(progress * 100).toStringAsFixed(1).replaceAll(".0", "").replaceAll(".", ",")} %',
                    style: theme.labelMedium?.copyWith(color: Inferno.muted),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: progress,
                color: Inferno.red,
                backgroundColor: Inferno.track,
                borderRadius: BorderRadius.circular(Inferno.radius),
              ),
            ],
          ),
        ),
        Expanded(
          child: CustomScrollView(
            controller: scroll,
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 10),
                sliver: SliverList.builder(
                  key: list,
                  itemCount: rows.length,
                  itemBuilder: (_, n) {
                    final i = rows[n];
                    final verse = edit.lines[i];
                    final selected = edit.index == i;
                    final time = verse.ms;
                    final number = (n + 1).toString().padLeft(2, '0');
                    final color = time == null ? Inferno.muted : Inferno.orange;
                    return ValueListenableBuilder(
                      valueListenable: active,
                      builder: (context, index, _) {
                        final current = index == i;
                        final stamp = TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: color,
                            padding: const EdgeInsets.symmetric(horizontal: 8),
                          ),
                          onPressed: () => widget.changeTime(i),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                time == null ? '--:--.---' : lyricClock(time),
                                style: theme.labelMedium?.copyWith(
                                  color: color,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 5),
                              Icon(
                                current
                                    ? LucideIcons.audioLines
                                    : time == null
                                    ? LucideIcons.clock
                                    : LucideIcons.circleCheck,
                                size: 15,
                                semanticLabel: current
                                    ? 'En reproducción, editar tiempo'
                                    : time == null
                                    ? 'Añadir tiempo'
                                    : 'Editar tiempo',
                              ),
                            ],
                          ),
                        );
                        final text = Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Text(
                            verse.text.isEmpty ? '♪' : verse.text,
                            style: theme.bodyMedium?.copyWith(
                              height: 1.36,
                              color: selected || current || time != null
                                  ? Inferno.ink
                                  : Inferno.muted,
                              fontWeight: selected
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                            ),
                          ),
                        );
                        return Semantics(
                          selected: selected,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Material(
                              color: selected
                                  ? Inferno.selected
                                  : Inferno.panel,
                              animationDuration: Inferno.motion(context),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(
                                  Inferno.radius,
                                ),
                                side: current
                                    ? const BorderSide(color: Inferno.orange)
                                    : BorderSide.none,
                              ),
                              clipBehavior: Clip.antiAlias,
                              child: InkWell(
                                onTap: () => widget.select(i),
                                child: Padding(
                                  padding: const EdgeInsets.only(left: 10),
                                  child: Row(
                                    children: [
                                      Text(
                                        number,
                                        style: theme.labelSmall?.copyWith(
                                          color: current
                                              ? Inferno.orange
                                              : Inferno.muted,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      Expanded(
                                        child: LayoutBuilder(
                                          builder: (context, box) {
                                            if (box.maxWidth <
                                                MediaQuery.textScalerOf(context)
                                                    .scale(232)) {
                                              return Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.stretch,
                                                children: [
                                                  text,
                                                  Align(
                                                    alignment:
                                                        Alignment.centerRight,
                                                    child: stamp,
                                                  ),
                                                ],
                                              );
                                            }
                                            return Row(
                                              children: [
                                                Expanded(child: text),
                                                stamp,
                                              ],
                                            );
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
