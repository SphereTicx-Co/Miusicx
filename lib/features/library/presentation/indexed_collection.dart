import 'dart:async';

import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../domain/alphabet.dart';

/// Only the section boundaries are eager. Row indices always refer to the
/// original queue, including when an alphabetical result has been filtered.
class IndexedCollection extends StatefulWidget {
  const IndexedCollection({
    super.key,
    required this.controller,
    required this.itemCount,
    required this.itemBuilder,
    this.sections = const [],
    this.leading = const [],
    this.itemExtent,
    this.sliverBuilder,
    this.shuffle,
    this.storageKey,
    this.physics,
  });

  final ScrollController controller;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final List<Section> sections;
  final List<Widget> leading;
  final double? itemExtent;
  final Widget Function(int start, int count, IndexedWidgetBuilder builder)?
  sliverBuilder;
  final VoidCallback? shuffle;
  final String? storageKey;
  final ScrollPhysics? physics;

  @override
  State<IndexedCollection> createState() => _IndexedCollectionState();
}

class _IndexedCollectionState extends State<IndexedCollection> {
  final _headers = <String, GlobalKey>{};
  final _visible = ValueNotifier(false);
  final _letter = ValueNotifier<String?>(null);
  Timer? _timer;
  double? _grab;
  static const _height = 52.0;

  @override
  void dispose() {
    _timer?.cancel();
    _visible.dispose();
    _letter.dispose();
    super.dispose();
  }

  void _hideLater() {
    _timer?.cancel();
    _timer = Timer(
      const Duration(milliseconds: 950),
      () => _visible.value = false,
    );
  }

  bool _scroll(ScrollNotification event) {
    if (event.depth != 0 || event.metrics.axis != Axis.vertical) return false;
    if (event is ScrollUpdateNotification && !event.metrics.outOfRange) {
      _timer?.cancel();
      _visible.value = true;
    } else if (event is ScrollEndNotification && _grab == null) {
      _hideLater();
    }
    return false;
  }

  // Read the same slivers that pin the headers, after layout. This also
  // handles variable-height search controls and multiline result rows.
  void _syncLetter(Duration _) {
    if (!mounted || _grab == null || !widget.controller.hasClients) return;
    final offset = widget.controller.offset;
    String? current;
    for (final section in widget.sections) {
      final group =
          _headers[section.letter]?.currentContext?.findRenderObject()
              as RenderSliver?;
      if (group == null || group.constraints.precedingScrollExtent > offset) {
        break;
      }
      current = section.letter;
    }
    _letter.value = current;
  }

  void _release() {
    _grab = null;
    _letter.value = null;
    _hideLater();
  }

  Widget _rows(int start, int end) {
    Widget row(BuildContext context, int index) =>
        widget.itemBuilder(context, start + index);
    if (widget.sliverBuilder case final build?) {
      return build(start, end - start, row);
    }
    final extent = widget.itemExtent;
    return extent == null
        ? SliverList.builder(itemCount: end - start, itemBuilder: row)
        : SliverFixedExtentList.builder(
            itemExtent: extent,
            itemCount: end - start,
            itemBuilder: row,
          );
  }

