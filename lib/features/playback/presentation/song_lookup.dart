import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:lucide_flutter/lucide_flutter.dart';

import '../../../app/theme/inferno_widgets.dart';
import '../../../app/theme/app_theme.dart';
import '../data/music_lookup.dart';
import '../domain/lyrics.dart';
import 'song_title.dart';

class SongLookup extends StatefulWidget {
  const SongLookup(
    this.query, {
    super.key,
    required this.art,
    this.lyrics = false,
    this.seconds = 0,
    this.isrc = '',
    this.mbid = '',
    this.title = '',
    this.artist = '',
    this.album = '',
  });
  final String title, artist, album;
  final String query;
  final bool art, lyrics;
  final int seconds;
  final String isrc, mbid;
  @override
  State<SongLookup> createState() => _LookupState();
}

class _LookupState extends State<SongLookup> {
  late final input = TextEditingController(
    text: widget.title.isNotEmpty ? widget.title : widget.query,
  );
  late final artist = TextEditingController(text: widget.artist);
  late final album = TextEditingController(text: widget.album);
  bool expanded = false;

  MusicLookup client = MusicLookup();
  final images = <String, Future<Uint8List>>{};
  List<Map<String, String>>? results;
  String? error;
  bool selecting = false;
  Map<String, String>? selected;
  Timer? debounce;
  @override
  void initState() {
    super.initState();
    schedule();
  }

  void schedule() {
    debounce?.cancel();
    if (input.text.trim().isEmpty &&
        !(widget.art && album.text.trim().isNotEmpty)) {
      return;
    }
    debounce = Timer(const Duration(milliseconds: 350), search);
  }

  void changed(String text) {
    schedule();
    client.cancel();
    client = MusicLookup();
    setState(() {
      results = null;
      error = null;
      selecting = false;
      running = null;
      busy = false;
      selected = null;
      images.clear();
    });
  }

  String? running;
  bool quality = false;
  bool busy = false;

  @override
  void dispose() {
    debounce?.cancel();
    input.dispose();
    artist.dispose();
    album.dispose();
    client.cancel();
    super.dispose();
  }

