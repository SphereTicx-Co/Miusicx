import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../../library/presentation/collection_widgets.dart';
import '../domain/playback_state.dart';
import 'playback_controller.dart';
import 'playback_backdrop.dart';

Future<void> showPlaybackQueue(
  BuildContext context,
  PlaybackController controller, {
  required Widget footer,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (context) => PlaybackSurface(
      controller,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          leading: IconButton(
            tooltip: 'Cerrar cola',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(LucideIcons.chevronDown),
          ),
          title: const Text('Cola de reproducción'),
        ),
        bottomNavigationBar: footer,
        body: SafeArea(child: _PlaybackQueueSheet(controller)),
      ),
    ),
  ),
);

class _PlaybackQueueSheet extends StatefulWidget {
  const _PlaybackQueueSheet(this.controller);

  final PlaybackController controller;

  @override
  State<_PlaybackQueueSheet> createState() => _PlaybackQueueSheetState();
}

class _PlaybackQueueSheetState extends State<_PlaybackQueueSheet> {
  late Future<PlaybackQueue> _entries;
  late int _revision;
  late int _activeIndex;
  late ScrollController _scroll;
  static const _rowHeight = 76.0;

  ScrollController _scrollFor(int index) =>
      ScrollController(initialScrollOffset: index > 0 ? index * _rowHeight : 0);

  @override
  void initState() {
    super.initState();
    final state = widget.controller.state;
    _revision = state.queueRevision;
    _activeIndex = state.index;
    _scroll = _scrollFor(state.index);
    _entries = widget.controller.readQueue();
    widget.controller.addListener(_onQueueChanged);
  }

