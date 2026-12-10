import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../library/domain/local_track.dart';
import '../../library/data/library_artwork.dart';
import '../data/android_playback.dart';
import '../domain/playback_state.dart';

class PlaybackController extends ChangeNotifier {
  final _engine = const AndroidPlayback();
  final libraryArtwork = LibraryArtwork();
  StreamSubscription<PlaybackState>? _subscription;
  PlaybackState _state = const PlaybackState();
  bool _closed = false;
  String? _commandError;
  Uint8List? _artwork;
  String? _requestedArtwork;
  final _controls = ValueNotifier<Object?>(null);

  Listenable get controls => _controls;

  void _publish() {
    _controls.value = (
      state.title,
      state.artist,
      state.hasTrack,
      state.trackUri,
      state.status,
      state.awaitingFocus,
      state.canNext,
      state.shuffled,
      state.activityRevision,
      artwork,
      error,
    );
    notifyListeners();
  }

  PlaybackState get state => _state;
  Uint8List? get artwork => _artwork;
  String? get error =>
      _commandError ??
      switch (_state.error) {
        'access_lost' =>
          'Ya no hay acceso al archivo. Revisa la carpeta en Ajustes.',
        'playback_failed' => 'No se pudo reproducir este archivo.',
        'focus_denied' => 'Otra aplicación tiene el foco de audio.',
        'call_active' => 'La reproducción está pausada durante la llamada.',
        _ => null,
      };

  Future<void> connect() async {
    try {
      await _attach();
    } on MissingPluginException {
      // The library can still be displayed when the Android service is absent.
    } catch (_) {
      _showConnectionError();
    }
  }

  Future<void> _attach() async {
    if (_subscription != null) return;
    await _engine.connect();
    if (_closed || _subscription != null) return;
    _subscription = _engine.states.listen((state) {
      if (_closed) return;
      if (state.trackUri != _state.trackUri) {
        _artwork = null;
        _requestedArtwork = null;
      }
      _state = state;
      _commandError = null;
      final uri = state.trackUri;
      if (state.artworkAvailable && uri != null && uri != _requestedArtwork) {
        _requestedArtwork = uri;
        unawaited(_loadArtwork(uri));
      }
      _publish();
    }, onError: (Object _) => _showConnectionError());
  }

  Future<void> playQueue(
    List<LocalTrack> tracks,
    int index, {
    bool? shuffled,
  }) => _run(() async {
    await _attach();
    if (!_closed) await _engine.playQueue(tracks, index, shuffled: shuffled);
  });

  Future<void> toggle() =>
      _run(state.canPause ? _engine.pause : _engine.resume);
  Future<void> stop() => _run(_engine.stop);
  Future<void> previous() => _run(_engine.previous);
  Future<void> next() => _run(_engine.next);
  Future<List<PlaybackQueueItem>> readQueue() => _engine.readQueue();
  Future<PlaybackArtwork?> originalArtwork(String uri) =>
      _engine.originalArtwork(uri);
  Future<void> toggleFavorite() async {
    if (state.trackUri case final uri?) {
      await _run(() => _engine.favorite(uri, !state.favorite));
    }
  }

  Future<void> seek(Duration position) => _run(() => _engine.seek(position));
  Future<void> toggleShuffle() => _run(() => _engine.shuffle(!state.shuffled));
  Future<void> cycleRepeat() => _run(
    () => _engine.repeat(switch (state.repeat) {
      PlaybackRepeat.off => PlaybackRepeat.all,
      PlaybackRepeat.all => PlaybackRepeat.one,
      PlaybackRepeat.one => PlaybackRepeat.off,
    }),
  );

  Future<void> _loadArtwork(String uri) async {
    try {
      final artwork = await _engine.artwork(uri);
      if (_closed || _state.trackUri != uri || artwork == null) return;
      _artwork = artwork;
      _publish();
    } on Exception {
      // A disconnected service leaves the fallback icon visible.
    }
  }

  Future<void> _run(Future<void> Function() command) async {
    try {
      await command();
    } on PlatformException catch (error) {
      _showConnectionError(
        error.code == 'foreground_failed'
            ? 'Android no pudo iniciar el servicio de reproducción.'
            : null,
      );
    } catch (_) {
      _showConnectionError();
    }
  }

  void _showConnectionError([String? message]) {
    if (_closed) return;
    _commandError = message ?? 'No se pudo conectar con el reproductor.';
    _publish();
  }

  @override
  void dispose() {
    _closed = true;
    _controls.dispose();
    libraryArtwork.clear();
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