  Future<void> search() async {
    debounce?.cancel();
    final title = input.text.trim();
    final band = artist.text.trim();
    final disc = album.text.trim();
    final query = [title, band, disc].where((v) => v.isNotEmpty).join(' ');
    if (title.isEmpty && (!widget.art || disc.isEmpty)) {
      setState(
        () => error = widget.art
            ? 'Escribe el título o el álbum.'
            : 'Escribe el título de la canción.',
      );
      return;
    }
    if (running == query || selecting) return;
    running = query;
    client.cancel();
    final job = client = MusicLookup();
    final preset =
        title == widget.title.trim() &&
        band == widget.artist.trim() &&
        disc == widget.album.trim();
    setState(() {
      selected = null;
      images.clear();
      results = null;
      error = null;
      busy = true;
    });
    try {
      if (!mounted || client != job) return;
      final request = MusicQuery(
        widget.lyrics
            ? SearchKind.lyrics
            : widget.art
            ? SearchKind.artwork
            : SearchKind.metadata,
        query,
        title: title,
        artist: band,
        album: disc,
        seconds: title == widget.title.trim() && band == widget.artist.trim()
            ? widget.seconds
            : 0,
        isrc: preset ? widget.isrc : '',
        mbid: preset ? widget.mbid : '',
      );
      final rows = await job.lookup(request);
      if (!mounted || client != job) return;
      if (!widget.art) {
        setState(() => results = rows);
        return;
      }
      final issue = await loadCovers(job, rows);
      if (mounted && client == job && results!.isEmpty) {
        setState(() => error = (issue ?? job.primaryFailure)?.message);
      }
    } catch (e) {
      if (mounted && client == job) {
        final failure = LookupFailure.from(e);
        setState(() {
          error = e is FormatException ? e.message : failure.message;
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

  int pixels(Map<String, String> row) {
    final sides = row['dimensions']?.split(' × ');
    return sides == null ? 0 : int.parse(sides.first) * int.parse(sides.last);
  }

  int compareCovers(Map<String, String> a, Map<String, String> b) {
    final size = pixels(b).compareTo(pixels(a));
    if (quality && size != 0) return size;
    final rank = int.parse(b['score']!).compareTo(int.parse(a['score']!));
    return rank != 0 ? rank : size;
  }

  Future<Uint8List> fingerprint(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 12,
      targetHeight: 12,
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        return (await image.toByteData())!.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  bool similar(Uint8List a, Uint8List b) {
    var distance = 0;
    for (var i = 0; i < a.length; i++) {
      distance += (a[i] - b[i]).abs();
      if (distance > 3 * a.length) return false;
    }
    return true;
  }

  Future<LookupFailure?> loadCovers(MusicLookup job, LookupRows rows) async {
    // Keep space for other releases even when one album has dozens of editions.
    final albums = <String, int>{};
    final covers = <Map<String, String>>[], extra = <Map<String, String>>[];
    for (final row in rows) {
      final album = searchTerm(row['album'] ?? '').toLowerCase();
      final n = albums.update(album, (n) => n + 1, ifAbsent: () => 1);
      (n <= 8 ? covers : extra).add(row);
      if (covers.length == 16) break;
    }
    covers.addAll(extra.take(16 - covers.length));
    final found = <Map<String, String>>[];
    final prints = <Uint8List>[];
    final unique = <Map<String, String>>[];
    LookupFailure? failure;
    var index = 0;
    var halted = false;
    Future<void> worker() async {
      while (mounted && client == job && !halted && index < covers.length) {
        final row = covers[index++];
        try {
          final bytes = await image(row);
          if (!mounted || job != client) return;
          final print = await fingerprint(bytes);
          if (!mounted || job != client) return;
          final duplicate = prints.indexWhere((other) => similar(print, other));
          if (duplicate < 0) {
            prints.add(print);
            unique.add(row);
            found.add(row);
            setState(() {
              found.sort(compareCovers);
              results = found;
            });
          }
          try {
            await job.dimensions(row);
          } on LookupFailure catch (e) {
            if (e == LookupFailure.limited || e == LookupFailure.busy) {
              halted = true;
            }
          }
          if (!mounted || job != client) return;
          final slot = duplicate >= 0 ? duplicate : prints.indexOf(print);
          if (unique[slot] != row) {
            final old = unique[slot];
            if (old != selected &&
                (pixels(row) > pixels(old) ||
                    pixels(row) == pixels(old) &&
                        compareCovers(row, old) < 0)) {
              unique[slot] = row;
              if (int.parse(old['score']!) > int.parse(row['score']!)) {
                row['score'] = old['score']!;
              }
              found[found.indexOf(old)] = row;
            }
          }
          if (row['dimensions'] != null) {
            setState(() => found.sort(compareCovers));
          }
        } catch (e) {
          final reason = LookupFailure.from(e);
          if (reason == LookupFailure.missing) continue;
          failure ??= reason;
          if (const {
            LookupFailure.limited,
            LookupFailure.busy,
            LookupFailure.disabled,
            LookupFailure.offline,
            LookupFailure.dns,
          }.contains(reason)) {
            halted = true;
          }
        }
      }
    }

    await Future.wait(List.generate(3, (_) => worker()));
    if (mounted && client == job) setState(() => results = found);
    return failure;
  }

  Future<Uint8List> image(Map<String, String> row) =>
      images.putIfAbsent(row['image']!, () => client.thumbnail(row));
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

  void report(Object e) {
    if (!mounted) return;
    setState(
      () => error = e is FormatException
          ? e.message
          : LookupFailure.from(e).message,
    );
  }

  Future<void> externalSearch() async {
    FocusScope.of(context).unfocus();
    try {
      await MusicLookup.googleImages(
        [
          artist.text,
          album.text,
          input.text,
        ].map((s) => s.trim()).where((s) => s.isNotEmpty).toSet().join(' '),
      );
    } catch (e) {
      report(e);
    }
  }

  Future<void> openCover(Map<String, String> row, {bool apply = false}) async {
    if (selecting) return;
    debounce?.cancel();
    FocusScope.of(context).unfocus();
    final job = client;
    setState(() {
      selecting = true;
      error = null;
    });
    try {
      final bytes = await job.cover(row);
      if (!mounted || job != client) return;
      if (!apply) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            scrollable: true,
            title: Text(row['album'] ?? row['title'] ?? 'Carátula'),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: 1,
                  child: InteractiveViewer(
                    maxScale: 5,
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      cacheWidth: row['dimensions']!
                          .split(' × ')
                          .map(int.parse)
                          .first
                          .clamp(1, 1200),
                      errorBuilder: (_, _, _) =>
                          const Icon(LucideIcons.imageOff),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '${row['dimensions']} px',
                  style: Theme.of(ctx).textTheme.titleMedium,
                ),
                Text(
                  [
                    row['artist'],
                    row['edition'],
                    row['country'],
                    row['year'],
                  ].nonNulls.join(' · '),
                ),
                const Text(
                  'MusicBrainz · Cover Art Archive',
                  style: TextStyle(color: Inferno.muted),
                ),
                if (row['source'] case final String source)
                  SelectableText(
                    source,
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                const SizedBox(height: 8),
                const Text(
                  'Usa solo imágenes que tengas permiso para guardar.',
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Volver'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Aplicar carátula'),
              ),
            ],
          ),
        );
        if (ok != true || !mounted || job != client) return;
      }
      Navigator.pop(context, <String, dynamic>{'bytes': bytes});
    } catch (e) {
      if (job == client) report(e);
    } finally {
      if (mounted && job == client) setState(() => selecting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = results ?? [];
    final type = Theme.of(context).textTheme;
    final apply = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (selected != null)
          Text(
            [
              selected!['album'] ?? selected!['title'],
              selected!['year'],
              selected!['country'],
              selected!['dimensions'],
            ].nonNulls.join(' · '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: type.bodySmall,
          ),
        Row(
          children: [
            if (selected != null)
              IconButton(
                tooltip: 'Vista previa',
                onPressed: selecting ? null : () => openCover(selected!),
                icon: const Icon(LucideIcons.zoomIn),
              ),
            Expanded(
              child: FilledButton(
                onPressed: selected == null || selecting
                    ? null
                    : () => openCover(selected!, apply: true),
                child: const Text('Aplicar carátula'),
              ),
            ),
          ],
        ),
      ],
    );
    return LayoutBuilder(
      builder: (ctx, space) {
        final fixed =
            space.maxHeight > 320 &&
            MediaQuery.textScalerOf(context).scale(14) < 24;
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: CustomScrollView(
                shrinkWrap: rows.isEmpty,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InfernoPanelTitle(
                          widget.lyrics
                              ? 'Buscar letra'
                              : widget.art
                              ? 'Buscar carátula'
                              : 'Buscar metadatos',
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
                            labelText: 'Título',
                            hintText: 'Nombre de la canción',
                            prefixIcon: IconButton(
                              tooltip: 'Buscar',
                              onPressed: search,
                              icon: const Icon(LucideIcons.search, size: 18),
                            ),
                            suffixIcon: IconButton(
                              tooltip: 'Limpiar búsqueda',
                              onPressed: () {
                                input.clear();
                                artist.clear();
                                album.clear();
                                changed('');
                              },
                              icon: const Icon(LucideIcons.x, size: 17),
                            ),
                          ),
                        ),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: Inferno.ink,
                            ),
                            onPressed: () =>
                                setState(() => expanded = !expanded),
                            icon: Icon(
                              expanded
                                  ? LucideIcons.chevronUp
                                  : LucideIcons.chevronDown,
                              size: 16,
                            ),
                            label: Text(
                              widget.art &&
                                      !expanded &&
                                      (artist.text.trim() + album.text.trim())
                                          .isNotEmpty
                                  ? [
                                      artist.text,
                                      album.text,
                                    ].where((s) => s.isNotEmpty).join(' · ')
                                  : 'Artista y álbum',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                        if (expanded) ...[
                          for (final field in [
                            (artist, 'Artista'),
                            (album, 'Álbum'),
                          ])
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: TextField(
                                controller: field.$1,
                                onChanged: changed,
                                onSubmitted: (_) => search(),
                                textInputAction: TextInputAction.search,
                                maxLength: 200,
                                decoration: InputDecoration(
                                  labelText: field.$2,
                                  counterText: '',
                                ),
                              ),
                            ),
                        ],
                        if (widget.art) ...[
                          Wrap(
                            spacing: 8,
                            children: [
                              ActionChip(
                                avatar: const Icon(
                                  LucideIcons.refreshCw,
                                  size: 16,
                                ),
                                label: const Text('Automática'),
                                onPressed: busy || selecting ? null : search,
                              ),
                              ActionChip(
                                avatar: const Icon(
                                  LucideIcons.externalLink,
                                  size: 16,
                                ),
                                label: const Text('Google Imágenes'),
                                onPressed: selecting ? null : externalSearch,
                              ),
                            ],
                          ),
                          if (rows.isNotEmpty)
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Cover Art Archive',
                                    style: type.labelMedium,
                                  ),
                                ),
                                PopupMenuButton<bool>(
                                  tooltip: 'Ordenar carátulas',
                                  onSelected: (v) => setState(() {
                                    quality = v;
                                    rows.sort(compareCovers);
                                  }),
                                  itemBuilder: (_) => [
                                    for (final option in [false, true])
                                      CheckedPopupMenuItem(
                                        value: option,
                                        checked: quality == option,
                                        child: Text(
                                          option ? 'Resolución' : 'Relevancia',
                                        ),
                                      ),
                                  ],
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 10,
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          LucideIcons.arrowDownWideNarrow,
                                          size: 16,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          quality ? 'Resolución' : 'Relevancia',
                                          style: type.labelMedium,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                        SizedBox(
                          height: 4,
                          child: busy || selecting
                              ? const LinearProgressIndicator()
                              : null,
                        ),

                        if (error != null) ...[
                          Text(error!),
                          TextButton(
                            onPressed: search,
                            child: const Text('Reintentar'),
                          ),
                        ],
                        if (!busy && error == null && rows.isEmpty)
                          Text(
                            results == null
                                ? 'Introduce los datos de búsqueda.'
                                : 'Sin coincidencias. Revisa el título o quita el álbum.',
                          ),
                      ],
                    ),
                  ),
                  if (widget.art)
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount:
                              (space.maxWidth /
                                      MediaQuery.textScalerOf(context)
                                          .scale(98))
                                  .floor()
                                  .clamp(1, 5),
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
                              key: ValueKey(row['image']),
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
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: 0,
                                    child: ColoredBox(
                                      color: Inferno.background.withValues(
                                        alpha: .84,
                                      ),
                                      child: Padding(
                                        padding: const EdgeInsets.all(4),
                                        child: Text(
                                          row['dimensions'] ??
                                              [
                                                row['edition'],
                                                row['year'],
                                              ].nonNulls.join(' · '),
                                          textAlign: TextAlign.center,
                                          style: type.labelSmall,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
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
                                                openCover(row);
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
                        if (widget.lyrics) {
                          return ExpansionTile(
                            key: ValueKey(row),
                            title: SongTitle(
                              row['title']!,
                              trackUri: null,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            subtitle: Text(
                              [
                                row['artist'],
                                row['album'],
                                if (row['seconds'] != '') "${row['seconds']} s",
                                row['synced'] == 'true'
                                    ? 'Sincronizada'
                                    : 'Estática',
                                row['match'],
                              ].nonNulls.where((s) => s.isNotEmpty).join(' · '),
                            ),
                            children: [
                              Padding(
                                padding: const EdgeInsets.all(14),
                                child: Builder(
                                  builder: (context) {
                                    try {
                                      final text = plainLyrics(row['lyrics']!);
                                      return ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxHeight:
                                              MediaQuery.sizeOf(context)
                                                  .height *
                                              .34,
                                        ),
                                        child: SingleChildScrollView(
                                          primary: false,
                                          child: Text(
                                            text,
                                            style: const TextStyle(
                                              height: 1.55,
                                            ),
                                          ),
                                        ),
                                      );
                                    } on FormatException {
                                      return const Text(
                                        'No se pudo mostrar esta letra.',
                                      );
                                    }
                                  },
                                ),
                              ),
                              const Text(
                                'Guarda solo letras que tengas permiso para usar.',
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(context, row),
                                child: const Text('Aplicar letra'),
                              ),
                            ],
                          );
                        }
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
                              row['provider'],
                              row['edition'],
                              if (row['seconds'] != null) '${row['seconds']} s',
                              row['match'],
                            ].nonNulls.join(' · '),
                          ),
                          onTap: selecting
                              ? null
                              : () async {
                                  final job = client;
                                  setState(() => selecting = true);
                                  try {
                                    final enriched = await job.details(row);
                                    if (context.mounted && client == job) {
                                      Navigator.pop(context, enriched);
                                    }
                                  } on LookupFailure catch (e) {
                                    if (mounted && client == job) {
                                      setState(() => error = e.message);
                                    }
                                  } finally {
                                    if (mounted) {
                                      setState(() => selecting = false);
                                    }
                                  }
                                },
                        );
                      },
                    ),
                  if (!fixed && widget.art && rows.isNotEmpty)
                    SliverToBoxAdapter(child: apply),
                ],
              ),
            ),
            if (fixed && widget.art && rows.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 8), child: apply),
          ],
        );
      },
    );
  }
}