  void _onQueueChanged() {
    final state = widget.controller.state;
    if (state.queueRevision == _revision && state.index == _activeIndex) return;
    setState(() {
      if (state.queueRevision != _revision) {
        // The loading state detaches the list. Reattach at the new queue slot.
        if (state.index != _activeIndex) {
          _scroll.dispose();
          _scroll = _scrollFor(state.index);
        }
        _revision = state.queueRevision;
        _entries = widget.controller.readQueue();
      }
      _activeIndex = state.index;
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    widget.controller.removeListener(_onQueueChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => InfernoWidth(
    child: FutureBuilder<PlaybackQueue>(
      future: _entries,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done ||
            (snapshot.hasData && snapshot.data!.revision != _revision)) {
          return const Center(
            child: CircularProgressIndicator(
              semanticsLabel: 'Cargando la cola',
            ),
          );
        }
        if (snapshot.hasError) {
          return Center(
            child: TextButton(
              onPressed: () =>
                  setState(() => _entries = widget.controller.readQueue()),
              child: const Text('No se pudo cargar la cola. Reintentar'),
            ),
          );
        }
        final queue = snapshot.data;
        final entries = queue?.entries ?? const [];
        final revision = queue?.revision ?? -1;
        if (queue == null) return const SizedBox.shrink();
        final player = widget.controller;
        return Column(
          children: [
            ListTile(
              leading: const Icon(LucideIcons.listMusic),
              title: Text(
                queue.names[queue.current] ?? 'Principal',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                queue.stopAfter
                    ? 'Se detendrá al terminar'
                    : songCount(entries.length),
              ),
              trailing: const Icon(LucideIcons.chevronDown),
              onTap: () => _manage(queue),
            ),
            if (entries.isEmpty)
              const Expanded(child: Center(child: Text('La cola está vacía.')))
            else
              Expanded(
                child: ReorderableListView.builder(
                  scrollController: _scroll,
                  itemExtent: MediaQuery.textScalerOf(context).scale(14) <= 16
                      ? _rowHeight
                      : null,
                  buildDefaultDragHandles: false,
                  itemCount: entries.length,
                  onReorderItem: (from, to) =>
                      player.editQueue('move', revision, from: from, to: to),
                  itemBuilder: (context, i) => _entry(
                    entries[i],
                    i,
                    revision,
                    current: i == _activeIndex,
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );

  Future<void> _manage(PlaybackQueue queue) async {
    final action = await showInfernoPanel<String>(
      context,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          const InfernoPanelTitle(
            'Colas de reproducción',
            leading: Icon(LucideIcons.listMusic),
          ),
          for (final entry in queue.names.entries)
            ListTile(
              title: Text(entry.value),
              selected: entry.key == queue.current,
              onTap: () => Navigator.pop(ctx, 'select:${entry.key}'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Renombrar',
                    icon: const Icon(LucideIcons.pencil),
                    onPressed: () => Navigator.pop(ctx, 'rename:${entry.key}'),
                  ),
                  if (entry.key != queue.current)
                    IconButton(
                      tooltip: 'Eliminar cola',
                      icon: const Icon(LucideIcons.trash2),
                      onPressed: () =>
                          Navigator.pop(ctx, 'delete:${entry.key}'),
                    ),
                ],
              ),
            ),
          InfernoMenuLabel(
            LucideIcons.plus,
            'Nueva cola con estas pistas',
            onTap: () => Navigator.pop(ctx, 'create'),
          ),
          if (queue.entries.isNotEmpty)
            InfernoMenuLabel(
              LucideIcons.timer,
              'Detener al finalizar la pista',
              selected: queue.stopAfter,
              onTap: () => Navigator.pop(ctx, 'stopAfter'),
            ),
          if (queue.entries.length > 1)
            InfernoMenuLabel(
              LucideIcons.listX,
              'Limpiar salvo la actual',
              onTap: () => Navigator.pop(ctx, 'clear'),
            ),
        ],
      ),
    );
    if (action == null || !mounted) return;
    final kind = action.split(':').first;
    final id = action.split(':').last;
    if (kind == 'clear') {
      await widget.controller.clearQueue();
      return;
    }
    String? name;
    if (kind == 'create' || kind == 'rename') {
      name = await askCollectionName(
        context,
        title: kind == 'create' ? 'Nueva cola' : 'Renombrar cola',
        initial: queue.names[id] ?? '',
      );
      if (name == null || !mounted) return;
    }
    if (kind == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('¿Eliminar «${queue.names[id]}»?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Eliminar'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    await widget.controller.editQueue(kind, queue.revision, id: id, name: name);
    if (kind == 'create' && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Cola «$name» guardada')));
    }
  }

  Widget _entry(
    PlaybackQueueItem entry,
    int slot,
    int revision, {
    bool current = false,
  }) => ListTile(
    key: ValueKey((revision, slot)),
    contentPadding: const EdgeInsets.only(left: 16),
    onTap: () => widget.controller.playQueued(slot, revision),
    selected: current,
    selectedColor: Inferno.red,
    leading: CollectionCover(
      artwork: entry.uri == null
          ? null
          : widget.controller.libraryArtwork.track(entry.uri!),
      size: current ? 54 : 44,
      radius: 8,
    ),
    title: Text(
      entry.title ?? 'Sin título',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    subtitle: Text(
      [
        entry.artist ?? 'Artista desconocido',
        if (current && widget.controller.state.duration > Duration.zero)
          formatMediaTime(widget.controller.state.duration),
      ].join(' · '),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (current)
          const SizedBox(
            width: 48,
            child: Icon(LucideIcons.audioLines, semanticLabel: 'Pista actual'),
          )
        else
          IconButton(
            tooltip: 'Quitar de la cola',
            icon: const Icon(LucideIcons.x, size: 18),
            onPressed: () =>
                widget.controller.editQueue('remove', revision, from: slot),
          ),
        ReorderableDragStartListener(
          index: slot,
          child: const SizedBox.square(
            dimension: 48,
            child: Icon(
              LucideIcons.gripVertical,
              semanticLabel: 'Arrastrar para reordenar',
            ),
          ),
        ),
      ],
    ),
  );
}
