import 'dart:async';
import 'dart:math' show max, min;
import 'dart:typed_data';

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:lucide_flutter/lucide_flutter.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/inferno_widgets.dart';
import '../domain/playback_state.dart';
import 'playback_controller.dart';
import 'playback_feature_screens.dart';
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
  Uint8List? _cover;
  List<int> _colors = const [];
  final _displayedColors = ValueNotifier<List<int>>(const []);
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
      _cover = null;
      _colors = const [];
      _controller.addListener(_onPlayback);
      _onPlayback();
    }
  }

  void _onPlayback() {
    final state = _controller.state;
    final uri = state.originalArtworkAvailable ? state.trackUri : null;
    if (uri != _artworkUri) {
      _artworkUri = uri;
      final request = ++_artworkRequest;
      if (uri != null) unawaited(_loadArtwork(uri, request));
    }
    if (!state.artworkPending && uri == null) {
      _cover = _controller.artwork;
      _colors = const [];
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
      _cover,
      _colors,
      _controller.error,
    );
    if (visible != _visibleState) {
      setState(() => _visibleState = visible);
    }
  }

  Future<void> _loadArtwork(String uri, int request) async {
    PlaybackArtwork? artwork;
    try {
      artwork = await _controller.originalArtwork(uri);
    } on Exception {
      // A disconnected service may still have a thumbnail available.
    }
    if (mounted && request == _artworkRequest) {
      _cover = artwork?.bytes ?? _controller.artwork;
      _colors = artwork?.colors ?? const [];
      _onPlayback();
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_onPlayback);
    _displayedColors.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final transition = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 420);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Inferno.chrome.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemStatusBarContrastEnforced: false,
        systemNavigationBarContrastEnforced: false,
      ),
      child: Scaffold(
        body: Stack(
          fit: StackFit.expand,
          children: [
            RepaintBoundary(
              child: ValueListenableBuilder(
                valueListenable: _displayedColors,
                builder: (context, colors, _) {
                  final tint = colors.isEmpty
                      ? Inferno.red
                      : Color(colors.first);
                  final accent = colors.length > 1
                      ? Color(colors[1])
                      : colors.isEmpty
                      ? Inferno.orange
                      : tint;
                  final blend = Color.lerp(tint, accent, .48)!;
                  return AnimatedContainer(
                    duration: transition,
                    curve: Curves.easeOut,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [
                          Color.lerp(Inferno.background, blend, .29)!,
                          Color.lerp(Inferno.background, tint, .40)!,
                          Color.lerp(Inferno.background, accent, .18)!,
                          Color.lerp(Inferno.background, blend, .31)!,
                        ],
                        stops: const [0, .30, .67, 1],
                      ),
                    ),
                  );
                },
              ),
            ),
            SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final width = constraints.maxWidth;
                  final height = constraints.maxHeight;
                  final wide = width >= 680 && (width > height || width >= 900);
                  final contentWidth = min(width, wide ? 860.0 : 510.0);
                  final inset = (contentWidth * .065).clamp(12.0, 32.0);
                  final scale = MediaQuery.textScalerOf(context);
                  final extraText =
                      max(0.0, scale.scale(22) - 22) +
                      max(0.0, scale.scale(14) - 14) +
                      2 * max(0.0, scale.scale(12) - 12);
                  final coverGap = (height * .052).clamp(14.0, 50.0);
                  final titleGap = (height * .064).clamp(14.0, 54.0);
                  final coverSpace = wide
                      ? height - 88
                      : height - 330 - coverGap - titleGap - extraText;
                  final size = min(
                    wide
                        ? contentWidth / 2 - 2 * inset
                        : contentWidth - 2 * inset,
                    max(wide ? 112.0 : 132.0, coverSpace),
                  );
                  final header = Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: max(0, inset - 18),
                    ),
                    child: _PlayerHeader(state: _controller.state),
                  );
                  final cover = Padding(
                    padding: EdgeInsets.symmetric(horizontal: inset),
                    child: Center(
                      child: RepaintBoundary(
                        child: _AnimatedCover(
                          bytes: _cover,
                          colors: _colors,
                          onDisplayed: (colors) =>
                              _displayedColors.value = colors,
                          size: size,
                          duration: transition,
                        ),
                      ),
                    ),
                  );
                  final details = Padding(
                    padding: EdgeInsets.symmetric(horizontal: inset),
                    child: _PlaybackDetail(controller: _controller),
                  );
                  final timeline = Padding(
                    padding: EdgeInsets.symmetric(horizontal: inset),
                    child: _Timeline(
                      key: ValueKey(_controller.state.trackUri),
                      controller: _controller,
                    ),
                  );
                  final controls = Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: max(8, inset - 4),
                    ),
                    child: _PlaybackActions(controller: _controller),
                  );

                  if (wide) {
                    return SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: InfernoWidth(
                        maxWidth: contentWidth,
                        child: Column(
                          children: [
                            header,
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Expanded(child: cover),
                                Expanded(
                                  child: Column(
                                    children: [details, timeline, controls],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  return InfernoWidth(
                    maxWidth: contentWidth,
                    child: CustomScrollView(
                      slivers: [
                        SliverFillRemaining(
                          hasScrollBody: false,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 8, bottom: 12),
                            child: Column(
                              children: [
                                header,
                                SizedBox(height: coverGap),
                                cover,
                                SizedBox(height: titleGap),
                                details,
                                const Spacer(flex: 2),
                                timeline,
                                const Spacer(),
                                controls,
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PlayerHeader extends StatelessWidget {
  const _PlayerHeader({required this.state});

  final PlaybackState state;

  @override
  Widget build(BuildContext context) {
    final typography = Theme.of(context).textTheme;
    final album = state.album;
    return Row(
      children: [
        IconButton(
          icon: const Icon(LucideIcons.chevronDown, size: 20),
          tooltip: 'Cerrar el reproductor',
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        Expanded(
          child: Column(
            children: [
              Text(
                album == null ? 'EN REPRODUCCIÓN' : 'REPRODUCIENDO DESDE ÁLBUM',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: typography.labelSmall?.copyWith(color: Inferno.muted),
              ),
              const SizedBox(height: 2),
              Text(
                album ?? 'Miusicx',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: typography.titleSmall,
              ),
            ],
          ),
        ),
        PopupMenuButton<bool>(
          tooltip: 'Opciones del reproductor',
          enabled: state.hasTrack,
          icon: const Icon(LucideIcons.ellipsisVertical, size: 18),
          itemBuilder: (_) => const [
            PopupMenuItem(
              value: true,
              child: InfernoMenuLabel(
                LucideIcons.info,
                'Información de la canción',
              ),
            ),
          ],
          onSelected: (_) => showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(state.title ?? 'Sin título'),
              content: Text(
                [
                  ?state.artist,
                  ?state.album,
                  if (state.year case final year?) '$year',
                  if (state.duration > Duration.zero)
                    formatMediaTime(state.duration),
                ].join(' · '),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Cerrar'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _AnimatedCover extends StatefulWidget {
  const _AnimatedCover({
    required this.bytes,
    required this.colors,
    required this.onDisplayed,
    required this.size,
    required this.duration,
  });

  final Uint8List? bytes;
  final List<int> colors;
  final ValueChanged<List<int>> onDisplayed;
  final double size;
  final Duration duration;

  @override
  State<_AnimatedCover> createState() => _AnimatedCoverState();
}

class _AnimatedCoverState extends State<_AnimatedCover> {
  ImageProvider? _shown;
  ImageProvider? _requested;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _prepare();
  }

  @override
  void didUpdateWidget(_AnimatedCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    _prepare();
  }

  void _prepare() {
    final bytes = widget.bytes;
    if (bytes == null) {
      _requested = null;
      if (_shown != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && widget.bytes == null && _shown != null) {
            setState(() => _shown = null);
            widget.onDisplayed(const []);
          }
        });
      }
      return;
    }
    final pixels = (widget.size * MediaQuery.devicePixelRatioOf(context))
        .ceil();
    final provider = ResizeImage(
      MemoryImage(bytes),
      width: pixels,
      height: pixels,
      policy: ResizeImagePolicy.fit,
    );
    if (provider == _requested) return;
    _requested = provider;
    if (provider == _shown) return;
    unawaited(_decode(provider));
  }

  Future<void> _decode(ImageProvider provider) async {
    var ready = true;
    await precacheImage(provider, context, onError: (_, _) => ready = false);
    if (mounted && identical(_requested, provider)) {
      setState(() => _shown = ready ? provider : null);
      widget.onDisplayed(ready ? widget.colors : const []);
    }
  }

  @override
  Widget build(BuildContext context) {
    final image = _shown;
    return SizedBox.square(
      dimension: widget.size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: ColoredBox(
          color: Inferno.surface,
          child: AnimatedSwitcher(
            duration: widget.duration,
            switchInCurve: Curves.easeOut,
            transitionBuilder: (child, animation) => AnimatedBuilder(
              animation: animation,
              child: child,
              builder: (context, child) => Opacity(
                opacity: animation.status == AnimationStatus.reverse
                    ? 1
                    : animation.value,
                child: child,
              ),
            ),
            child: image == null
                ? PlaybackCover(bytes: null, size: widget.size, radius: 20)
                : Image(
                    key: ValueKey(image),
                    image: image,
                    width: widget.size,
                    height: widget.size,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                  ),
          ),
        ),
      ),
    );
  }
}

class _PlaybackDetail extends StatelessWidget {
  const _PlaybackDetail({required this.controller});

  final PlaybackController controller;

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
        Row(
          spacing: 4,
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
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -.35,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    state.hasTrack ? metadata : ' ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Inferno.muted,
                    ),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: state.favorite
                  ? 'Quitar de favoritos'
                  : 'Añadir a favoritos',
              isSelected: state.favorite,
              icon: const Icon(LucideIcons.heart, size: 22),
              selectedIcon: const CustomPaint(
                size: Size.square(22),
                painter: _FavoriteHeart(),
              ),
              onPressed: state.hasTrack ? controller.toggleFavorite : null,
            ),
          ],
        ),
        const SizedBox(height: 3),
        if (controller.error case final error?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              error,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }
}

class _PlaybackActions extends StatelessWidget {
  const _PlaybackActions({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 12),
      _TransportControls(controller: controller, aligned: true),
      const SizedBox(height: 14),
      _PlayerOptions(controller: controller),
    ],
  );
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
  const _TransportControls({required this.controller, this.aligned = false});

  final PlaybackController controller;
  final bool aligned;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    final repeating = state.repeat != PlaybackRepeat.off;
    final repeatLabel = switch (state.repeat) {
      PlaybackRepeat.off => 'Sin repetición',
      PlaybackRepeat.all => 'Repetir todo',
      PlaybackRepeat.one => 'Repetir canción',
    };
    final buttons = <Widget>[
      IconButton(
        tooltip: state.shuffled ? 'Desactivar aleatorio' : 'Activar aleatorio',
        isSelected: state.shuffled,
        selectedIcon: const Icon(LucideIcons.shuffle, color: Inferno.orange),
        onPressed: controller.toggleShuffle,
        icon: const Icon(LucideIcons.shuffle),
      ),
      IconButton(
        tooltip: 'Canción anterior',
        iconSize: 25,
        onPressed: state.canPrevious ? controller.previous : null,
        icon: const Icon(LucideIcons.skipBack),
      ),
      PlaybackToggle(controller: controller, large: true, lightIcon: aligned),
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
    ];
    if (aligned) {
      return Row(
        children: [
          for (final button in buttons)
            Expanded(
              flex: button is PlaybackToggle ? 2 : 1,
              child: Center(child: button),
            ),
        ],
      );
    }
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 8,
        children: buttons,
      ),
    );
  }
}

class PlaybackToggle extends StatelessWidget {
  const PlaybackToggle({
    super.key,
    required this.controller,
    this.large = false,
    this.lightIcon = false,
  });

  final PlaybackController controller;
  final bool large;
  final bool lightIcon;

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
        foregroundColor: large && !lightIcon ? Inferno.background : Inferno.ink,
        disabledBackgroundColor: large ? Inferno.red : null,
        disabledForegroundColor: large && !lightIcon
            ? Inferno.background
            : Inferno.ink,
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
  Widget build(BuildContext context) {
    final options = [
      _PlayerOption(
        label: 'Letras',
        icon: LucideIcons.music,
        onPressed: () => showPlaybackFeature(
          context,
          controller,
          PlaybackFeature.lyrics,
          footer: _PlayerRouteFooter(controller: controller),
        ),
      ),
      _PlayerOption(
        label: 'Cola',
        icon: LucideIcons.listMusic,
        onPressed: () => showPlaybackQueue(
          context,
          controller,
          footer: _PlayerRouteFooter(controller: controller),
        ),
      ),
      _PlayerOption(
        label: 'Temporizador',
        icon: LucideIcons.timer,
        onPressed: () => showPlaybackFeature(
          context,
          controller,
          PlaybackFeature.timer,
          footer: _PlayerRouteFooter(controller: controller),
        ),
      ),
    ];
    return Material(
      color: Inferno.surface.withValues(alpha: .67),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final option in options) Expanded(child: option)],
        ),
      ),
    );
  }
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
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ),
    );
    return enabled
        ? button
        : Tooltip(message: '$label · Próximamente', child: button);
  }
}

class _PlayerRouteFooter extends StatelessWidget {
  const _PlayerRouteFooter({required this.controller});

  final PlaybackController controller;

  @override
  Widget build(BuildContext context) => Material(
    color: Inferno.surface,
    child: SafeArea(
      top: false,
      child: InfernoWidth(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Timeline(controller: controller),
              ListenableBuilder(
                listenable: controller.controls,
                builder: (context, _) =>
                    _TransportControls(controller: controller),
              ),
            ],
          ),
        ),
      ),
    ),
  );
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
