import 'dart:async';

import 'package:flutter/rendering.dart' show RenderMetaData;
import 'package:flutter/gestures.dart' show HitTestResult;
import 'package:material_ui/material_ui.dart';

import '../domain/local_track.dart';

class SelectableTrack extends StatefulWidget {
  const SelectableTrack({
    super.key,
    required this.track,
    required this.tracks,
    required this.child,
    required this.select,
    this.selected = const {},
    this.toggle,
  });
  final LocalTrack track;
  final List<LocalTrack> tracks;
  final Widget child;
  final Set<String> selected;
  final void Function(Set<String>) select;
  final VoidCallback? toggle;
  @override
  State<SelectableTrack> createState() => _RowState();
}

class _RowState extends State<SelectableTrack>
    with AutomaticKeepAliveClientMixin {
  static final highlights = ValueNotifier<Set<String>>({});
  Timer? timer;
  Offset? pointer;
  int anchor = 0, last = 0;
  bool adding = true;
  @override
  bool get wantKeepAlive => pointer != null;
  void begin(LongPressStartDetails d) {
    pointer = d.globalPosition;
    updateKeepAlive();
    anchor = last = widget.tracks.indexWhere((t) => t.id == widget.track.id);
    adding = !widget.selected.contains(widget.track.id);
    paintRange();
    timer = Timer.periodic(const Duration(milliseconds: 32), (_) => move(true));
  }

  void paintRange() {
    final ids = {...widget.selected};
    for (
      var i = anchor < last ? anchor : last;
      i <= (anchor > last ? anchor : last);
      i++
    ) {
      if (i < 0 || i >= widget.tracks.length) continue;
      final id = widget.tracks[i].id;
      if (adding) {
        ids.add(id);
      } else {
        ids.remove(id);
      }
    }
    highlights.value = ids;
  }

  void move(bool tick) {
    final scroll = Scrollable.maybeOf(context);
    if (scroll == null || pointer == null) return;
    final box = scroll.context.findRenderObject() as RenderBox;
    final top = box.localToGlobal(Offset.zero).dy;
    final bottom = top + box.size.height;
    final y = pointer!.dy;
    if (tick && (y < top + 44 || y > bottom - 44)) {
      final p = scroll.position;
      p.jumpTo(
        (p.pixels + (y < top + 44 ? -14 : 14)).clamp(
          p.minScrollExtent,
          p.maxScrollExtent,
        ),
      );
    }
    final result = HitTestResult();
    WidgetsBinding.instance.hitTestInView(
      result,
      Offset(pointer!.dx, y.clamp(top + 2, bottom - 2)),
      View.of(context).viewId,
    );
    for (final hit in result.path) {
      if (hit.target case RenderMetaData(metaData: final SelectableTrack row)) {
        if (!identical(row.tracks, widget.tracks)) return;
        final i = widget.tracks.indexWhere((t) => t.id == row.track.id);
        if (i >= 0 && i != last) {
          last = i;
          paintRange();
        }
        break;
      }
    }
  }

  void finish(bool commit) {
    if (pointer == null) return;
    final ids = highlights.value;
    timer?.cancel();
    pointer = null;
    updateKeepAlive();
    highlights.value = {};
    if (commit) widget.select(ids);
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    void choose() => widget.toggle != null
        ? widget.toggle!()
        : widget.select({widget.track.id});
    return MetaData(
      metaData: widget,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onSecondaryTap: choose,
        onLongPressStart: begin,
        onLongPressMoveUpdate: (d) {
          pointer = d.globalPosition;
          move(false);
        },
        onLongPressEnd: (_) => finish(true),
        onLongPressCancel: () => finish(false),
        child: ValueListenableBuilder(
          valueListenable: highlights,
          child: widget.child,
          builder: (_, ids, child) => ColoredBox(
            color: ids.contains(widget.track.id)
                ? Colors.red.withValues(alpha: .24)
                : Colors.transparent,
            child: child,
          ),
        ),
      ),
    );
  }
}
