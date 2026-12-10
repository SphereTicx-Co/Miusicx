import 'dart:async';

import 'dart:typed_data';

import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../domain/playback_state.dart';
import 'playback_controller.dart';
import 'playback_cover.dart';
import 'playback_queue_sheet.dart';

class NowPlayingScreen extends StatefulWidget {
  const NowPlayingScreen({super.key, required this.controller});

  final PlaybackController controller;

  @override
  State<NowPlayingScreen> createState() => _NowPlayingScreenState();
}

class _NowPlayingScreenState extends State<NowPlayingScreen> {
  PlaybackController get _controller => widget.controller;
  Object? _visibleState;
  PlaybackArtwork? _originalArtwork;
  String? _artworkUri;
  int _artworkRequest = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onPlayback);
    _onPlayback();
  }

  @override
  void didUpdateWidget(NowPlayingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != _controller) {
      oldWidget.controller.removeListener(_onPlayback);
      _artworkUri = null;
      _artworkRequest++;
      _originalArtwork = null;
      _controller.addListener(_onPlayback);
      _onPlayback();
    }
  }

  void _onPlayback() {
    final state = _controller.state;
    final uri = state.originalArtworkAvailable ? state.trackUri : null;
    if (uri != _artworkUri) {
      _artworkUri = uri;
      _originalArtwork = null;
      final request = ++_artworkRequest;
      if (uri != null) unawaited(_loadArtwork(uri, request));
    }

    final visible = (
      state.trackUri,
      state.title,
      state.artist,
      state.album,
      state.year,
      state.favorite,
      state.hasTrack,
      state.status,
      state.awaitingFocus,
      state.canPrevious,
      state.canNext,
      state.shuffled,
      state.repeat,
      state.count > 0,
      _originalArtwork?.bytes ?? _controller.artwork,
      _controller.error,
    );
    if (visible != _visibleState) {
      setState(() => _visibleState = visible);
    }
  }

  Future<void> _loadArtwork(String uri, int request) async {
    try {
      final artwork = await _controller.originalArtwork(uri);
      if (mounted && request == _artworkRequest && artwork != null) {
        _originalArtwork = artwork;
        _onPlayback();
      }
    } on Exception {
      // Use the thumbnail and Inferno when the original cannot be read.
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onPlayback);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = _originalArtwork?.colors ?? const <int>[];
    final tint = colors.isEmpty ? Inferno.red : Color(colors.first);
    final accent = colors.length > 1
        ? Color(colors[1])
        : colors.isEmpty
        ? Inferno.orange
        : tint;
    final transition = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 420);
    return Scaffold(
      body: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(
            child: AnimatedContainer(
              duration: transition,
              curve: Curves.easeInOut,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(.16, -.38),
                  radius: .73,
                  colors: [
                    Color.lerp(Inferno.background, tint, .24)!,
                    Color.lerp(Inferno.background, accent, .10)!,
                    Inferno.background,
                  ],
                  stops: const [0, .57, 1],
                ),
              ),
            ),
          ),
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final wide = constraints.maxWidth >= 680;
                final inset = (constraints.maxWidth * .052).clamp(14.0, 38.0);
                final compact = constraints.maxHeight < 680;
                final cover = _CoverStage(
                  bytes: _originalArtwork?.bytes ?? _controller.artwork,
                  wide: wide,
                );
                final detail = _PlaybackDetail(
                  controller: _controller,
                  inset: inset,
                  compact: compact,
                );
                return SingleChildScrollView(
                  padding: EdgeInsets.only(
                    top: compact ? 6 : 12,
                    bottom: compact ? 8 : 14,
                  ),
                  child: InfernoWidth(
                    maxWidth: wide ? 900 : 500,
                    child: Column(
                      children: [
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: inset - 4),
                          child: _PlayerHeader(album: _controller.state.album),
                        ),
                        SizedBox(height: compact ? 12 : 28),
                        if (wide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Expanded(child: cover),
                              Expanded(child: detail),
                            ],
                          )
                        else ...[
                          cover,
                          SizedBox(height: compact ? 14 : 34),
                          detail,
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PlayerHeader extends StatelessWidget {
  const _PlayerHeader({this.album});

  final String? album;

  @override
  Widget build(BuildContext context) {
    final typography = Theme.of(context).textTheme;
    return Row(
      children: [
        IconButton(
          icon: const Icon(LucideIcons.chevronDown),
          tooltip: 'Cerrar el reproductor',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        Expanded(
          child: Column(
            children: [
              Text(
                album == null ? 'EN REPRODUCCIÓN' : 'ÁLBUM',
                textAlign: TextAlign.center,
                style: typography.labelSmall?.copyWith(color: Inferno.muted),
              ),
              if (album case final name?)
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: typography.bodyMedium,
                ),
            ],
          ),
        ),
        const SizedBox(width: 48),
      ],
    );
  }
}

class _CoverStage extends StatelessWidget {
  const _CoverStage({required this.bytes, required this.wide});

  final Uint8List? bytes;
  final bool wide;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = (constraints.maxWidth * (wide ? .86 : .90)).clamp(
        1.0,
        430.0,
      );
      return Center(
        child: RepaintBoundary(
          child: PlaybackCover(
            bytes: bytes,
            size: size,
            radius: 20,
            original: true,
          ),
        ),
      );
    },
  );
}

