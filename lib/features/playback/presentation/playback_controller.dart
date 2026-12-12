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
  Map<String, String> Function(String uri)? albumTargets;
  Future<void> Function(String uri, String action)? songAction;
  void invalidateSong() {
    _requestedArtwork = null;
    _artwork = null;
    _fullArtwork = null;
    notifyListeners();
  }

  PlaybackState _state = const PlaybackState();
  bool _closed = false;
  String? _commandError;
  Uint8List? _artwork;
  String? _requestedArtwork;
  Future<PlaybackArtwork?>? _fullArtwork;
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
      state.count,
      state.canPrevious,
      state.repeat,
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
        _fullArtwork = null;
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

  Future<void> append(List<LocalTrack> tracks) => _run(() async {
    await _attach();
    if (!_closed) await _engine.append(tracks);
  });

  Future<void> toggle() =>
      _run(state.canPause ? _engine.pause : _engine.resume);
  Future<void> stop() => _run(_engine.stop);
  Future<void> playQueued(int slot, int queueRevision) =>
      _run(() => _engine.playQueued(slot, queueRevision));
  Future<void> clearQueue() => _run(_engine.clearQueue);
  Future<void> previous() => _run(_engine.previous);
  Future<void> next() => _run(_engine.next);
  Future<PlaybackQueue> readQueue() => _engine.readQueue();
  Future<PlaybackArtwork?> originalArtwork(String uri) {
    if (_state.trackUri != uri || !_state.originalArtworkAvailable) {
      return SynchronousFuture(null);
    }
    return _fullArtwork ??= _readOriginalArtwork(uri);
  }

  Future<PlaybackArtwork?> _readOriginalArtwork(String uri) {
    late final Future<PlaybackArtwork?> request;
    void discard() {
      if (identical(_fullArtwork, request)) _fullArtwork = null;
    }

    request = _engine
        .originalArtwork(uri)
        .then(
          (artwork) {
            if (artwork == null) discard();
            return artwork;
          },
          onError: (Object error, StackTrace stack) {
            discard();
            Error.throwWithStackTrace(error, stack);
          },
        );
    return request;
  }

  Future<void> toggleFavorite() async {
    if (state.trackUri case final uri?) {
      await _run(() => _engine.favorite(uri, !state.favorite));
    }
  }

  Future<void> seek(Duration position) => _run(() => _engine.seek(position));
  Future<void> toggleShuffle() => _run(_engine.toggleShuffle);
  Future<void> cycleRepeat() => _run(_engine.cycleRepeat);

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
    _fullArtwork = null;
    _controls.dispose();
    libraryArtwork.clear();
    unawaited(_subscription?.cancel());
    super.dispose();
  }
}
