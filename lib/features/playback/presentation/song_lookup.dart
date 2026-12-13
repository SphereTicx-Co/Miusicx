import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:lucide_flutter/lucide_flutter.dart';

import '../../../app/theme/inferno_widgets.dart';
import '../../../app/theme/app_theme.dart';
import '../data/music_lookup.dart';

class SongLookup extends StatefulWidget {
  const SongLookup(
    this.query, {
    super.key,
    required this.art,
    this.title = '',
    this.artist = '',
    this.album = '',
  });
  final String title, artist, album;
  final String query;
  final bool art;
  @override
  State<SongLookup> createState() => _LookupState();
}

class _LookupState extends State<SongLookup> {
  late final input = TextEditingController(text: widget.query);
  MusicLookup client = MusicLookup();
  final images = <String, Future<Uint8List>>{};
  List<Map<String, String>>? results;
  String? error;
  Timer? debounce;
  bool selecting = false;
  Map<String, String>? selected;
  @override
  void initState() {
    super.initState();
    if (input.text.trim().isNotEmpty) {
      debounce = Timer(const Duration(milliseconds: 250), search);
    }
  }

  void changed(String text) {
    debounce?.cancel();
    client.cancel();
    client = MusicLookup();
    setState(() {
      notice = null;
      results = null;
      error = null;
      running = null;
      busy = false;
      selected = null;
      images.clear();
    });
    if (text.trim().isNotEmpty) {
      debounce = Timer(const Duration(milliseconds: 480), search);
    }
  }

  (String, bool)? running;
  String? notice;
  bool busy = false;
  bool commons = false;
  @override
  void dispose() {
    debounce?.cancel();
    input.dispose();
    client.cancel();
    super.dispose();
  }

  Future<void> search() async {
    debounce?.cancel();
    final query = input.text.trim();
    if (query.isEmpty || running == (query, commons)) return;
    running = (query, commons);
    client.cancel();
    final job = client = MusicLookup();
    final preset = query == widget.query.trim() && widget.title.isNotEmpty;
    setState(() {
      selected = null;
      images.clear();
      results = null;
      error = null;
      notice = null;
      busy = true;
    });
    try {
      final rows = await job.search(
        query,
        commons: commons,
        art: widget.art,
        title: preset ? widget.title : '',
        artist: preset ? widget.artist : '',
        album: preset ? widget.album : '',
      );
      if (!mounted || client != job) return;
      if (job.primaryFailure case final failure?) {
        setState(() => notice = 'MusicBrainz · ${failure.message}');
      }
      if (!widget.art) {
        setState(() => results = rows);
        return;
      }
      final failure = await loadCovers(job, rows);
      if (!mounted || client != job) return;
      if (results!.isEmpty && !commons && failure != LookupFailure.offline) {
        if (failure != null) {
          setState(() => notice = 'Cover Art Archive · ${failure.message}');
        }
        final alternative = await job.commonsImages(query);
        if (!mounted || client != job) return;
        final second = await loadCovers(job, alternative);
        if (mounted && client == job && second != null) {
          setState(() => error = second.message);
        }
      } else if (failure != null) {
        setState(() => error = failure.message);
      }
    } catch (e) {
      if (mounted && client == job) {
        final failure = LookupFailure.from(e);
        setState(() {
          if (job.primaryFailure case final first?) {
            notice ??= 'MusicBrainz · ${first.message}';
          }
          error = failure.message;
        });
      }
    } finally {
      if (mounted && client == job) {
        setState(() {
          busy = false;
          running = null;
        });
      }
    }
  }

  Future<LookupFailure?> loadCovers(
    MusicLookup job,
    List<Map<String, String>> rows,
  ) async {
    final seen = <String>{};
    final covers = rows
        .where((e) => e['image'] != null && seen.add(e['image']!))
        .take(18)
        .toList();
    final found = <Map<String, String>>[];
    LookupFailure? failure;
    var index = 0;
    var halted = false;
    Future<void> worker() async {
      while (mounted && client == job && !halted && index < covers.length) {
        final row = covers[index++];
        try {
          await image(row);
          if (mounted && client == job) {
            setState(() {
              found.add(row);
              results = found;
            });
          }
        } catch (e) {
          final reason = LookupFailure.from(e);
          if (reason == LookupFailure.missing) continue;
          failure ??= reason;
          if (reason == LookupFailure.limited ||
              reason == LookupFailure.busy ||
              reason == LookupFailure.offline ||
              reason == LookupFailure.dns ||
              reason == LookupFailure.tls ||
              reason == LookupFailure.timeout ||
              reason == LookupFailure.unavailable) {
            halted = true;
          }
        }
      }
    }

    await Future.wait(
      List.generate(
        job.source.startsWith('Wikimedia') ? 2 : 3,
        (_) => worker(),
      ),
    );
    if (mounted && client == job) setState(() => results = found);
    return failure;
  }

