import 'dart:convert';

import 'package:flutter/foundation.dart' show compute;
import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/inferno_widgets.dart';
import '../../../app/theme/app_theme.dart';
import '../../playlists/presentation/playlist_controller.dart';
import '../domain/library_catalog.dart';
import '../domain/library_scan.dart';
import '../domain/local_track.dart';
import 'library_controller.dart';

const _accented = 'áéíóúüñàèìòùäëïöâêîôû';
final _accentPattern = RegExp('[$_accented]');

String normalizeLibraryText(String text) {
  const plain = 'aeiouunaeiouaeioaeiou';
  return text.toLowerCase().replaceAllMapped(
    _accentPattern,
    (match) => plain[_accented.indexOf(match[0]!)],
  );
}

typedef TrackCriterion = ({int group, String id, String label});
const _groups = [
  'Género',
  'Carpeta',
  'Año',
  'Duración',
  'Incorporación',
  'Favoritas',
  'Playlist',
];
typedef TrackIndex = ({
  List<String> texts,
  List<Set<TrackCriterion>> tags,
  List<List<TrackCriterion>> options,
});
typedef _Input = ({
  List<LocalTrack> tracks,
  Map<String, String> roots,
  Map<String, int?> dates,
  Map<int, (String, List<String>)> lists,
});
TrackIndex _index(_Input data) {
  final tags = List.generate(data.tracks.length, (_) => <TrackCriterion>{});
  final positions = {for (final (i, t) in data.tracks.indexed) t.id: i};
  final texts = <String>[];
  final options = List.generate(_groups.length, (_) => <TrackCriterion>{});
  void add(int i, int group, String label, [String? id]) {
    final key = (group: group, id: id ?? label, label: label);
    tags[i].add(key);
    options[group].add(key);
  }

  for (final genre in groupGenres(data.tracks).values) {
    for (final song in genre.songs) {
      add(positions[song.id]!, 0, genre.name);
    }
  }
  for (final entry in data.lists.entries) {
    for (final id in entry.value.$2) {
      final i = positions[id];
      if (i != null) add(i, 6, entry.value.$1, entry.key.toString());
    }
  }
  for (final (i, t) in data.tracks.indexed) {
    var label = data.roots[t.root] ?? 'Sin carpeta';
    final path = [t.root];
    for (var j = 0; ; j += 2) {
      final key = jsonEncode(path);
      if (j + 1 >= t.path.length) {
        add(i, 1, label, '=$key');
        add(i, 1, label, '+$key');
        break;
      }
      add(i, 1, label, '+$key');
      path.add(t.path[j]);
      label += ' / ${t.path[j + 1]}';
    }
    add(i, 2, t.year?.toString() ?? 'Sin año');
    final seconds = t.duration?.inSeconds;
    add(
      i,
      3,
      seconds == null
          ? 'Sin duración'
          : seconds < 120
          ? 'Menos de 2 min'
          : seconds < 240
          ? '2 a <4 min'
          : seconds < 360
          ? '4 a <6 min'
          : '6 min o más',
    );
    final date = data.dates[t.id];
    add(
      i,
      4,
      date == null
          ? 'Sin fecha'
          : DateTime.fromMillisecondsSinceEpoch(date)
                .toString()
                .split(' ')
                .first,
    );
    texts.add(
      normalizeLibraryText(
        [
          t.title,
          t.artist,
          t.album,
          t.albumArtist,
          ...tags[i].map((k) => k.label),
        ].nonNulls.join(' '),
      ),
    );
  }
  for (final label in ['Favoritas', 'No favoritas']) {
    options[5].add((group: 5, id: label, label: label));
  }
  return (
    texts: texts,
    tags: tags,
    options: [
      for (final group in options)
        group.toList()..sort((a, b) => a.label.compareTo(b.label)),
    ],
  );
}

Future<TrackIndex> buildTrackIndex(
  List<LocalTrack> tracks,
  LibraryController library,
  PlaylistController lists,
) {
  return compute(_index, (
    tracks: tracks,
    roots: {
      for (final f in library.result?.folders ?? const <MusicFolder>[])
        f.uri.toString(): f.name,
    },
    dates: library.activity.value.tracks.map(
      (key, v) => MapEntry(key, v.added),
    ),
    lists: {
      for (final list in lists.lists) list.id: (list.name, list.trackIds),
    },
  ));
}

enum SearchType {
  all('Todas'),
  songs('Canciones'),
  albums('Álbumes'),
  artists('Artistas'),
  lists('Listas');

  const SearchType(this.label);
  final String label;
}

enum SongOrder {
  all('Todas'),
  recent('Recientes'),
  popular('Más escuchadas');

  const SongOrder(this.label);
  final String label;
}

class TrackFilters {
  SearchType type = SearchType.all;
  SongOrder order = SongOrder.all;
  bool get isFiltered =>
      type != SearchType.all || order != SongOrder.all || active.isNotEmpty;
  bool shows(SearchType value) => type == SearchType.all || type == value;

  void reset() {
    type = SearchType.all;
    order = SongOrder.all;
    active.clear();
    recursive = true;
  }

