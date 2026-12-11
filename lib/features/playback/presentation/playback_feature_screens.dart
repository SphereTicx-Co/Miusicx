import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import 'playback_controller.dart';
import 'playback_cover.dart';

enum PlaybackFeature { lyrics, timer }

Future<void> showPlaybackFeature(
  BuildContext context,
  PlaybackController controller,
  PlaybackFeature feature, {
  required Widget footer,
}) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (context) {
      final lyrics = feature == PlaybackFeature.lyrics;
      return Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Volver al reproductor',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(LucideIcons.chevronDown),
          ),
          title: Text(lyrics ? 'Letras' : 'Temporizador de apagado'),
        ),
        bottomNavigationBar: footer,
        body: SafeArea(
          child: InfernoWidth(
            maxWidth: 500,
            child: ListView(
              padding: const EdgeInsets.all(Inferno.gutter),
              children: [
                if (lyrics) ...[
                  ListenableBuilder(
                    listenable: controller.controls,
                    builder: (context, _) {
                      final state = controller.state;
                      return Card(
                        color: Inferno.surface,
                        child: ListTile(
                          leading: PlaybackCover(
                            bytes: controller.artwork,
                            size: 44,
                            radius: 8,
                          ),
                          title: Text(state.title ?? 'Sin canción activa'),
                          subtitle: state.artist == null
                              ? null
                              : Text(state.artist!),
                          trailing: const Icon(LucideIcons.music),
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 36),
                  const Text(
                    'Las letras sincronizadas estarán disponibles cuando se habilite la lectura de archivos LRC locales.',
                    textAlign: TextAlign.center,
                  ),
                ] else ...[
                  const SizedBox(height: 20),
                  Center(
                    child: SizedBox.square(
                      dimension: 188,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          const CircularProgressIndicator(
                            value: 0,
                            strokeWidth: 7,
                            backgroundColor: Inferno.surface,
                          ),
                          Center(
                            child: Text(
                              'Desactivado',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  const Text('Ajustes rápidos'),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final label in const [
                        '15 min',
                        '30 min',
                        '45 min',
                        '60 min',
                        'Fin de canción',
                      ])
                        ChoiceChip(label: Text(label), selected: false),
                    ],
                  ),
                  const SizedBox(height: 12),
                  const Card(
                    color: Inferno.surface,
                    child: Column(
                      children: [
                        SwitchListTile(
                          secondary: Icon(LucideIcons.volume2),
                          title: Text('Bajar volumen gradualmente'),
                          value: false,
                          onChanged: null,
                        ),
                        SwitchListTile(
                          secondary: Icon(LucideIcons.pause),
                          title: Text('Pausar al finalizar'),
                          value: false,
                          onChanged: null,
                        ),
                        SwitchListTile(
                          secondary: Icon(LucideIcons.power),
                          title: Text('Cerrar aplicación al terminar'),
                          value: false,
                          onChanged: null,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text('El temporizador aún no está disponible.'),
                ],
              ],
            ),
          ),
        ),
      );
    },
  ),
);
