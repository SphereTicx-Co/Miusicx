import 'package:material_ui/material_ui.dart';
import 'package:lucide_flutter/lucide_flutter.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../data/lyric_store.dart';
import 'song_lookup.dart';
import 'song_title.dart';
import '../domain/lyrics.dart';
import 'playback_controller.dart';
import 'playback_backdrop.dart';
import 'playback_cover.dart';
import 'lyric_editor.dart';
import 'lyric_actions.dart';
import 'verse_view.dart';

class LyricsScreen extends StatefulWidget {
  const LyricsScreen(this.player, this.footer, {super.key});
  final PlaybackController player;
  final Widget footer;
  @override
  State<LyricsScreen> createState() => _LyricsState();
}

class _LyricsState extends State<LyricsScreen> {
  late final store = LyricStore(widget.player.state.trackUri ?? '');
  Timeline? timeline;
  bool failed = false;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      await store.load();
      if (mounted) refresh();
    } on Exception {
      if (mounted) setState(() => failed = true);
    }
  }

  void refresh() =>
      setState(() => timeline = Timeline(parseLyrics(store.text)));
  void notice(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  bool busy = false;
  Future<void> change(String key, [String? value]) async {
    if (!mounted) return;
    if (value != null) {
      if (parseLyrics(value).isEmpty) throw const FormatException();
      if (store.sources.containsKey(key) &&
          store.sources[key] != value &&
          !await confirmLyric(
            context,
            '¿Reemplazar $key?',
            'Las demás fuentes se conservarán.',
            'Reemplazar',
          )) {
        return;
      }
    }
    if (!mounted) return;
    await store.apply(key, value: value);
    if (mounted) refresh();
  }

  Future<String?> chooseOption(
    String title,
    List<(String, IconData, String)> options, {
    String? selected,
  }) => showInfernoPanel<String>(
    context,
    builder: (ctx) => SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InfernoPanelTitle(title),
          for (final (value, icon, label) in options)
            InfernoMenuLabel(
              icon,
              label,
              selected: value == selected,
              onTap: () => Navigator.pop(ctx, value),
            ),
        ],
      ),
    ),
  );

  List<PopupMenuEntry<String>> menu(BuildContext context, Timeline timeline) {
    final theme = Theme.of(context).textTheme;
    final height =
        kMinInteractiveDimension + VisualDensity.compact.baseSizeAdjustment.dy;
    PopupMenuItem<String> item(
      String value,
      IconData icon,
      String label, {
      bool selector = false,
    }) {
      final color = value == 'delete' ? Inferno.red : Inferno.ink;
      return PopupMenuItem<String>(
        value: value,
        height: height,
        child: Row(
          spacing: 10,
          children: [
            Icon(icon, size: 18, color: color),
            Expanded(
              child: Text(
                label,
                style: theme.bodyMedium?.copyWith(color: color),
              ),
            ),
            if (selector)
              const Icon(
                LucideIcons.chevronRight,
                size: 16,
                color: Inferno.muted,
              ),
          ],
        ),
      );
    }

    return [
      item('style', LucideIcons.type, 'Tipografía y alineación'),
      if (timeline.indices.isNotEmpty)
        item('offset', LucideIcons.timer, 'Ajustar desfase'),
      const PopupMenuDivider(height: 8),
      item('edit', LucideIcons.pencil, 'Editar o crear letra'),
      item('online', LucideIcons.search, 'Buscar en LRCLIB'),
      item('import', LucideIcons.fileUp, 'Importar LRC o TXT'),
      if (store.sources.length > 1)
        item('sources', LucideIcons.layers, 'Elegir letra', selector: true),
      if (timeline.lines.isNotEmpty) ...[
        item('export', LucideIcons.fileDown, 'Exportar letra', selector: true),
        if (!LyricStore.original(store.selected)) ...[
          const PopupMenuDivider(height: 8),
          item('delete', LucideIcons.trash2, 'Eliminar letra'),
        ],
      ],
    ];
  }

  Future<void> manage(String action) async {
    if (busy) return;
    busy = true;
    try {
      switch (action) {
        case 'style':
          final style = await chooseStyle(context, store.style);
          if (style != null) {
            await store.setStyle(style);
            if (mounted) setState(() {});
          }
        case 'delete':
          final key = store.selected!;
          if (LyricStore.original(key) ||
              !await confirmLyric(
                context,
                '¿Eliminar letra?',
                'Se quitará la copia «$key» de Miusicx. El audio y las demás letras se conservarán.',
                'Eliminar',
              )) {
            return;
          }
          await store.update((next) {
            next.sources.remove(key);
            next.selected = next.sources.keys.firstOrNull;
          });
          if (mounted) refresh();
        case 'sources':
          final source = await chooseOption('Elegir letra', [
            for (final name in store.sources.keys)
              (name, LucideIcons.fileText, name),
          ], selected: store.selected);
          if (source != null && source != store.selected) await change(source);
        case 'export':
          final format = await chooseOption('Exportar letra', [
            if (timeline!.indices.isNotEmpty)
              ('lrc', LucideIcons.timer, 'LRC · Letra sincronizada'),
            ('txt', LucideIcons.fileText, 'TXT · Texto sin marcas'),
          ]);
          if (format == null || !mounted) return;
          if (await LyricStore.export(
            store.text,
            widget.player.state.title ?? 'Letra',
            plain: format == 'txt',
            delay: store.delay,
          )) {
            notice('Letra exportada');
          }
        case 'import':
          final text = await LyricStore.pick();
          if (text != null) await change('Importada', text);
        case 'edit':
          final editor = LyricEditor(widget.player, store);
          final saved = await Navigator.push<bool>(
            context,
            MaterialPageRoute(builder: (_) => editor),
          );
          if (mounted && saved == true) refresh();
        case 'online':
          final state = widget.player.state;
          final row = await showInfernoPanel<Map<String, dynamic>>(
            context,
            nested: true,
            builder: (_) => SongLookup(
              state.title ?? '',
              art: false,
              lyrics: true,
              title: state.title ?? '',
              artist: state.artist ?? '',
              album: state.album ?? '',
              seconds: state.duration.inSeconds,
            ),
          );
          if (row != null && mounted) {
            await change('LRCLIB', row['lyrics'] as String);
          }

        case 'offset':
          var delay = store.delay;
          final result = await showModalBottomSheet<int>(
            context: context,
            showDragHandle: true,
            builder: (ctx) => StatefulBuilder(
              builder: (ctx, update) => SafeArea(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Desfase · $delay ms',
                        style: Theme.of(ctx).textTheme.titleLarge,
                      ),
                      const Text('Un valor positivo retrasa la letra.'),
                      TimeSteps(
                        (ms) => update(() => delay += ms),
                        reset: () => update(() => delay = 0),
                      ),
                      FilledButton(
                        onPressed: () => Navigator.pop(ctx, delay),
                        child: const Text('Aplicar'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
          if (result != null) {
            await store.update((next) => next.delay = result);
            if (mounted) setState(() {});
          }
      }
    } on Exception {
      notice(
        'No se pudo completar la operación. Revisa la letra, el espacio y los permisos.',
      );
    } finally {
      busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final timeline = this.timeline;
    final s = widget.player.state;
    return PlaybackSurface(
      widget.player,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          titleSpacing: 0,
          toolbarHeight: MediaQuery.textScalerOf(context).scale(48) + 26,
          leading: IconButton(
            tooltip: 'Volver',
            onPressed: () => Navigator.pop(context),
            icon: const Icon(LucideIcons.chevronDown),
          ),
          title: Row(
            children: [
              PlaybackCover(bytes: widget.player.artwork, size: 54, radius: 9),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SongTitle(
                      s.title ?? 'Letras',
                      trackUri: s.trackUri,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    if (s.artist != null)
                      Text(
                        s.artist!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodyMedium
                            ?.copyWith(color: Inferno.muted),
                      ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            if (timeline != null && store.uri.isNotEmpty)
              PopupMenuButton<String>(
                tooltip: 'Gestionar letras',
                onSelected: manage,
                icon: const Icon(LucideIcons.ellipsisVertical),
                menuPadding: const EdgeInsets.symmetric(vertical: 4),
                itemBuilder: (ctx) => menu(ctx, timeline),
              ),
          ],
        ),
        bottomNavigationBar: widget.footer,
        body: SafeArea(
          child: InfernoWidth(
            child: failed
                ? const Center(child: Text('No se pudo leer la letra.'))
                : timeline == null
                ? const Center(child: CircularProgressIndicator())
                : timeline.lines.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(LucideIcons.music, color: Inferno.muted),
                        const SizedBox(height: 12),
                        const Text('Sin letra para esta canción'),
                        if (store.uri.isNotEmpty)
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: Inferno.ink,
                            ),
                            onPressed: () => manage('import'),
                            child: const Text('Importar LRC o TXT'),
                          ),
                      ],
                    ),
                  )
                : Column(
                    children: [
                      Text(
                        [
                          store.selected!,
                          timeline.indices.isNotEmpty
                              ? 'Sincronizada'
                              : 'Estática',
                          if (timeline.indices.isNotEmpty && store.delay != 0)
                            '${store.delay} ms',
                        ].join(' · '),
                        style: const TextStyle(color: Inferno.muted),
                      ),
                      Expanded(
                        child: VerseView(
                          widget.player,
                          timeline,
                          delay: store.delay,
                          style: store.style,
                          key: ObjectKey(timeline),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
