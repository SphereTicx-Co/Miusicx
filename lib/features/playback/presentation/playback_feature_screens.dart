import 'package:material_ui/material_ui.dart';
import 'package:lucide_flutter/lucide_flutter.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import 'playback_controller.dart';
import 'playback_backdrop.dart';
import 'lyrics_screen.dart';

enum PlaybackFeature { lyrics, timer }

Future<void> showPlaybackFeature(
  BuildContext context,
  PlaybackController controller,
  PlaybackFeature feature, {
  required Widget footer,
}) => feature == PlaybackFeature.timer
    ? showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.transparent,
        builder: (_) => ClipRRect(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: PlaybackSurface(
            controller,
            child: Padding(
              padding: const EdgeInsets.only(top: 20),
              child: SleepSheet(controller),
            ),
          ),
        ),
      )
    : Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => ListenableBuilder(
            listenable: controller.controls,
            builder: (_, _) => LyricsScreen(
              controller,
              footer,
              key: ValueKey(controller.state.trackUri),
            ),
          ),
        ),
      );

String _clock(int seconds) {
  String two(int n) => n.toString().padLeft(2, '0');
  return [
    if (seconds >= 3600) two(seconds ~/ 3600),
    two(seconds ~/ 60 % 60),
    two(seconds % 60),
  ].join(':');
}

class SleepSheet extends StatefulWidget {
  const SleepSheet(this.player, {super.key});
  final PlaybackController player;
  @override
  State<SleepSheet> createState() => _SleepState();
}

class _SleepState extends State<SleepSheet> {
  late final initial = widget.player.state;
  late bool songs = initial.sleepSongs > 0;
  late int fade = initial.sleepFade;
  late int minutes = initial.sleepMs > 0
      ? (initial.sleepMs / 60000).ceil()
      : 30;
  late int count = initial.sleepSongs > 0 ? initial.sleepSongs : 1;
  List<int>? recent;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      final value = await widget.player.recentSleep();
      if (mounted && value != null) {
        setState(() => recent = value.split(',').map(int.parse).toList());
      }
    } on Exception {
      return;
    }
  }

  Future<void> custom() async {
    int hours = songs ? 0 : minutes ~/ 60;
    int? units = songs ? count : minutes % 60;
    final limit = songs ? 999 : 1440;
    final value = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, refresh) {
          final n = units == null ? 0 : hours * 60 + units!;
          return AlertDialog(
            title: Text(songs ? 'Canciones' : 'Duración'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!songs)
                    DropdownButtonFormField<int>(
                      initialValue: hours,
                      decoration: const InputDecoration(labelText: 'Horas'),
                      items: [
                        for (int i = 0; i <= 24; i++)
                          DropdownMenuItem(value: i, child: Text('$i')),
                      ],
                      onChanged: (v) => refresh(() => hours = v ?? 0),
                    ),
                  TextFormField(
                    initialValue: units?.toString(),
                    keyboardType: TextInputType.number,
                    autofocus: true,
                    onChanged: (v) => refresh(() => units = int.tryParse(v)),
                    decoration: InputDecoration(
                      labelText: songs ? 'De 1 a 999' : 'Minutos · 0 a 59',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                style: TextButton.styleFrom(foregroundColor: Inferno.ink),
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                onPressed:
                    n >= 1 &&
                        n <= limit &&
                        (songs || units! >= 0 && units! < 60)
                    ? () => Navigator.pop(context, n)
                    : null,
                child: const Text('Aceptar'),
              ),
            ],
          );
        },
      ),
    );
    if (value != null && mounted) {
      setState(() {
        if (songs) {
          count = value;
        } else {
          minutes = value;
        }
      });
    }
  }

  Future<void> apply(int min, int tracks, int seconds) async {
    await widget.player.sleep(min, tracks, seconds);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final last = recent;
    return SafeArea(
      child: InfernoWidth(
        maxWidth: 500,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Temporizador',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              ListenableBuilder(
                listenable: widget.player,
                builder: (_, _) {
                  final s = widget.player.state;
                  final value = s.sleepSongs > 0
                      ? '${s.sleepSongs} pistas'
                      : s.sleepMs > 0
                      ? _clock((s.sleepMs / 1000).ceil())
                      : songs
                      ? '$count pistas'
                      : _clock(minutes * 60);
                  return Column(
                    children: [
                      Text(
                        s.sleeping ? 'Restante' : 'Pausar en',
                        style: const TextStyle(color: Inferno.muted),
                      ),
                      Text(
                        value.replaceFirst(RegExp(r'^1 pistas'), '1 pista'),
                        style: Theme.of(context).textTheme.displaySmall
                            ?.copyWith(color: Inferno.ink),
                      ),
                      if (s.sleeping)
                        TextButton(
                          onPressed: () => apply(0, 0, 0),
                          style: TextButton.styleFrom(
                            foregroundColor: Inferno.ink,
                          ),
                          child: const Text('Cancelar temporizador'),
                        ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Tiempo')),
                  ButtonSegment(value: true, label: Text('Canciones')),
                ],
                selected: {songs},
                onSelectionChanged: (v) => setState(() => songs = v.first),
              ),
              Wrap(
                spacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final n
                      in songs
                          ? {1, 2, 3, 5, count}
                          : {15, 30, 45, 60, minutes})
                    ChoiceChip(
                      label: Text(
                        songs
                            ? n == 1
                                  ? 'Actual'
                                  : '$n'
                            : n % 60 == 0
                            ? '${n ~/ 60} h'
                            : '$n min',
                      ),
                      selected: (songs ? count : minutes) == n,
                      onSelected: (_) => setState(() {
                        if (songs) {
                          count = n;
                        } else {
                          minutes = n;
                        }
                      }),
                    ),
                  TextButton.icon(
                    onPressed: custom,
                    style: TextButton.styleFrom(foregroundColor: Inferno.ink),
                    icon: const Icon(LucideIcons.pencil, size: 16),
                    label: Text(songs ? 'Otra cantidad' : 'Horas y minutos'),
                  ),
                ],
              ),
              if (songs)
                const Text(
                  'Solo cuentan las canciones que terminan, incluidas las repeticiones.',
                  style: TextStyle(color: Inferno.muted),
                ),
              const SizedBox(height: 12),
              const Text('Atenuación al final'),
              Wrap(
                spacing: 8,
                children: [
                  for (final n in [0, 5, 10, 30])
                    ChoiceChip(
                      label: Text(n == 0 ? 'Sin efecto' : '$n s'),
                      selected: fade == n,
                      onSelected: (_) => setState(() => fade = n),
                    ),
                ],
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: () =>
                    apply(songs ? 0 : minutes, songs ? count : 0, fade),
                child: Text(
                  initial.sleeping
                      ? 'Reiniciar con estos ajustes'
                      : 'Iniciar temporizador',
                ),
              ),
              if (last != null && last.length == 3)
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Inferno.ink),
                  onPressed: () => apply(last[0], last[1], last[2]),
                  child: Text(
                    'Repetir · ${last[0] > 0 ? "${last[0]} min" : "${last[1]} pistas"} · ${last[2]} s de atenuación',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