  final active = <TrackCriterion>{};
  bool recursive = true;
  bool Function(int, LocalTrack) matcher(
    TrackIndex data,
    Set<String> favorites,
  ) {
    final filters = <int, Set<String>>{};
    for (final k in active) {
      (filters[k.group] ??= {}).add(k.id);
    }

    return (i, t) {
      final fav = favorites.contains(t.id) ? 'Favoritas' : 'No favoritas';
      return filters.entries.every(
        (e) => e.key == 5
            ? e.value.contains(fav)
            : data.tags[i].any(
                (k) => k.group == e.key && e.value.contains(k.id),
              ),
      );
    };
  }

  String label(TrackCriterion k) => k.group != 1
      ? k.label
      : '${k.label} · ${k.id.startsWith('+') ? 'con subcarpetas' : 'directa'}';
  Future<void> show(
    BuildContext context,
    TrackIndex data,
    VoidCallback apply, {
    bool search = false,
  }) async {
    var group = 0;
    var term = '';
    var fieldKey = UniqueKey();
    await showInfernoPanel<void>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          void change(VoidCallback edit) {
            update(() {
              edit();
              if (search && (order != SongOrder.all || active.isNotEmpty)) {
                type = SearchType.songs;
              }
            });
            apply();
          }

          final songs = !search || shows(SearchType.songs);
          final normalized = normalizeLibraryText(term);
          final choices = <TrackCriterion>{};
          for (var k in data.options[group]) {
            if (group == 1) {
              if (recursive != k.id.startsWith('+')) continue;
            }
            if (normalizeLibraryText(k.label).contains(normalized)) {
              choices.add(k);
            }
          }
          final values = choices.toList();
          if (group == 4) values.sort((a, b) => b.label.compareTo(a.label));
          final text = Theme.of(ctx).textTheme;
          Widget options<T>(
            String heading,
            List<T> items,
            T selected,
            String Function(T) label,
            ValueChanged<T> select,
          ) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(heading, style: text.titleMedium),
              const SizedBox(height: 4),
              Wrap(
                spacing: 6,
                children: [
                  for (final item in items)
                    ChoiceChip(
                      label: Text(label(item)),
                      selected: item == selected,
                      showCheckmark: false,
                      shape: const StadiumBorder(),
                      side: BorderSide.none,
                      backgroundColor: Inferno.surface,
                      selectedColor: Inferno.red,
                      labelStyle: text.labelMedium?.copyWith(
                        color: item == selected
                            ? Inferno.background
                            : Inferno.ink,
                      ),
                      onSelected: (_) => change(() => select(item)),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
          );
          return Column(
            children: [
              InfernoPanelTitle(
                'Filtros',
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (search)
                      IconButton(
                        tooltip: 'Restablecer filtros',
                        icon: const Icon(LucideIcons.rotateCcw),
                        onPressed: () => change(() {
                          reset();
                          group = 0;
                          term = '';
                          fieldKey = UniqueKey();
                          FocusScope.of(ctx).unfocus();
                        }),
                      ),
                    IconButton(
                      tooltip: 'Ver resultados',
                      icon: const Icon(LucideIcons.check),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: CustomScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (search) ...[
                            options(
                              'Tipo de contenido',
                              SearchType.values,
                              type,
                              (v) => v.label,
                              (v) {
                                if (v != SearchType.songs) reset();
                                type = v;
                                fieldKey = UniqueKey();
                                group = 0;
                                term = '';
                              },
                            ),
                            if (songs) ...[
                              options(
                                'Criterios de clasificación',
                                SongOrder.values,
                                order,
                                (v) => v.label,
                                (v) => order = v,
                              ),
                              Text(
                                'Filtros de canciones',
                                style: text.titleMedium,
                              ),
                              if (active.isNotEmpty)
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    spacing: 6,
                                    children: [
                                      for (final k in active)
                                        InputChip(
                                          label: Text(label(k)),
                                          onDeleted: () =>
                                              change(() => active.remove(k)),
                                        ),
                                    ],
                                  ),
                                ),
                            ],
                          ],
                          if (songs) ...[
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                spacing: 6,
                                children: [
                                  for (final (i, name) in _groups.indexed)
                                    ChoiceChip(
                                      label: Text(name),
                                      selected: i == group,
                                      onSelected: (_) => update(() {
                                        group = i;
                                        term = '';
                                      }),
                                    ),
                                ],
                              ),
                            ),
                            if (group == 1)
                              SwitchListTile(
                                title: const Text('Incluir subcarpetas'),
                                value: recursive,
                                onChanged: (v) => update(() => recursive = v),
                              ),
                            if (data.options[group].length > 8)
                              TextField(
                                key: ValueKey((group, fieldKey)),
                                decoration: const InputDecoration(
                                  hintText: 'Buscar criterio',
                                ),
                                onChanged: (s) => update(() => term = s),
                              ),
                            if (values.isEmpty) const Text('Sin opciones'),
                          ],
                        ],
                      ),
                    ),
                    if (songs)
                      SliverList.builder(
                        itemCount: values.length,
                        itemBuilder: (_, i) {
                          final k = values[i];
                          return CheckboxListTile(
                            value: active.contains(k),
                            title: Text(k.label),
                            onChanged: (v) {
                              change(() {
                                if (v == true) {
                                  active.add(k);
                                } else {
                                  active.remove(k);
                                }
                              });
                            },
                          );
                        },
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
