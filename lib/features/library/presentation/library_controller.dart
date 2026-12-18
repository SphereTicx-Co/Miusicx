import 'package:flutter/foundation.dart';

import '../data/android_music_library.dart';
import '../domain/library_scan.dart';
import '../domain/library_activity.dart';

class LibraryController extends ChangeNotifier {
  final _library = const AndroidMusicLibrary();
  bool _disposed = false;
  bool busy = false;
  bool refreshing = false;
  LibraryScan? result;
  String? error;
  final activity = ValueNotifier(const LibraryActivity());
  int _activityRequest = 0;

  Future<void> refreshActivity() async {
    final request = ++_activityRequest;
    try {
      final value = await _library.readActivity();
      if (!_disposed && request == _activityRequest) {
        activity.value = value;
      }
    } on Exception {
      // Preserve the last snapshot when the native service is unavailable.
    }
  }

  Future<String?> refresh() async {
    final previous = result;
    if (_disposed || busy || previous == null) return null;
    busy = refreshing = true;
    final request = _activityRequest;
    notifyListeners();
    try {
      final next = await _library.scan(
        previous: previous,
        activity: activity.value,
      );
      if (_disposed) return null;
      result = next;
      final changed =
          !identical(previous.tracks, next.tracks) ||
          !identical(previous.folders, next.folders);
      error = null;
      if (request == _activityRequest) {
        activity.value = next.activity;
      } else if (changed) {
        await refreshActivity();
      }
      return null;
    } on Exception {
      return 'No se pudo actualizar la biblioteca. Revisa el acceso a las carpetas.';
    } finally {
      busy = refreshing = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> scan() => _run(_rescan, 'No se pudieron leer las carpetas.');

  Future<void> addFolder() => _run(() async {
    if (await _library.pickFolder()) await _rescan();
  }, 'No se pudo añadir la carpeta.');

  Future<void> removeFolder(Uri uri) => _run(() async {
    await _library.removeFolder(uri);
    await _rescan();
  }, 'No se pudo quitar la carpeta.');

  Future<void> _rescan() async {
    result = null;
    final request = _activityRequest;
    final scanned = await _library.scan();
    result = scanned;
    if (!_disposed && request == _activityRequest) {
      activity.value = scanned.activity;
    }
  }

  Future<void> _run(Future<void> Function() action, String message) async {
    if (busy || _disposed) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await action();
    } catch (_) {
      error = message;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    activity.dispose();
    super.dispose();
  }
}
