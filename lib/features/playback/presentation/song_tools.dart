import 'dart:typed_data';

import 'package:flutter/services.dart'
    show MethodChannel, PlatformException, Clipboard, ClipboardData;
import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../../playlists/presentation/playlist_controller.dart';
import '../../library/domain/local_track.dart';
import 'playback_controller.dart';
import 'playback_cover.dart';
import 'song_lookup.dart';
import '../data/music_lookup.dart';
import '../domain/music_query.dart' show musicKey;

const _files = MethodChannel('com.sphereticx.miusicx/song');
const _player = MethodChannel('com.sphereticx.miusicx/playback');
const fields = {
  'title': 'Título',
  'artist': 'Artista',
  'album': 'Álbum',
  'albumArtist': 'Artista del álbum',
  'year': 'Año',
  'genre': 'Género',
  'trackNumber': 'Pista',
  'discNumber': 'Disco',
  'composer': 'Compositor',
  'isrc': 'ISRC',
  'mbid': 'MBID de grabación',
};
String _message(Object e) => e is PlatformException
    ? e.message ?? 'Archivo no disponible'
    : e is StateError
    ? e.message
    : 'Operación no disponible en este dispositivo.';
Future<void> shareTracks(BuildContext context, List<LocalTrack> tracks) =>
    _share(context, [
      for (final t in tracks)
        {
          'uri': t.uri.toString(),
          'title': t.title,
          'artist': t.artist,
          'album': t.album,
          'year': t.year,
          'duration': t.duration?.inMilliseconds,
        },
    ]);

String _description(Map<String, Object?> song) {
  final parts = <String>[];
  for (final key in ['title', 'artist', 'album', 'year']) {
    final value = song[key]?.toString().trim() ?? '';
    if (value.isEmpty ||
        RegExp(
          r'^(?:<unknown>|unknown(?: artist| album| title)?|(?:artista |álbum |título )?desconocid[oa]|sin título|n/a|null|[-—])$',
          caseSensitive: false,
        ).hasMatch(value)) {
      continue;
    }
    if (key == 'year' && !RegExp(r'^[1-9]\d{3}$').hasMatch(value)) continue;
    parts.add(key == 'title' ? value : '${fields[key]}: $value');
  }
  final ms = int.tryParse('${song['duration']}') ?? 0;
  if (ms > 0) {
    parts.add('Duración: ${formatMediaTime(Duration(milliseconds: ms))}');
  }
  return parts.join('\n');
}

Future<void> _share(
  BuildContext context,
  List<Map<String, Object?>> songs, {
  bool readTags = false,
}) async {
  if (songs.isEmpty) return;
  final mode = await showInfernoPanel<String>(
    context,
    builder: (ctx) => SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const InfernoPanelTitle('Compartir'),
          InfernoMenuButton.divider,
          for (final (id, label, icon) in [
            ('both', 'Audio e información', LucideIcons.share2),
            ('audio', 'Solo audio', LucideIcons.music),
            ('info', 'Solo información', LucideIcons.info),
            ('copy', 'Copiar información', LucideIcons.copy),
          ])
            InfernoMenuLabel(icon, label, onTap: () => Navigator.pop(ctx, id)),
          Text(
            'Comparte solo contenido que tengas derecho a distribuir.',
            style: Theme.of(ctx).textTheme.bodySmall,
          ),
        ],
      ),
    ),
  );
  if (mode == null || !context.mounted) return;
  final uris = songs.map((s) => s['uri'] as String).toList();
  if (readTags && mode != 'audio') {
    try {
      final info = await _info(uris.first);
      for (final key in ['title', 'artist', 'album', 'year', 'duration']) {
        if (info[key] != null) songs.first[key] = info[key];
      }
    } on PlatformException {
      /* Keep the current playback metadata. */
    }
  }
  if (!context.mounted) return;
  final text = [
    ...songs.map(_description).where((s) => s.isNotEmpty),
    'Compartido desde Miusicx',
  ].join('\n\n');
  if (mode == 'copy') {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Información copiada')));
    }
    return;
  }
  Future<void> send(String kind) async {
    await _files.invokeMethod<bool>('share', {
      'uri': uris.first,
      'uris': uris,
      'mode': kind,
      if (kind != 'audio') 'text': text,
    });
  }

  if (mode != 'both') {
    await send(mode);
    return;
  }
  final split = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Audio e información'),
      content: const Text(
        'Algunas apps omiten la carátula o el texto al recibir audio. En dos pasos puedes compartir primero la información y después el audio original.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('En dos pasos'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Compartir juntos'),
        ),
      ],
    ),
  );
  if (split == null || !context.mounted) return;
  if (!split) {
    await send('both');
    return;
  }
  await send('info');
  if (!context.mounted) return;
  final next = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('¿Compartir ahora el audio?'),
      content: const Text(
        'Elige de nuevo el destino para el archivo original.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Compartir audio'),
        ),
      ],
    ),
  );
  if (next == true && context.mounted) await send('audio');
}

