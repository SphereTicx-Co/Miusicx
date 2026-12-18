import 'dart:async';

import 'package:flutter/services.dart';
import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/inferno_widgets.dart';
import '../../playback/presentation/playback_controller.dart';
import '../../playback/presentation/song_tools.dart';
import '../../playback/presentation/mini_player.dart';
import '../../playlists/presentation/playlist_controller.dart';
import '../domain/local_track.dart';
import 'library_controller.dart';
import 'track_filters.dart';
import 'collection_widgets.dart';
import 'indexed_collection.dart';
import '../domain/alphabet.dart';
import 'selectable_track.dart';

class TrackResults extends StatefulWidget {
  const TrackResults(
    this.tracks,
    this.initial,
    this.library,
    this.player,
    this.lists, {
    this.alphabetical = false,
    this.selectionOnly = false,
    this.hideSelection = false,
    this.hidePlayback = false,
    super.key,
  });
  final bool alphabetical, selectionOnly, hideSelection, hidePlayback;
  final List<LocalTrack> tracks;
  final Set<String> initial;
  final LibraryController library;
  final PlaybackController player;
  final PlaylistController lists;
  @override
  State<TrackResults> createState() => _ResultsState();
}

class _ResultsState extends State<TrackResults> {
  final query = TextEditingController();
  final scroll = ScrollController();
  final criteria = TrackFilters();
  late Set<String> selected = {...widget.initial};
  late bool selecting = widget.selectionOnly || selected.isNotEmpty;
  late List<LocalTrack> rows = widget.tracks;
  List<Section> sectionsFor(List<LocalTrack> items) => widget.alphabetical
      ? sectionsOf(items.map((t) => alphabetKey(t.title ?? 'Sin título')))
      : const [];
  late List<Section> sections = sectionsFor(rows);
  TrackIndex? index;
  Timer? debounce;
  int version = 0, loadId = 0;
  bool busy = false;
  String? anchor;
  late Set<String> favorites = widget.library.activity.value.favorites;
  @override
  void initState() {
    super.initState();
    widget.library.activity.addListener(activity);
    widget.lists.addListener(listsChanged);
    if (!widget.lists.loaded && !widget.lists.busy) {
      widget.lists.load();
    }
    if (!widget.lists.busy) buildIndex();
  }

  void activity() {
    final next = widget.library.activity.value.favorites;
    if (next.length == favorites.length && next.containsAll(favorites)) return;
    favorites = next;
    apply();
  }

  void listsChanged() {
    if (!widget.lists.busy) buildIndex();
  }

  Future<void> buildIndex() async {
    final token = ++loadId;
    final data = await buildTrackIndex(
      widget.tracks,
      widget.library,
      widget.lists,
    );
    if (!mounted || token != loadId) return;
    index = data;
    apply();
  }

  @override
  void dispose() {
    debounce?.cancel();
    query.dispose();
    scroll.dispose();
    widget.library.activity.removeListener(activity);
    widget.lists.removeListener(listsChanged);
    super.dispose();
  }

  Future<void> apply() async {
    final data = index;
    if (data == null) return;
    final token = ++version;
    final terms = normalizeLibraryText(query.text.trim()).split(RegExp(r'\s+'));
    final matches = criteria.matcher(data, favorites);
    final found = <LocalTrack>[];
    for (final (i, t) in widget.tracks.indexed) {
      if (i % 512 == 511) {
        await Future<void>.delayed(Duration.zero);
        if (!mounted || token != version) return;
      }
      if (!terms.every(data.texts[i].contains)) continue;
      if (matches(i, t)) {
        found.add(t);
      }
    }
    if (!mounted || token != version) return;
    setState(() {
      rows = found;
      sections = sectionsFor(found);
    });
  }

  void change(Set<String> ids) {
    setState(() {
      selecting = true;
      selected = ids;
    });
  }

  void toggle(LocalTrack t) {
    if (HardwareKeyboard.instance.isShiftPressed && anchor != null) {
      final a = rows.indexWhere((s) => s.id == anchor), b = rows.indexOf(t);
      if (a >= 0) {
        change({
          ...selected,
          ...rows.sublist(a < b ? a : b, (a > b ? a : b) + 1).map((s) => s.id),
        });
        return;
      }
    }
    anchor = t.id;
    setState(() {
      selecting = true;
      if (!selected.add(t.id)) selected.remove(t.id);
    });
  }

