import 'package:material_ui/material_ui.dart';
import 'package:lucide_flutter/lucide_flutter.dart';

import '../../../app/theme/app_theme.dart';
import '../data/lyric_store.dart';
import '../domain/lyrics.dart';
import '../domain/lyric_edit.dart';
import 'playback_controller.dart';
import 'lyric_actions.dart';
import 'song_title.dart';
import 'verse_view.dart';
import 'lyric_sync_list.dart';
import 'playback_timeline.dart';
import '../../../app/theme/inferno_widgets.dart';

class LyricEditor extends StatefulWidget {
  const LyricEditor(this.player, this.store, {super.key});
  final PlaybackController player;
  final LyricStore store;
  @override
  State<LyricEditor> createState() => _EditorState();
}

class _EditorState extends State<LyricEditor> {
  late final store = widget.store;
  late final title = widget.player.state.title ?? 'Letra';
  late LyricEdit edit = LyricEdit.open(store.draft ?? store.text);
  late final input = TextEditingController(text: edit.text);
  final undo = <LyricEdit>[], redo = <LyricEdit>[];
  late final int duration;
  @override
  void initState() {
    super.initState();
    duration = widget.player.state.duration.inMilliseconds;
  }

  bool sync = false, busy = false, dirty = false;
  Timeline? preview;
  DateTime? typing;

  @override
  void dispose() {
    input.dispose();

    super.dispose();
  }