Future<void> choosePlaylist(
  BuildContext context,
  PlaylistController lists,
  List<String> ids,
) async {
  final targets = <int>{};
  final manual = lists.lists.where((list) => list.rule == null).toList();
  final included = {
    for (final list in manual)
      if (ids.every(list.trackIds.toSet().contains)) list.id,
  };
  final selected = await showInfernoPanel<bool>(
    context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, update) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const InfernoPanelTitle(
            'Añadir a playlist',
            leading: Icon(LucideIcons.listPlus),
          ),
          InfernoMenuLabel(
            LucideIcons.plus,
            'Crear playlist',
            onTap: () => Navigator.pop(ctx, false),
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: manual.length,
              itemBuilder: (_, i) {
                final list = manual[i];
                return CheckboxListTile(
                  title: Text(list.name),
                  value:
                      targets.contains(list.id) || included.contains(list.id),
                  onChanged: included.contains(list.id)
                      ? null
                      : (checked) => update(() {
                          if (checked == true) {
                            targets.add(list.id);
                          } else {
                            targets.remove(list.id);
                          }
                        }),
                );
              },
            ),
          ),
          if (manual.isNotEmpty)
            FilledButton(
              onPressed: targets.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, true),
              child: Text('Añadir (${targets.length})'),
            ),
        ],
      ),
    ),
  );
  if (selected == null || !context.mounted) return;
  if (!selected) {
    final name = await askCollectionName(context, title: 'Nueva playlist');
    if (name == null) return;
    if (await lists.create(name, trackIds: ids) != null) return;
  } else if (await lists.addMany(targets, ids)) {
    return;
  }
  throw StateError(lists.error ?? 'No se pudo guardar la playlist.');
}

Future<Map<String, dynamic>> _info(String uri) async =>
    (await _files.invokeMapMethod<String, dynamic>('info', {'uri': uri}))!;

Future<bool> deleteSongFile(String uri) async =>
    await _files.invokeMethod<bool>('delete', {'uri': uri}) == true;