  Future<void> action(String key) async {
    if (busy) return;
    if (key == 'all' || key == 'invert' || key == 'none') {
      change({
        if (key != 'none')
          ...selected.difference(rows.map((t) => t.id).toSet()),
        for (final t in rows)
          if (key == 'all' || key == 'invert' && !selected.contains(t.id)) t.id,
      });
      return;
    }
    final tracks = widget.tracks.where((t) => selected.contains(t.id)).toList();
    if (tracks.isEmpty) return;
    final player = widget.player;
    setState(() => busy = true);
    try {
      switch (key) {
        case 'play':
          await player.playQueue(tracks, 0, shuffled: false);
        case 'append':
        case 'next':
          await player.append(tracks, next: key == 'next');
        case 'add':
        case 'remove':
          await player.favorites(selected.toList(), key == 'add');
        case 'list':
          await choosePlaylist(context, widget.lists, selected.toList());
        case 'share':
          await shareTracks(context, tracks);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo completar la acción.')),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void closeSelection() => setState(() {
    selecting = false;
    selected.clear();
    anchor = null;
  });
  @override
  Widget build(BuildContext context) {
    final title = selecting
        ? '${selected.length} de ${widget.tracks.length}'
        : songCount(rows.length);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyA, control: true): () =>
            action('all'),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            selecting && !widget.selectionOnly
            ? closeSelection()
            : Navigator.maybePop(context),
      },
      child: Focus(
        autofocus: true,
        child: PopScope(
          canPop: widget.selectionOnly || !selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) closeSelection();
          },
          child: Scaffold(
            appBar: AppBar(
              title: Text(title),
              leading: selecting
                  ? IconButton(
                      tooltip: 'Salir de selección',
                      onPressed: widget.selectionOnly
                          ? () => Navigator.pop(context)
                          : closeSelection,
                      icon: const Icon(LucideIcons.x),
                    )
                  : null,
              actions: [
                if (!widget.selectionOnly)
                  IconButton(
                    tooltip: 'Filtros',
                    onPressed: index == null
                        ? null
                        : () => criteria.show(context, index!, apply),
                    icon: const Icon(LucideIcons.slidersHorizontal),
                  ),
                if (!selecting && !widget.hideSelection)
                  IconButton(
                    tooltip: 'Seleccionar',
                    onPressed: () => change({}),
                    icon: const Icon(LucideIcons.listChecks),
                  )
                else if (selecting)
                  InfernoMenuButton<String>(
                    enabled: !busy,
                    tooltip: 'Acciones de selección',
                    header: InfernoPanelTitle(title),
                    onSelected: action,
                    options: (ctx) => [
                      for (final (id, icon, name) in [
                        ('all', LucideIcons.checkCheck, 'Seleccionar todo'),
                        ('none', LucideIcons.x, 'Deseleccionar'),
                        ('invert', LucideIcons.refreshCw, 'Invertir selección'),
                        ('play', LucideIcons.play, 'Reproducir'),
                        ('append', LucideIcons.listPlus, 'Añadir a la cola'),
                        (
                          'next',
                          LucideIcons.skipForward,
                          'Reproducir a continuación',
                        ),
                        ('list', LucideIcons.listMusic, 'Añadir a playlist'),
                        ('add', LucideIcons.heart, 'Marcar favoritas'),
                        ('remove', LucideIcons.heartOff, 'Quitar de favoritas'),
                        ('share', LucideIcons.share2, 'Compartir'),
                      ])
                        InfernoMenuLabel(
                          icon,
                          name,
                          onTap:
                              (selected.isEmpty &&
                                      ![
                                        'all',
                                        'invert',
                                        'none',
                                      ].contains(id)) ||
                                  id == 'list' && !widget.lists.loaded
                              ? null
                              : () => Navigator.pop(ctx, id),
                        ),
                    ],
                  ),
              ],
            ),
            bottomNavigationBar: SafeArea(
              top: false,
              child: MiniPlayer(controller: widget.player),
            ),
            body: SafeArea(
              child: InfernoWidth(
                child: IndexedCollection(
                  controller: scroll,
                  sections: sections,
                  shuffle: widget.hidePlayback || selecting || rows.isEmpty
                      ? null
                      : () => shuffleCollection(widget.player, rows),
                  leading: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          children: [
                            TextField(
                              controller: query,
                              decoration: InputDecoration(
                                hintText: 'Buscar en estas canciones',
                                prefixIcon: const Icon(LucideIcons.search),
                                suffixIcon: IconButton(
                                  tooltip: 'Limpiar todo',
                                  icon: const Icon(LucideIcons.x),
                                  onPressed: () {
                                    query.clear();
                                    criteria.active.clear();
                                    apply();
                                  },
                                ),
                              ),
                              onChanged: (_) {
                                debounce?.cancel();
                                debounce = Timer(
                                  const Duration(milliseconds: 150),
                                  apply,
                                );
                              },
                            ),
                            if (criteria.active.isNotEmpty)
                              SingleChildScrollView(
                                scrollDirection: Axis.horizontal,
                                child: Row(
                                  spacing: 6,
                                  children: [
                                    for (final k in criteria.active)
                                      InputChip(
                                        label: Text(criteria.label(k)),
                                        onDeleted: () {
                                          criteria.active.remove(k);
                                          apply();
                                        },
                                      ),
                                  ],
                                ),
                              ),
                            if (index == null || busy)
                              const LinearProgressIndicator(),
                            if (!widget.hidePlayback &&
                                !selecting &&
                                rows.isNotEmpty)
                              CollectionPlayButton(
                                tracks: rows,
                                playback: widget.player,
                              ),
                            if (rows.isEmpty && index != null)
                              const Padding(
                                padding: EdgeInsets.all(24),
                                child: Text('No hay canciones que coincidan.'),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final t = rows[i];
                    void tap() {
                      if (selecting ||
                          HardwareKeyboard.instance.isControlPressed ||
                          HardwareKeyboard.instance.isShiftPressed) {
                        toggle(t);
                      } else {
                        widget.player.playQueue(rows, i, shuffled: false);
                      }
                    }

                    return SelectableTrack(
                      key: ValueKey((t.id, i)),
                      track: t,
                      tracks: rows,
                      selected: selected,
                      select: change,
                      toggle: () => toggle(t),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: LibraryTrackTile(
                          track: t,
                          artwork: widget.player.libraryArtwork.track(t.uri),
                          onPlay: tap,
                          trailing: selecting
                              ? Checkbox(
                                  value: selected.contains(t.id),
                                  onChanged: (_) => toggle(t),
                                )
                              : null,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