  Future<Uint8List> image(Map<String, String> row) =>
      images.putIfAbsent(row['image']!, () => client.fetch(row['image']!));
  Widget thumbnail(Map<String, String> row) => FutureBuilder<Uint8List>(
    future: row['image'] == null ? null : image(row),
    builder: (_, state) => state.hasData
        ? Image.memory(
            state.data!,
            cacheWidth: 240,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const Icon(LucideIcons.image),
          )
        : const Icon(LucideIcons.disc),
  );
  Future<void> preview(Map<String, String> row) async {
    if (selecting) return;
    setState(() {
      selecting = true;
      error = null;
    });
    final job = client;
    try {
      final data = await image(row);
      if (!mounted || job != client) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(row['title'] ?? ''),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.memory(data, cacheWidth: 600),
                Text(row['artist'] ?? ''),
                SelectableText(row['source'] ?? ''),
                if (!row.containsKey('full'))
                  const Text(
                    'La portada conserva los derechos de su autor. Selecciona solo imágenes que tengas permiso para guardar.',
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Seleccionar'),
            ),
          ],
        ),
      );
      if (ok != true || !mounted || job != client) return;
      final full = await job.fetch(
        row['full'] ?? row['image']!.replaceFirst('front-250', 'front-500'),
      );
      if (mounted && job == client) {
        Navigator.pop(context, <String, dynamic>{'bytes': full});
      }
    } catch (e) {
      if (mounted && job == client) {
        setState(() => error = LookupFailure.from(e).message);
      }
    } finally {
      if (mounted) setState(() => selecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = results ?? [];
    final type = Theme.of(context).textTheme;
    final apply = SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: Inferno.background,
          foregroundColor: Inferno.ink,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        onPressed: selected == null || selecting
            ? null
            : () => preview(selected!),
        icon: const Icon(LucideIcons.download, size: 18),
        label: Text('Descargar y aplicar carátula', style: type.titleSmall),
      ),
    );
    return LayoutBuilder(
      builder: (ctx, space) {
        final fixed =
            space.maxHeight > 320 &&
            MediaQuery.textScalerOf(context).scale(14) < 24;
        return Column(
          children: [
            Expanded(
              child: CustomScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InfernoPanelTitle(
                          widget.art ? 'Buscar carátula' : 'Buscar metadatos',
                          trailing: IconButton(
                            tooltip: 'Cerrar',
                            icon: const Icon(LucideIcons.x, size: 19),
                            onPressed: () => Navigator.pop(context),
                          ),
                        ),
                        TextField(
                          controller: input,
                          onChanged: changed,
                          maxLength: 200,
                          textInputAction: TextInputAction.search,
                          onSubmitted: (_) => search(),
                          decoration: InputDecoration(
                            counterText: '',
                            hintText: 'Título, artista o álbum',
                            prefixIcon: IconButton(
                              tooltip: 'Buscar',
                              onPressed: search,
                              icon: const Icon(LucideIcons.search, size: 18),
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                        ),
                        if (widget.art)
                          Wrap(
                            spacing: 8,
                            children: [
                              for (final source in [false, true])
                                ChoiceChip(
                                  label: Text(source ? 'Wikimedia' : 'Álbumes'),
                                  selected: commons == source,
                                  onSelected: (_) {
                                    if (commons == source) return;
                                    setState(() => commons = source);
                                    search();
                                  },
                                ),
                            ],
                          ),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(client.source, style: type.bodySmall),
                        ),
                        SizedBox(
                          height: 4,
                          child: busy || selecting
                              ? const LinearProgressIndicator()
                              : null,
                        ),
                        if (notice != null) Text(notice!),
                        if (error != null) Text(error!),
                        if (!busy && error == null && rows.isEmpty)
                          Text(
                            results == null
                                ? 'Introduce un título, artista o álbum.'
                                : LookupFailure.missing.message,
                          ),
                      ],
                    ),
                  ),
                  if (widget.art)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: space.maxWidth < 245 ? 2 : 3,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                        ),
                        itemCount: rows.length,
                        itemBuilder: (_, i) {
                          final row = rows[i];
                          final active = identical(selected, row);
                          return Semantics(
                            button: true,
                            selected: active,
                            label: [
                              row['title'],
                              row['artist'],
                            ].nonNulls.join(' · '),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(12),
                              child: Stack(
                                fit: StackFit.expand,
                                children: [
                                  thumbnail(row),
                                  AnimatedContainer(
                                    duration: Inferno.motion(context),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        width: 3,
                                        color: active
                                            ? Inferno.red
                                            : Colors.transparent,
                                      ),
                                    ),
                                  ),
                                  if (active)
                                    const Positioned(
                                      top: 6,
                                      right: 6,
                                      child: CircleAvatar(
                                        radius: 12,
                                        backgroundColor: Inferno.red,
                                        child: Icon(
                                          LucideIcons.check,
                                          size: 16,
                                          color: Inferno.background,
                                        ),
                                      ),
                                    ),
                                  Material(
                                    type: MaterialType.transparency,
                                    child: InkWell(
                                      onTap: selecting
                                          ? null
                                          : () {
                                              FocusScope.of(context).unfocus();
                                              if (active) {
                                                preview(row);
                                              } else {
                                                setState(() => selected = row);
                                              }
                                            },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    )
                  else
                    SliverList.builder(
                      itemCount: rows.length,
                      itemBuilder: (_, i) {
                        final row = rows[i];
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: SizedBox.square(
                            dimension: 48,
                            child: thumbnail(row),
                          ),
                          title: Text(row['title']!),
                          subtitle: Text(
                            [
                              row['artist'],
                              row['album'],
                              row['year'],
                            ].nonNulls.join(' · '),
                          ),
                          onTap: () => Navigator.pop(context, row),
                        );
                      },
                    ),
                  if (!fixed && widget.art) SliverToBoxAdapter(child: apply),
                ],
              ),
            ),
            if (fixed && widget.art)
              Padding(padding: const EdgeInsets.only(top: 8), child: apply),
          ],
        );
      },
    );
  }
}
