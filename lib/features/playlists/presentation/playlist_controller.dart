import 'package:flutter/foundation.dart';

import '../data/android_playlist_store.dart';
import '../domain/local_playlist.dart';

class PlaylistController extends ChangeNotifier {
  final _store = const AndroidPlaylistStore();
  List<LocalPlaylist> _lists = const [];
  bool _disposed = false;
  int _nextId = 1;
  bool busy = false;
  bool loaded = false;
  String? error;

  List<LocalPlaylist> get lists => _lists;

  LocalPlaylist? find(int id) {
    for (final list in _lists) {
      if (list.id == id) return list;
    }
    return null;
  }

  Future<void> load() async {
    if (busy || loaded) return;
    busy = true;
    error = null;
    notifyListeners();
    try {
      _lists = await _store.read();
      for (final list in _lists) {
        if (list.id >= _nextId) _nextId = list.id + 1;
      }
      loaded = true;
    } catch (_) {
      error = 'No se pudieron abrir las listas.';
    } finally {
      _finish();
    }
  }

  Future<int?> create(
    String name, {
    Iterable<String> trackIds = const [],
  }) async {
    final text = name.trim();
    if (text.isEmpty) return null;
    final id = _nextId;
    final saved = await _save([
      ..._lists,
      LocalPlaylist(id: id, name: text, trackIds: trackIds.toSet().toList()),
    ]);
    if (!saved) return null;
    _nextId++;
    return id;
  }

  Future<bool> rename(int id, String name) {
    final text = name.trim();
    return text.isEmpty ? Future.value(false) : _update(id, name: text);
  }

  Future<bool> delete(int id) =>
      _save(_lists.where((list) => list.id != id).toList());

  Future<bool> add(int id, Iterable<String> trackIds) {
    final list = find(id);
    if (list == null) return Future.value(false);
    return _update(id, trackIds: {...list.trackIds, ...trackIds}.toList());
  }

  Future<bool> remove(int id, String trackId) {
    final list = find(id);
    if (list == null) return Future.value(false);
    return _update(
      id,
      trackIds: list.trackIds.where((item) => item != trackId).toList(),
    );
  }

  Future<bool> reorder(int id, int from, int to) {
    final list = find(id);
    if (list == null || from == to) return Future.value(false);
    final ids = list.trackIds.toList();
    if (from < 0 || from >= ids.length || to < 0 || to >= ids.length) {
      return Future.value(false);
    }
    final track = ids.removeAt(from);
    ids.insert(to, track);
    return _update(id, trackIds: ids);
  }

  Future<bool> _update(int id, {String? name, List<String>? trackIds}) {
    final list = find(id);
    if (list == null) return Future.value(false);
    final changed = LocalPlaylist(
      id: id,
      name: name ?? list.name,
      trackIds: trackIds == null ? list.trackIds : List.unmodifiable(trackIds),
    );
    return _save([
      for (final item in _lists)
        if (item.id == id) changed else item,
    ]);
  }

  Future<bool> _save(List<LocalPlaylist> next) async {
    if (busy || !loaded || _disposed) return false;
    busy = true;
    error = null;
    notifyListeners();
    try {
      await _store.write(next);
      _lists = List.unmodifiable(next);
      return true;
    } catch (_) {
      error = 'No se pudieron guardar los cambios.';
      return false;
    } finally {
      _finish();
    }
  }

  void _finish() {
    busy = false;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
