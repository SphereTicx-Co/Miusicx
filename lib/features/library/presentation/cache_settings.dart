import 'package:material_ui/material_ui.dart';

import '../../playback/data/music_lookup.dart';
import '../data/artist_portraits.dart';
import '../data/resource_cache.dart';
import 'collection_widgets.dart';

class CacheSettings extends StatefulWidget {
  const CacheSettings({super.key, this.onCleared});
  final VoidCallback? onCleared;
  @override
  State<CacheSettings> createState() => _CacheSettingsState();
}

class _CacheSettingsState extends State<CacheSettings> {
  static const categories = {
    'covers': 'Carátulas, miniaturas y colores',
    'portraits': 'Retratos de artistas',
    'collages': 'Collages',
    'queries': 'Búsquedas',
    'images': 'Imágenes en línea',
  };
  static const limits = {
    100: '100 MB',
    250: '250 MB',
    500: '500 MB',
    1024: '1 GB',
    0: 'Sin límite',
  };
  Map<String, Object?> data = {};
  bool busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    run('stats');
  }

  Future<void> run(String method, {int? limit, bool? automatic}) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await ResourceCache.channel
          .invokeMapMethod<String, Object?>(method, {
            'limit': limit ?? data['limit'],
            'automatic': automatic ?? data['automatic'],
          });
      if (!mounted) return;
      if (method == 'clear') {
        MusicLookup.clear();
        ArtistPortraits.clear();
        widget.onCleared?.call();
        PaintingBinding.instance.imageCache.clear();
      }
      data = result!;
    } on Exception {
      error = 'No se pudo acceder a la caché.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  String size(String id) {
    final n = data[id] as int;
    if (n < 1024) return '$n B';
    if (n < 1048576) return '${(n / 1024).toStringAsFixed(1)} KB';
    return '${(n / 1048576).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const CollectionSection(title: 'Caché'),
      if (busy) const LinearProgressIndicator(),
      if (error != null)
        ListTile(title: Text(error!), onTap: () => run('stats')),
      if (data.isNotEmpty) ...[
        ExpansionTile(
          title: Text('Espacio ocupado · ${size("total")}'),
          children: [
            for (final e in categories.entries)
              ListTile(
                dense: true,
                title: Text(e.value),
                trailing: Text(size(e.key)),
              ),
          ],
        ),
        ListTile(
          title: const Text('Límite de almacenamiento'),
          subtitle: DropdownButton<int>(
            isExpanded: true,
            value: data['limit'] as int,
            items: [
              for (final e in limits.entries)
                DropdownMenuItem(value: e.key, child: Text(e.value)),
            ],
            onChanged: busy ? null : (v) => run('configure', limit: v),
          ),
        ),
        SwitchListTile(
          title: const Text('Limpieza automática'),
          subtitle: const Text(
            'Al superar el límite se eliminan primero los recursos menos usados recientemente.',
          ),
          value: data['automatic'] as bool,
          onChanged: busy ? null : (v) => run('configure', automatic: v),
        ),
        ListTile(
          title: const Text('Limpiar caché'),
          subtitle: const Text(
            'Conserva tu música, biblioteca y carátulas personalizadas.',
          ),
          enabled: !busy && data['total'] != 0,
          onTap: () => run('clear'),
        ),
      ],
    ],
  );
}