class _PlaybackDetail extends StatelessWidget {
  const _PlaybackDetail({
    required this.controller,
    required this.inset,
    required this.compact,
  });

  final PlaybackController controller;
  final double inset;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final theme = Theme.of(context);
    final metadata = [
      state.artist ?? 'Artista desconocido',
      if (state.album case final album?) 'Álbum: $album',
      if (state.year case final year?) '$year',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            state.title ??
                                (state.hasTrack ? 'Sin título' : 'Sin canción'),
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: -.55,
                            ),
                          ),
                        ),
                        if (state.hasTrack) ...[
                          Text(
                            metadata,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: Inferno.muted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (state.hasTrack) ...[
                    const SizedBox(width: 12),
                    IconButton(
                      tooltip: state.favorite
                          ? 'Quitar de favoritos'
                          : 'Añadir a favoritos',
                      isSelected: state.favorite,

                      icon: const Icon(LucideIcons.heart),
                      selectedIcon: const CustomPaint(
                        size: Size.square(24),
                        painter: _FavoriteHeart(),
                      ),
                      onPressed: controller.toggleFavorite,
                    ),
                  ],
                ],
              ),
              if (state.hasTrack) ...[
                if (state.status == PlaybackStatus.loading) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(
                    semanticsLabel: 'Preparando audio',
                  ),
                ],
                SizedBox(height: compact ? 4 : 10),
                _Timeline(
                  key: ValueKey(state.trackUri),
                  controller: controller,
                ),
                SizedBox(height: compact ? 10 : 13),
                _TransportControls(controller: controller),
              ],
              if (controller.error case final error?)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    error,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(height: compact ? 15 : 24),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: inset),
          child: _PlayerOptions(controller: controller),
        ),
      ],
    );
  }
}

class _FavoriteHeart extends CustomPainter {
  const _FavoriteHeart();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    final heart = Path()
      ..moveTo(12, 21)
      ..cubicTo(10, 19, 2, 14, 2, 8.7)
      ..cubicTo(2, 2.8, 9, 2, 12, 6.3)
      ..cubicTo(15, 2, 22, 2.8, 22, 8.7)
      ..cubicTo(22, 14, 14, 19, 12, 21)
      ..close();
    canvas.drawPath(heart, Paint()..color = Inferno.red);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FavoriteHeart oldDelegate) => false;
}

class _TransportControls extends StatelessWidget {
  const _TransportControls({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final repeating = state.repeat != PlaybackRepeat.off;
    final repeatLabel = switch (state.repeat) {
      PlaybackRepeat.off => 'Sin repetición',
      PlaybackRepeat.all => 'Repetir todo',
      PlaybackRepeat.one => 'Repetir canción',
    };
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 8,
        children: [
          IconButton(
            tooltip: state.shuffled
                ? 'Desactivar aleatorio'
                : 'Activar aleatorio',
            isSelected: state.shuffled,
            selectedIcon: const Icon(
              LucideIcons.shuffle,
              color: Inferno.orange,
            ),
            onPressed: controller.toggleShuffle,
            icon: const Icon(LucideIcons.shuffle),
          ),
          IconButton(
            tooltip: 'Canción anterior',
            iconSize: 25,
            onPressed: state.canPrevious ? controller.previous : null,
            icon: const Icon(LucideIcons.skipBack),
          ),
          PlaybackToggle(controller: controller, large: true),
          IconButton(
            tooltip: 'Canción siguiente',
            iconSize: 25,
            onPressed: state.canNext ? controller.next : null,
            icon: const Icon(LucideIcons.skipForward),
          ),
          IconButton(
            tooltip: '$repeatLabel. Cambiar modo de repetición',
            isSelected: repeating,
            onPressed: controller.cycleRepeat,
            icon: const Icon(LucideIcons.repeat),
            selectedIcon: Icon(
              state.repeat == PlaybackRepeat.one
                  ? LucideIcons.repeat1
                  : LucideIcons.repeat,
              color: Inferno.orange,
            ),
          ),
        ],
      ),
    );
  }
}

