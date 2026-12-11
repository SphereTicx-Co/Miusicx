import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../../library/presentation/collection_widgets.dart';
import '../domain/playback_state.dart';
import 'playback_controller.dart';

Future<void> showPlaybackQueue(
  BuildContext context,
  PlaybackController controller, {
  required Widget footer,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (context) => Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Cerrar cola',
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(LucideIcons.chevronDown),
        ),
        title: const Text('Cola de reproducción'),
        actions: [
          ListenableBuilder(
            listenable: controller.controls,
            builder: (context, _) => TextButton(
              onPressed: controller.state.count > 1
                  ? controller.clearQueue
                  : null,
              child: const Text('Limpiar'),
            ),
          ),
        ],
      ),
      bottomNavigationBar: footer,
      body: SafeArea(child: _PlaybackQueueSheet(controller)),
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

  @override
  void initState() {
    super.initState();
    final state = widget.controller.state;
    _revision = state.queueRevision;
    _activeIndex = state.index;
    _entries = widget.controller.readQueue();
    widget.controller.addListener(_onQueueChanged);
  }

  void _onQueueChanged() {
    final state = widget.controller.state;
    if (state.queueRevision == _revision && state.index == _activeIndex) return;
    setState(() {
      if (state.queueRevision != _revision) {
        _revision = state.queueRevision;
        _entries = widget.controller.readQueue();
      }
      _activeIndex = state.index;
    });
  }

  @override
  void dispose() {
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
        if (entries.isEmpty) {
          return const Center(child: Text('La cola está vacía.'));
        }
        final active = _activeIndex >= 0 && _activeIndex < entries.length;
        final upcoming = active ? _activeIndex + 1 : 0;
        return CustomScrollView(
          slivers: [
            if (active) ...[
              const SliverToBoxAdapter(
                child: CollectionSection(title: 'Reproduciendo ahora'),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: Inferno.gutter,
                  ),
                  child: Card(
                    color: Inferno.surface,
                    child: _entry(
                      entries[_activeIndex],
                      _activeIndex,
                      revision,
                      current: true,
                    ),
                  ),
                ),
              ),
            ],
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Inferno.gutter),
                child: Text(
                  'A continuación · ${songCount(entries.length - upcoming)}',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ),
            ),
            if (upcoming == entries.length)
              const SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: Inferno.gutter),
                  child: Text('No hay más canciones en la cola.'),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: Inferno.gutter),
              sliver: SliverList.builder(
                itemCount: entries.length - upcoming,
                itemBuilder: (context, i) => Column(
                  children: [
                    _entry(entries[upcoming + i], upcoming + i, revision),
                    const Divider(indent: 58, height: 1),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    ),
  );

  Widget _entry(
    PlaybackQueueItem entry,
    int slot,
    int revision, {
    bool current = false,
  }) => ListTile(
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
    title: Text(entry.title ?? 'Sin título'),
    subtitle: Text(
      [
        entry.artist ?? 'Artista desconocido',
        if (current && widget.controller.state.duration > Duration.zero)
          formatMediaTime(widget.controller.state.duration),
      ].join(' · '),
    ),
    trailing: current
        ? const Icon(LucideIcons.audioLines, semanticLabel: 'Pista actual')
        : null,
  );
}