class SongMenu extends StatelessWidget {
  const SongMenu({super.key, required this.controller});
  final PlaybackController controller;
  static const items = [
    ('Añadir a playlist', LucideIcons.listPlus, 'list'),
    ('Añadir a la cola', LucideIcons.listMusic, 'append'),
    ('Ir al álbum', LucideIcons.disc, 'album'),
    ('Ir al artista', LucideIcons.user, 'artist'),
    ('Buscar información completa', LucideIcons.search, 'lookup'),
    ('Información de la canción', LucideIcons.info, 'info'),
    ('Ubicación del archivo', LucideIcons.folder, 'path'),
    ('Compartir', LucideIcons.share2, 'share'),
    ('Eliminar canción', LucideIcons.trash2, 'delete'),
  ];
  @override
  Widget build(BuildContext context) {
    final uri = controller.state.trackUri;
    final song = controller.state;
    return InfernoMenuButton<String>(
      enabled: uri != null,
      tooltip: 'Opciones del reproductor',
      header: InfernoPanelTitle(
        song.title ?? 'Sin título',
        subtitle: [song.artist, song.album].nonNulls.join(' · '),
        leading: PlaybackCover(
          bytes: controller.artwork,
          size: 66,
          radius: 9,
          decodeToSize: true,
        ),
      ),
      options: (ctx) => [
        for (final (label, icon, key) in items)
          if (key != 'delete' || !song.temporary) ...[
            if (key == 'info') InfernoMenuButton.divider,
            InfernoMenuLabel(icon, label, onTap: () => Navigator.pop(ctx, key)),
          ],
      ],
      onSelected: (key) async {
        if (uri == null) return;
        try {
          if (key == 'lookup') {
            await showInfernoPanel<void>(
              context,
              editor: true,
              builder: (_) => _SongEditor(controller, uri, true, lookup: true),
            );
            return;
          }
          if (key == 'append') {
            await controller.songAction!(uri, 'append');
            return;
          }
          if (key == 'share') {
            final state = controller.state;
            await _share(context, [
              {
                'uri': uri,
                if (state.trackUri == uri) ...{
                  'title': state.title,
                  'artist': state.artist,
                  'album': state.album,
                  'duration': state.duration.inMilliseconds,
                },
              },
            ], readTags: true);
            return;
          }
          if (key != 'info' && key != 'path') {
            await controller.songAction!(uri, key);
            return;
          }
          final data = await _info(uri);
          if (!context.mounted) return;
          final path = key == 'path';
          final labels = path
              ? {'path': 'Documento', 'uri': 'URI'}
              : {
                  'name': 'Archivo',
                  ...fields,
                  'mime': 'Formato',
                  'codec': 'Códec',
                  'duration': 'Duración (ms)',
                  'size': 'Tamaño (bytes)',
                  'bitrate': 'Tasa (bit/s)',
                  'sample-rate': 'Frecuencia (Hz)',
                  'channel-count': 'Canales',
                  'bits-per-sample': 'Bits por muestra',
                };
          final open = await showDialog<bool>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: Text(items.firstWhere((i) => i.$3 == key).$1),
              content: SingleChildScrollView(
                child: SelectableText(
                  [
                    for (final entry in labels.entries)
                      if (data[entry.key] != null)
                        '${entry.value}\n${data[entry.key]}',
                  ].join('\n\n'),
                  style: Theme.of(ctx).textTheme.bodyMedium,
                ),
              ),
              actions: [
                if (path && data['folder'] == true)
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Abrir carpeta'),
                  ),
                if (path)
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Abrir archivo'),
                  ),
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cerrar'),
                ),
              ],
            ),
          );
          if (open != null) {
            await _files.invokeMethod(open ? 'open' : 'folder', {'uri': uri});
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context)
                .showSnackBar(SnackBar(content: Text(_message(e))));
          }
        }
      },
    );
  }
}

class SongSurface extends StatelessWidget {
  const SongSurface({super.key, required this.controller, required this.child});
  final PlaybackController controller;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final uri = controller.state.trackUri;
    if (uri == null || controller.state.temporary) return child;
    void open(bool edit) => showInfernoPanel<void>(
      context,
      editor: true,
      builder: (_) => _SongEditor(controller, uri, edit),
    );
    return Stack(
      children: [
        Semantics(
          button: true,
          label: 'Gestionar carátula',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => open(false),
            child: child,
          ),
        ),
        Positioned(
          bottom: 6,
          right: 6,
          child: IconButton.filled(
            tooltip: 'Editar metadatos',
            style: IconButton.styleFrom(
              backgroundColor: Colors.black54,
              foregroundColor: Inferno.ink,
            ),
            onPressed: () => open(true),
            icon: const Icon(LucideIcons.pencil, size: 18),
          ),
        ),
      ],
    );
  }
}

class _SongEditor extends StatefulWidget {
  const _SongEditor(this.player, this.uri, this.edit, {this.lookup = false});
  final bool lookup;
  final PlaybackController player;
  final String uri;
  final bool edit;
  @override
  State<_SongEditor> createState() => _EditorState();
}

class _EditorState extends State<_SongEditor> {
  final inputs = {for (final key in fields.keys) key: TextEditingController()};
  Map<String, dynamic>? data;
  String? pendingCover;
  bool busy = false, write = false;
  final scroll = ScrollController();
  void showTop() {
    if (scroll.hasClients) scroll.jumpTo(0);
  }