  Widget _section(int i, Section section) => SliverMainAxisGroup(
    key: _headers.putIfAbsent(section.letter, () => GlobalKey()),
    slivers: [
      PinnedHeaderSliver(
        child: ColoredBox(
          color: Inferno.background,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: Inferno.gutter,
              vertical: 6,
            ),
            child: Semantics(
              header: true,
              child: Text(
                section.letter,
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(color: Inferno.orange),
              ),
            ),
          ),
        ),
      ),
      _rows(
        section.start,
        i + 1 == widget.sections.length
            ? widget.itemCount
            : widget.sections[i + 1].start,
      ),
    ],
  );

  Widget _bar(BuildContext context, BoxConstraints size) => ListenableBuilder(
    listenable: Listenable.merge([widget.controller, _visible, _letter]),
    builder: (context, _) {
      final controller = widget.controller;
      if (!controller.hasClients || !controller.position.hasContentDimensions) {
        return const SizedBox.shrink();
      }
      final max = controller.position.maxScrollExtent;
      final travel = size.maxHeight - _height;
      if (max <= 0 || travel <= 0) return const SizedBox.shrink();
      final top = travel * (controller.offset / max).clamp(0.0, 1.0);
      return Stack(
        children: [
          Positioned(
            top: top,
            right: 0,
            child: IgnorePointer(
              ignoring: !_visible.value,
              child: AnimatedOpacity(
                opacity: _visible.value ? 1 : 0,
                duration: Inferno.motion(context),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (d) {
                    _timer?.cancel();
                    _grab = d.globalPosition.dy - top;
                    WidgetsBinding.instance.addPostFrameCallback(_syncLetter);
                  },
                  onVerticalDragUpdate: (d) {
                    final ratio = ((d.globalPosition.dy - _grab!) / travel)
                        .clamp(0.0, 1.0);
                    controller.jumpTo(
                      ratio * controller.position.maxScrollExtent,
                    );
                    WidgetsBinding.instance.addPostFrameCallback(_syncLetter);
                  },
                  onVerticalDragEnd: (_) => _release(),
                  onVerticalDragCancel: _release,
                  child: SizedBox(
                    width: 24,
                    height: _height,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Container(
                        width: 6,
                        height: 46,
                        margin: const EdgeInsets.only(right: 2),
                        decoration: BoxDecoration(
                          color: Inferno.red,
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_letter.value case final letter?)
            Positioned(
              top: top,
              right: 32,
              child: IgnorePointer(
                child: CircleAvatar(
                  radius: 26,
                  backgroundColor: Inferno.red,
                  foregroundColor: Inferno.background,
                  child: Text(
                    letter,
                    style: Theme.of(context).textTheme.headlineSmall
                        ?.copyWith(color: Inferno.background),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );

  @override
  Widget build(BuildContext context) => ShuffleOverlay(
    action: widget.shuffle,
    child: NotificationListener<ScrollNotification>(
      onNotification: _scroll,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ScrollConfiguration(
            behavior: ScrollConfiguration.of(context)
                .copyWith(scrollbars: false),
            child: CustomScrollView(
              physics: widget.physics,
              key: widget.storageKey == null
                  ? null
                  : PageStorageKey(widget.storageKey!),
              controller: widget.controller,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              scrollCacheExtent: const ScrollCacheExtent.pixels(200),
              slivers: [
                ...widget.leading,
                if (widget.sections.isEmpty)
                  _rows(0, widget.itemCount)
                else
                  for (final (i, section) in widget.sections.indexed)
                    _section(i, section),
                SliverToBoxAdapter(
                  child: SizedBox(height: widget.shuffle == null ? 12 : 84),
                ),
              ],
            ),
          ),
          LayoutBuilder(builder: _bar),
        ],
      ),
    ),
  );
}

class ShuffleOverlay extends StatefulWidget {
  const ShuffleOverlay({super.key, required this.action, required this.child});
  final VoidCallback? action;
  final Widget child;
  @override
  State<ShuffleOverlay> createState() => _ShuffleOverlayState();
}

class _ShuffleOverlayState extends State<ShuffleOverlay> {
  final _shuffle = ValueNotifier(true);
  double _movement = 0;
  @override
  void dispose() {
    _shuffle.dispose();
    super.dispose();
  }

  bool _scroll(ScrollUpdateNotification event) {
    if (event.depth == 0 &&
        event.metrics.axis == Axis.vertical &&
        !event.metrics.outOfRange) {
      final delta = event.scrollDelta ?? 0;
      if (delta * _movement < 0) _movement = 0;
      _movement += delta;
      if (event.metrics.pixels <= 0 || _movement.abs() >= 14) {
        _shuffle.value = event.metrics.pixels <= 0 || _movement < 0;
        _movement = 0;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollUpdateNotification>(
        onNotification: _scroll,
        child: Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            if (widget.action case final action?)
              Positioned(
                right: 12,
                bottom: 14,
                child: ValueListenableBuilder(
                  valueListenable: _shuffle,
                  child: FloatingActionButton(
                    heroTag: null,
                    tooltip: 'Aleatorio',
                    onPressed: action,
                    backgroundColor: Inferno.red,
                    foregroundColor: Inferno.background,
                    shape: const CircleBorder(),
                    child: const Icon(LucideIcons.shuffle),
                  ),
                  builder: (context, show, child) => IgnorePointer(
                    ignoring: !show,
                    child: AnimatedScale(
                      scale: show ? 1 : 0,
                      duration: Inferno.motion(context),
                      curve: Curves.easeOut,
                      child: child,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
}