  void notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..removeCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(text),
            behavior: SnackBarBehavior.floating,
            margin: EdgeInsets.only(
              bottom: MediaQuery.sizeOf(context).height * .25,
              left: 12,
              right: 12,
            ),
          ),
        );
    }
  }

  int get cursor {
    final offset = input.selection.start.clamp(0, input.text.length);
    return '\n'.allMatches(input.text.substring(0, offset)).length;
  }

  void apply(LyricEdit next, {bool typed = false, bool history = false}) {
    if (identical(next, edit)) return;
    final now = DateTime.now();
    if (!history) {
      if (!typed ||
          typing == null ||
          now.difference(typing!).inMilliseconds > 550) {
        undo.add(edit);
        final limit = (250000 ~/ edit.lines.length).clamp(2, 60);
        if (undo.length > limit) undo.removeRange(0, undo.length - limit);
      }
      redo.clear();
    }
    typing = typed ? now : null;
    setState(() {
      edit = next;
      dirty = true;
    });
    if (!typed && !sync) showText();
  }

  void showText() {
    final text = edit.text;
    final offset = edit.lines
        .take(edit.index)
        .fold<int>(0, (n, v) => n + v.text.length + 1);
    input.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset.clamp(0, text.length)),
    );
  }

  void mode(bool timing) {
    if (timing == sync) return;
    FocusScope.of(context).unfocus();
    typing = null;
    if (timing) {
      if (input.text.contains(RegExp(r'^\s*\[\d+:', multiLine: true))) {
        try {
          apply(LyricEdit.open(input.text));
        } on FormatException {
          notice('Revisa las marcas LRC.');
          return;
        }
      }
      final atEnd =
          input.selection.isCollapsed &&
          input.selection.start == input.text.length;
      final i = atEnd
          ? edit.rows.where((n) => edit.lines[n].ms == null).firstOrNull ??
                edit.next(0)
          : edit.next(input.selection.isValid ? cursor : edit.index);
      edit = edit.select(i == edit.lines.length ? edit.next(0) : i);
    } else {
      showText();
    }
    setState(() => sync = timing);
  }

  int get limit {
    final state = widget.player.state;
    return state.trackUri == store.uri && state.duration.inMilliseconds > 0
        ? state.duration.inMilliseconds
        : duration;
  }

  void select(int i) {
    if (i < 0 || i >= edit.lines.length) return;
    setState(() => edit = edit.select(i));
  }

  void mark() {
    final state = widget.player.state;
    final i = edit.index;
    if (i >= edit.lines.length || state.trackUri != store.uri) return;
    final ms = state.position.inMilliseconds - store.delay;
    final issue = edit.checkTime(i, ms, limit, store.delay);
    if (issue != null) {
      notice(issue);
      return;
    }
    apply(edit.stamp(i, ms, advance: true));
  }

  Future<void> changeTime(int i) async {
    select(i);
    final existing = edit.lines[i].ms;
    final state = widget.player.state;
    final initial =
        existing ??
        (state.trackUri == store.uri
            ? state.position.inMilliseconds - store.delay
            : 0);
    var time = lyricClock(initial);
    String? error;
    int revision = 0;
    int? readTime() {
      final value = time.trim().replaceAll(',', '.');
      if (!RegExp(r'^\d{1,5}:[0-5]\d(?:\.\d{1,3})?$').hasMatch(value)) {
        return null;
      }
      return parseLyrics('[$value]').first.ms;
    }

    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          void adjust(int step) {
            final ms = readTime();
            final next = ms == null ? null : ms + step;
            update(() {
              error = next == null
                  ? 'Usa el formato 01:32.944'
                  : edit.checkTime(i, next, limit, store.delay);
              if (next != null && error == null) {
                time = lyricClock(next);
                revision++;
              }
            });
          }

          return AlertDialog(
            scrollable: true,
            title: Text('Verso ${edit.rows.indexOf(i) + 1}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  edit.lines[i].text,
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
                const SizedBox(height: 14),
                TextFormField(
                  key: ValueKey(revision),
                  initialValue: time,
                  onChanged: (v) => time = v,
                  decoration: InputDecoration(
                    labelText: 'Tiempo · mm:ss.mmm',
                    errorText: error,
                    errorMaxLines: 3,
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Ajustar este verso · ms',
                  style: TextStyle(color: Inferno.muted),
                ),
                TimeSteps(adjust),
              ],
            ),
            actions: [
              if (existing != null)
                IconButton(
                  tooltip: 'Quitar marca',
                  icon: const Icon(LucideIcons.trash2, color: Inferno.orange),
                  onPressed: () => Navigator.pop(ctx, -1),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed: () {
                  final ms = readTime();
                  final issue = ms == null
                      ? 'Usa el formato 01:32.944'
                      : edit.checkTime(i, ms, limit, store.delay);
                  if (issue != null) {
                    update(() => error = issue);
                    return;
                  }
                  Navigator.pop(ctx, ms);
                },
                child: const Text('Aplicar'),
              ),
            ],
          );
        },
      ),
    );
    if (mounted && result != null) {
      apply(edit.stamp(i, result < 0 ? null : result));
    }
  }

  Future<void> globalTime() async {
    int delta = 0;
    final result = await showModalBottomSheet<LyricEdit>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) {
          final next = edit.shift(delta);
          final issue = next.issue(limit, store.delay);
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Ajustar toda la letra',
                    style: Theme.of(ctx).textTheme.titleLarge,
                  ),
                  Text(
                    '${edit.timeline.indices.length} marcas · ${delta > 0 ? "+" : ""}$delta ms',
                    style: const TextStyle(color: Inferno.muted),
                  ),
                  TimeSteps(
                    (step) => update(() => delta += step),
                    reset: () => update(() => delta = 0),
                  ),
                  if (issue != null)
                    Text(issue, style: const TextStyle(color: Inferno.orange)),
                  FilledButton(
                    onPressed: issue != null || delta == 0
                        ? null
                        : () => Navigator.pop(ctx, next),
                    child: const Text('Aplicar a todas las marcas'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (mounted && result != null) apply(result);
  }

  Future<void> draft() async {
    final raw = edit.raw;
    if (raw.trim().isEmpty) throw const FormatException();
    parseLyrics(raw);
    await store.update((next) => next.draft = raw);
    if (mounted) {
      setState(() => dirty = edit.raw != raw);
      notice('Borrador guardado');
    }
  }

  Future<void> leave() async {
    if (busy) return;
    if (preview != null) {
      setState(() => preview = null);

      return;
    }
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Guardar los cambios?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Seguir editando'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'exit'),
            child: const Text('Descartar cambios'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'draft'),
            child: const Text('Guardar borrador'),
          ),
        ],
      ),
    );
    if (!mounted || result == null) return;
    if (result == 'draft') await action('draft');
    if (mounted && (result == 'exit' || !dirty)) Navigator.pop(context, false);
  }

  Future<void> action(String key) async {
    if (busy) return;
    busy = true;
    try {
      if (const {'save', 'lrc', 'preview'}.contains(key)) {
        final candidate =
            !sync && input.text.contains(RegExp(r'^\s*\[\d+:', multiLine: true))
            ? LyricEdit.open(edit.raw)
            : edit;
        final issue = candidate.issue(limit, store.delay);
        if (issue != null) {
          notice(issue);
          return;
        }
      }
      switch (key) {
        case 'up':
        case 'down':
          final i = sync ? edit.index : cursor;
          if (i < edit.lines.length) {
            apply(edit.move(i, i + (key == 'up' ? -1 : 1)));
          }
        case 'import':
          final text = await LyricStore.pick();
          if (text == null || !mounted) return;
          if (edit.raw.trim().isNotEmpty &&
              !await confirmLyric(
                context,
                '¿Reemplazar el texto?',
                'Podrás deshacer la importación.',
                'Importar',
              )) {
            return;
          }
          if (mounted) apply(LyricEdit.open(text));
        case 'draft':
          await draft();
        case 'discard':
          if (!await confirmLyric(
            context,
            '¿Eliminar el borrador?',
            'Volverás a la letra aplicada y perderás los cambios sin guardar.',
            'Eliminar',
          )) {
            return;
          }
          await store.update((next) => next.draft = null);
          if (mounted) Navigator.pop(context, false);
        case 'txt':
        case 'lrc':
          if (await LyricStore.export(
            edit.raw,
            title,
            plain: key == 'txt',
            delay: store.delay,
          )) {
            notice('Letra exportada');
          }
        case 'save':
          final raw = edit.raw;
          if (parseLyrics(raw).isEmpty) throw const FormatException();
          const name = 'Mi edición';
          if (store.sources.containsKey(name) &&
              store.sources[name] != raw &&
              !await confirmLyric(
                context,
                '¿Reemplazar mi edición?',
                'Las demás letras se conservarán.',
                'Reemplazar',
              )) {
            return;
          }
          await store.apply(name, value: raw, clearDraft: true);
          if (mounted) Navigator.pop(context, true);
        case 'preview':
          final lines = parseLyrics(edit.raw);
          if (lines.isEmpty) throw const FormatException();
          FocusScope.of(context).unfocus();
          setState(() => preview = Timeline(lines));
      }
    } on Exception {
      notice('Revisa el contenido de la letra, el espacio y los permisos.');
    } finally {
      busy = false;
    }
  }

  void jump(int seconds) {
    final state = widget.player.state;
    if (state.trackUri != store.uri || !state.canSeek) return;
    widget.player.seek(
      Duration(
        milliseconds: (state.position.inMilliseconds + seconds * 1000).clamp(
          0,
          state.duration.inMilliseconds,
        ),
      ),
    );
  }

  Widget transport() => ListenableBuilder(
    listenable: widget.player.controls,
    builder: (context, _) {
      final state = widget.player.state;
      if (state.trackUri != store.uri) {
        return const Text('La reproducción cambió de canción.');
      }
      final editing = sync && preview == null;
      final previous = edit.previous(edit.index);
      final next = edit.next(edit.index + 1);
      final done = edit.index >= edit.lines.length;
      Widget skip(int n) => Tooltip(
        message: n < 0 ? 'Retroceder 5 segundos' : 'Avanzar 5 segundos',
        child: TextButton(
          onPressed: state.canSeek ? () => jump(n) : null,
          style: TextButton.styleFrom(
            foregroundColor: Inferno.ink,
            padding: const EdgeInsets.symmetric(horizontal: 6),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (n < 0) const Icon(LucideIcons.rotateCcw, size: 17),
              const Text(' 5 s '),
              if (n > 0) const Icon(LucideIcons.rotateCw, size: 17),
            ],
          ),
        ),
      );
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PlaybackTimeline(
              controller: widget.player,
              format: (time) => lyricClock(time.inMilliseconds),
            ),
            Wrap(
              alignment: WrapAlignment.spaceEvenly,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (editing)
                  IconButton(
                    tooltip: 'Verso anterior',
                    onPressed: previous < 0 ? null : () => select(previous),
                    icon: const Icon(LucideIcons.skipBack),
                  ),
                skip(-5),
                IconButton.filled(
                  tooltip: state.playing ? 'Pausar' : 'Reproducir',
                  onPressed: widget.player.toggle,
                  icon: Icon(
                    state.playing ? LucideIcons.pause : LucideIcons.play,
                  ),
                ),
                skip(5),
                if (editing)
                  IconButton(
                    tooltip: 'Verso siguiente',
                    onPressed: next >= edit.lines.length
                        ? null
                        : () => select(next),
                    icon: const Icon(LucideIcons.skipForward),
                  ),
              ],
            ),
            if (editing)
              FilledButton.icon(
                onPressed: done || edit.rows.isEmpty ? null : mark,
                icon: const Icon(LucideIcons.timer, size: 18),
                label: Text(done ? 'Selecciona un verso' : 'Marcar verso'),
              ),
          ],
        ),
      );
    },
  );

  Widget syncList() => LyricSyncList(
    edit: edit,
    player: widget.player,
    uri: store.uri,
    delay: store.delay,
    select: select,
    changeTime: changeTime,
  );

  @override
  Widget build(BuildContext context) {
    final view = preview;
    return PopScope<bool>(
      canPop: !dirty && view == null,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) leave();
      },
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                view == null ? 'Editar letra' : 'Vista previa',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              SongTitle(
                title,
                trackUri: store.uri,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: Inferno.muted),
              ),
            ],
          ),
          toolbarHeight: MediaQuery.textScalerOf(context).scale(38) + 18,
          actions: [
            if (view == null) ...[
              IconButton(
                tooltip: 'Guardar y aplicar',
                onPressed: () => action('save'),
                icon: const Icon(LucideIcons.check),
              ),
              PopupMenuButton<String>(
                tooltip: 'Opciones de edición',
                onSelected: action,
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'draft',
                    child: Text('Guardar borrador'),
                  ),
                  if (store.draft != null)
                    const PopupMenuItem(
                      value: 'discard',
                      child: Text('Eliminar borrador'),
                    ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(value: 'up', child: Text('Subir verso')),
                  const PopupMenuItem(
                    value: 'down',
                    child: Text('Bajar verso'),
                  ),
                  const PopupMenuDivider(),
                  const PopupMenuItem(
                    value: 'import',
                    child: Text('Importar LRC o TXT'),
                  ),
                  const PopupMenuItem(
                    value: 'lrc',
                    child: Text('Exportar LRC'),
                  ),
                  const PopupMenuItem(
                    value: 'txt',
                    child: Text('Exportar TXT'),
                  ),
                ],
              ),
            ] else
              TextButton(onPressed: leave, child: const Text('Editar')),
          ],
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, box) {
              final dock = sync || view != null;
              final side =
                  dock && box.maxWidth > box.maxHeight && box.maxWidth >= 600;
              final content = Column(
                children: [
                  if (view == null) ...[
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Material(
                        color: Inferno.surface,
                        shape: const StadiumBorder(),
                        clipBehavior: Clip.antiAlias,
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: Row(
                            children: [
                              for (final timing in [false, true])
                                Expanded(
                                  child: Semantics(
                                    selected: sync == timing,
                                    child: TextButton(
                                      style: TextButton.styleFrom(
                                        backgroundColor: sync == timing
                                            ? Inferno.track
                                            : Colors.transparent,
                                        foregroundColor: sync == timing
                                            ? Inferno.ink
                                            : Inferno.muted,
                                        shape: const StadiumBorder(),
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 4,
                                          vertical: 10,
                                        ),
                                      ),
                                      onPressed: () => mode(timing),
                                      child: Text(
                                        timing ? 'Sincronización' : 'Texto',
                                        textAlign: TextAlign.center,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Deshacer',
                          onPressed: undo.isEmpty
                              ? null
                              : () {
                                  redo.add(edit);
                                  apply(undo.removeLast(), history: true);
                                },
                          icon: const Icon(LucideIcons.undo2),
                        ),
                        IconButton(
                          tooltip: 'Rehacer',
                          onPressed: redo.isEmpty
                              ? null
                              : () {
                                  undo.add(edit);
                                  apply(redo.removeLast(), history: true);
                                },
                          icon: const Icon(LucideIcons.redo2),
                        ),
                        Expanded(
                          child: Text(
                            store.draft == null ? '' : 'Borrador',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Inferno.muted),
                          ),
                        ),
                        if (sync)
                          IconButton(
                            tooltip: 'Ajustar toda la letra',
                            onPressed: edit.timed ? globalTime : null,
                            icon: const Icon(LucideIcons.slidersHorizontal),
                          ),
                        IconButton(
                          tooltip: 'Vista previa',
                          onPressed: () => action('preview'),
                          icon: const Icon(LucideIcons.eye),
                        ),
                      ],
                    ),
                    Expanded(
                      child: sync
                          ? syncList()
                          : Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: TextField(
                                controller: input,
                                expands: true,
                                maxLines: null,
                                textAlignVertical: TextAlignVertical.top,
                                onChanged: (value) => apply(
                                  edit.rewrite(value, cursor),
                                  typed: true,
                                ),
                                decoration: const InputDecoration(
                                  border: InputBorder.none,
                                  hintText:
                                      'Escribe o pega un verso por línea.',
                                ),
                              ),
                            ),
                    ),
                  ] else ...[
                    Expanded(
                      child: ListenableBuilder(
                        listenable: widget.player.controls,
                        builder: (_, _) =>
                            widget.player.state.trackUri == store.uri
                            ? VerseView(
                                widget.player,
                                view,
                                delay: store.delay,
                                style: store.style,
                              )
                            : const Center(
                                child: Text(
                                  'Vuelve a la canción para ver la letra.',
                                ),
                              ),
                      ),
                    ),
                  ],
                ],
              );
              if (side) {
                return Row(
                  children: [
                    Expanded(flex: 3, child: content),
                    Expanded(
                      flex: 2,
                      child: SingleChildScrollView(child: transport()),
                    ),
                  ],
                );
              }
              return InfernoWidth(
                child: Column(
                  children: [
                    Expanded(child: content),
                    if (dock)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: box.maxHeight * .46,
                        ),
                        child: SingleChildScrollView(child: transport()),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