  String? error;
  bool get writable => RegExp(
    r'[.](mp3|flac)$',
    caseSensitive: false,
  ).hasMatch(data?['name']?.toString() ?? '');
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final info = await _info(widget.uri);
      if (!mounted) return;
      for (final e in inputs.entries) {
        e.value.text = info[e.key]?.toString() ?? '';
      }
      setState(() => data = info);
      if (widget.lookup) await find();
    } catch (e) {
      if (mounted) {
        setState(() => error = _message(e));
        showTop();
      }
    }
  }

  @override
  void dispose() {
    scroll.dispose();
    for (final t in inputs.values) {
      t.dispose();
    }
    super.dispose();
  }

  Future<dynamic> call(String key, [Map<String, dynamic> args = const {}]) =>
      _files.invokeMethod(key, {'uri': widget.uri, ...args});
  Future<void> action(Future<bool> Function() task) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (!await task()) return;
      widget.player.invalidateSong();
      await Future.wait([
        _player.invokeMethod<void>('refreshTrack'),
        widget.player.songAction!(widget.uri, 'refresh'),
      ]);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() => error = _message(e));
        showTop();
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String get query => (data!['name'] as String? ?? '')
      .split(RegExp(r'[/\\]'))
      .last
      .replaceFirst(RegExp(r'[.][^.]+$'), '');

  Future<void> find() async {
    FocusScope.of(context).unfocus();
    final selected = await showInfernoPanel<Map<String, dynamic>>(
      context,
      nested: true,
      builder: (_) => SongLookup(
        query,
        art: !widget.edit,
        seconds:
            (int.tryParse(data!['duration']?.toString() ?? '') ?? 0) ~/ 1000,
        mbid: inputs['mbid']!.text.trim().toLowerCase(),
        isrc: inputs['isrc']!.text.replaceAll('-', '').trim().toUpperCase(),
        title: inputs['title']!.text.trim(),
        artist: inputs['artist']!.text.trim(),
        album: inputs['album']!.text.trim(),
      ),
    );
    if (selected == null || !mounted) return;
    if (!widget.edit) {
      await action(() => art(selected['bytes'] as Uint8List));
      return;
    }
    final candidates = <String, String>{
      for (final key in fields.keys)
        if (selected[key] case final String value
            when value.trim().isNotEmpty &&
                value.length <= 300 &&
                value != inputs[key]!.text)
          key: value,
    };
    final chosen = <String>{};
    final trusted =
        selected['match'] == 'Alta coincidencia' &&
        (inputs['artist']!.text.isEmpty ||
            musicKey(inputs['artist']!.text) ==
                musicKey(selected['artist']?.toString() ?? '')) &&
        (inputs['title']!.text.isEmpty ||
            musicKey(inputs['title']!.text) ==
                musicKey(selected['title']?.toString() ?? ''));
    final accepted = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, update) => AlertDialog(
          title: const Text('Comparar etiquetas'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  [
                    selected['provider'] ?? 'Wikidata',
                    selected['match'],
                  ].join(' · '),
                ),
                if (candidates.isEmpty)
                  const Text('No hay diferencias de texto.'),
                if (trusted && candidates.isNotEmpty)
                  TextButton(
                    onPressed: () =>
                        update(() => chosen.addAll(candidates.keys)),
                    child: const Text('Seleccionar todos'),
                  ),
                for (final entry in candidates.entries)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: chosen.contains(entry.key),
                    title: Text(fields[entry.key]!),
                    subtitle: Text(
                      '${inputs[entry.key]!.text.isEmpty ? "Sin valor" : inputs[entry.key]!.text} → ${entry.value}',
                    ),
                    onChanged: (v) => update(() {
                      if (v == true) {
                        chosen.add(entry.key);
                      } else {
                        chosen.remove(entry.key);
                      }
                    }),
                  ),
                if (selected['image'] case final String url)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: chosen.contains('image'),
                    title: const Text('Carátula en Miusicx'),
                    subtitle: const Text(
                      'Solo si tienes permiso para guardarla.',
                    ),
                    secondary: _CoverPreview(url),
                    onChanged: (v) => update(() {
                      if (v == true) {
                        chosen.add('image');
                      } else {
                        chosen.remove('image');
                      }
                    }),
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
              onPressed: chosen.isEmpty ? null : () => Navigator.pop(ctx, true),
              child: const Text('Aplicar al editor'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || accepted != true) return;
    setState(
      () => pendingCover = chosen.contains('image')
          ? selected['image'] as String
          : null,
    );
    for (final e in inputs.entries) {
      if (!chosen.contains(e.key)) continue;
      final value = selected[e.key]?.toString().trim();
      if (value != null && value.isNotEmpty) e.value.text = value;
    }
    showTop();
  }

  Future<bool> art(Uint8List? bytes) async {
    final albums = widget.player.albumTargets!(widget.uri);
    final title = inputs['title']!.text;
    final choice = await showInfernoPanel<String>(
      context,
      nested: true,
      builder: (ctx) => ListView(
        shrinkWrap: true,
        children: [
          InfernoPanelTitle(
            bytes == null ? 'Restaurar original' : 'Aplicar carátula',
            leading: const Icon(LucideIcons.image),
          ),
          InfernoMenuButton.divider,
          for (final e in {
            'track': 'Esta canción',
            if (albums.isNotEmpty) 'album': 'Todo el álbum (${albums.length})',
            if (writable && bytes == null && data!['embeddedBackup'] == true)
              'restore': 'Restaurar también en el archivo',
            if (writable && bytes != null)
              'embed': 'Incrustar también en el archivo',
          }.entries)
            InfernoMenuLabel(
              switch (e.key) {
                'track' => LucideIcons.music,
                'album' => LucideIcons.disc,
                'restore' => LucideIcons.rotateCcw,
                _ => LucideIcons.save,
              },
              e.value,
              onTap: () => Navigator.pop(ctx, e.key),
            ),
          if (writable)
            const Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'Para modificar el archivo selecciona el archivo original. Requiere espacio libre en las etiquetas.',
              ),
            ),
        ],
      ),
    );
    if (choice == null) return false;
    if (choice == 'embed' || choice == 'restore') {
      if (await call('write', {
            'embed': choice == 'embed',
            'restore': choice == 'restore',
            'bytes': bytes,
          }) !=
          true) {
        return false;
      }
    }
    return await call('cover', {
          'targets': choice == 'album' ? albums : {widget.uri: title},
          'title': title,
          'bytes': bytes,
        }) ==
        true;
  }

  Future<bool> save() async {
    final values = {
      for (final e in inputs.entries)
        if (e.value.text.trim() != (data![e.key]?.toString() ?? ''))
          e.key: e.value.text.trim(),
    };
    for (final k in ['year', 'trackNumber', 'discNumber']) {
      final v = values[k];
      if (v != null &&
          v.isNotEmpty &&
          !(k == 'year'
                  ? RegExp(r'^[0-9]{4}$')
                  : RegExp(r'^[0-9]{1,5}(/[0-9]{1,5})?$'))
              .hasMatch(v)) {
        throw StateError('Revisa el campo ${fields[k]}');
      }
    }
    if (values.isEmpty && pendingCover == null) {
      throw StateError('No hay cambios.');
    }
    if (values['isrc'] case final String code
        when code.isNotEmpty &&
            !RegExp(r'^[A-Z]{2}[A-Z0-9]{3}[0-9]{7}$').hasMatch(code)) {
      throw StateError('Revisa el ISRC.');
    }
    if (values['mbid'] case final String id
        when id.isNotEmpty &&
            !RegExp(r'^[a-f0-9]{8}(-[a-f0-9]{4}){3}-[a-f0-9]{12}$')
                .hasMatch(id)) {
      throw StateError('Revisa el MBID.');
    }
    final url = pendingCover;
    final image = url == null
        ? null
        : await MusicLookup().cover({'image': url});
    if (values.isNotEmpty &&
        await call(
              write && values.keys.any((k) => k != 'mbid') ? 'write' : 'save',
              {'values': values},
            ) !=
            true) {
      return false;
    }
    if (image != null) {
      await call('cover', {
        'targets': {widget.uri: inputs['title']!.text},
        'title': inputs['title']!.text,
        'bytes': image,
      });
    }
    return true;
  }

  static const icons = {
    'title': LucideIcons.music,
    'artist': LucideIcons.user,
    'album': LucideIcons.disc,
    'year': LucideIcons.calendar,
    'genre': LucideIcons.tag,
    'trackNumber': LucideIcons.hash,
    'albumArtist': LucideIcons.users,
    'discNumber': LucideIcons.disc,
    'composer': LucideIcons.pencil,
    'isrc': LucideIcons.hash,
    'mbid': LucideIcons.disc,
  };

  Widget field(String k) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      spacing: 14,
      children: [
        Icon(icons[k], size: 22),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(fields[k]!, style: Theme.of(context).textTheme.bodyMedium),
              const SizedBox(height: 4),
              TextField(
                controller: inputs[k],
                maxLength: 300,
                textInputAction: k == 'composer'
                    ? TextInputAction.done
                    : TextInputAction.next,
                decoration: InputDecoration(
                  hintText: fields[k],
                  counterText: '',
                  isDense: true,
                  filled: true,
                  fillColor: Colors.white.withValues(alpha: .035),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Colors.white24),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Future<bool> pick() async {
    final bytes = await call('pick');
    if (bytes == null || !mounted) return false;
    return art(bytes as Uint8List);
  }

  @override
  Widget build(BuildContext context) {
    final edit = widget.edit;
    final ready = data != null && !busy;
    final compact = MediaQuery.viewInsetsOf(context).bottom > 0;
    return PopScope(
      canPop: !busy,
      child: AbsorbPointer(
        absorbing: busy,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy) const LinearProgressIndicator(),
            Flexible(
              child: ListView(
                controller: scroll,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                children: [
                  InfernoPanelTitle(
                    edit ? 'Editar etiquetas' : 'Gestionar carátula',
                    leading: Icon(
                      edit ? LucideIcons.pencil : LucideIcons.image,
                      size: 28,
                    ),
                    trailing: edit
                        ? IconButton(
                            tooltip: 'Guardar cambios',
                            onPressed: ready ? () => action(save) : null,
                            icon: const Icon(LucideIcons.check),
                          )
                        : null,
                  ),
                  InfernoMenuButton.divider,
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.all(10),
                      child: Text(
                        error!,
                        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (data == null)
                    Center(
                      child: error == null
                          ? const CircularProgressIndicator()
                          : TextButton(
                              onPressed: load,
                              child: const Text('Reintentar'),
                            ),
                    )
                  else if (edit) ...[
                    if (pendingCover != null)
                      ListTile(
                        leading: _CoverPreview(pendingCover!),
                        title: const Text('Carátula seleccionada'),
                        trailing: IconButton(
                          tooltip: 'Quitar selección',
                          onPressed: () => setState(() => pendingCover = null),
                          icon: const Icon(LucideIcons.x),
                        ),
                      ),
                    for (final k in icons.keys) field(k),
                    const Text('El MBID se guarda solo en Miusicx.'),
                    InfernoMenuLabel(
                      LucideIcons.search,
                      'Buscar metadatos en Internet',
                      onTap: find,
                    ),
                    if (writable)
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        value: write,
                        onChanged: (v) => setState(() => write = v == true),
                        title: const Text('Escribir también en el archivo'),
                        subtitle: const Text(
                          'Selecciona el archivo original. Solo ID3v2.3/2.4 o FLAC con espacio disponible.',
                        ),
                      )
                    else
                      const Text(
                        'Este formato admite cambios solo en Miusicx. Se conserva el archivo original.',
                      ),
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancelar'),
                    ),
                  ] else ...[
                    InfernoMenuLabel(
                      LucideIcons.folder,
                      'Cargar carátula',
                      detail: 'Seleccionar una imagen del dispositivo.',
                      onTap: () => action(pick),
                    ),
                    const Divider(color: Colors.white24),
                    InfernoMenuLabel(
                      LucideIcons.search,
                      'Buscar carátula',
                      detail: 'Encontrar y descargar una imagen.',
                      onTap: find,
                    ),
                    const Divider(color: Colors.white24),
                    InfernoMenuLabel(
                      LucideIcons.rotateCcw,
                      'Restaurar carátula original',
                      detail: 'Volver a la imagen del archivo.',
                      onTap: () => action(() => art(null)),
                    ),
                  ],
                ],
              ),
            ),
            if (edit && !compact && data != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: ready ? () => action(save) : null,
                    icon: const Icon(LucideIcons.save),
                    label: Text(
                      'Guardar cambios',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(color: Inferno.background),
                    ),
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _CoverPreview extends StatefulWidget {
  _CoverPreview(this.url) : super(key: ValueKey(url));
  final String url;
  @override
  State<_CoverPreview> createState() => _CoverPreviewState();
}

class _CoverPreviewState extends State<_CoverPreview> {
  final client = MusicLookup();
  late final image = client.fetch(widget.url);
  @override
  void dispose() {
    client.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 44,
    child: FutureBuilder(
      future: image,
      builder: (_, s) => s.data == null
          ? const Icon(LucideIcons.disc)
          : Image.memory(s.data!, cacheWidth: 100),
    ),
  );
}