class PlaybackToggle extends StatelessWidget {
  const PlaybackToggle({
    super.key,
    required this.controller,
    this.large = false,
  });

  final PlaybackController controller;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    return IconButton(
      tooltip: state.awaitingFocus
          ? 'Cancelar reanudación automática'
          : state.playing
          ? 'Pausar'
          : 'Reproducir',
      style: IconButton.styleFrom(
        backgroundColor: large ? Inferno.red : null,
        foregroundColor: large ? Inferno.background : Inferno.ink,
        fixedSize: large ? const Size.square(62) : const Size.square(48),
      ),
      iconSize: large ? 25 : 19,
      onPressed: state.status == PlaybackStatus.loading
          ? null
          : controller.toggle,
      icon: Icon(state.canPause ? LucideIcons.pause : LucideIcons.play),
    );
  }
}

class _PlayerOptions extends StatelessWidget {
  const _PlayerOptions({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final options = [
        const _PlayerOption(label: 'Letras', icon: LucideIcons.music),
        _PlayerOption(
          label: 'Cola',
          icon: LucideIcons.listMusic,
          onPressed: () => showPlaybackQueue(context, controller),
        ),
        const _PlayerOption(label: 'Temporizador', icon: LucideIcons.timer),
      ];
      final largeText = MediaQuery.textScalerOf(context).scale(11) > 17;
      return Material(
        color: Inferno.surface,
        borderRadius: BorderRadius.circular(Inferno.radius),
        clipBehavior: Clip.antiAlias,
        child: constraints.maxWidth < 230 || largeText
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: options,
              )
            : Row(
                children: [
                  for (final option in options) Expanded(child: option),
                ],
              ),
      );
    },
  );
}

class _PlayerOption extends StatelessWidget {
  const _PlayerOption({
    required this.label,
    required this.icon,
    this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final button = TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: Inferno.ink,
        disabledForegroundColor: Inferno.muted,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 19),
          const SizedBox(height: 3),
          Text(label, textAlign: TextAlign.center),
        ],
      ),
    );
    return enabled
        ? button
        : Tooltip(message: '$label · Próximamente', child: button);
  }
}

class _Timeline extends StatefulWidget {
  const _Timeline({super.key, required this.controller});

  final PlaybackController controller;

  @override
  State<_Timeline> createState() => _TimelineState();
}

class _TimelineState extends State<_Timeline> {
  double? _drag;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: ListenableBuilder(
      listenable: widget.controller,
      builder: (context, child) {
        final state = widget.controller.state;
        final maximum = state.duration.inMilliseconds.toDouble();
        final position = (_drag ?? state.position.inMilliseconds.toDouble())
            .clamp(0.0, maximum);
        final enabled = state.canSeek;
        final timeStyle = Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: Inferno.muted);
        return Column(
          children: [
            Semantics(
              label: 'Posición de reproducción',
              child: Slider(
                padding: const EdgeInsets.symmetric(horizontal: 0),
                value: position,
                max: maximum == 0 ? 1 : maximum,
                onChanged: enabled
                    ? (value) => setState(() => _drag = value)
                    : null,
                onChangeEnd: enabled
                    ? (value) {
                        widget.controller.seek(
                          Duration(milliseconds: value.round()),
                        );
                        setState(() => _drag = null);
                      }
                    : null,
                semanticFormatterCallback: (value) =>
                    formatMediaTime(Duration(milliseconds: value.round())),
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  formatMediaTime(Duration(milliseconds: position.round())),
                  style: timeStyle,
                ),
                Text(
                  maximum == 0 ? '—' : formatMediaTime(state.duration),
                  style: timeStyle,
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}
