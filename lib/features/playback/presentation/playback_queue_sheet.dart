import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../library/presentation/collection_widgets.dart';
import '../domain/playback_state.dart';
import 'playback_controller.dart';

Future<void> showPlaybackQueue(
  BuildContext context,
  PlaybackController controller,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: Inferno.surface,
  showDragHandle: true,
  builder: (context) => FractionallySizedBox(
    heightFactor: .72,
    child: SafeArea(top: false, child: _PlaybackQueueSheet(controller)),
  ),
);

class _PlaybackQueueSheet extends StatefulWidget {
  const _PlaybackQueueSheet(this.controller);

  final PlaybackController controller;

  @override
  State<_PlaybackQueueSheet> createState() => _PlaybackQueueSheetState();
}

class _PlaybackQueueSheetState extends State<_PlaybackQueueSheet> {
  late Future<List<PlaybackQueueItem>> _entries;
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
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 8, 4),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'Cola',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Cerrar cola',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(LucideIcons.x),
            ),
          ],
        ),
      ),
      Expanded(
        child: FutureBuilder<List<PlaybackQueueItem>>(
          future: _entries,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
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
            final entries = snapshot.data ?? const [];
            if (entries.isEmpty) {
              return const Center(child: Text('La cola está vacía.'));
            }
            return ListView.builder(
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final entry = entries[index];
                final current = index == _activeIndex;
                return ListTile(
                  selected: current,
                  selectedTileColor: Inferno.selected,
                  selectedColor: Inferno.red,
                  leading: CollectionCover(
                    artwork: entry.uri == null
                        ? null
                        : widget.controller.libraryArtwork.track(entry.uri!),
                    size: 42,
                    radius: 7,
                  ),
                  title: Text(entry.title ?? 'Sin título'),
                  subtitle: Text(
                    [
                      entry.artist ?? 'Artista desconocido',
                      if (current) 'Pista actual',
                    ].join(' · '),
                  ),
                );
              },
            );
          },
        ),
      ),
    ],
  );
}
