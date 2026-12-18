import 'package:flutter/foundation.dart';

import '../../library/domain/local_track.dart';
import '../../library/domain/library_activity.dart';
import '../../library/presentation/library_controller.dart';
import '../domain/m3u.dart';

import '../data/android_playlist_store.dart';
import '../domain/local_playlist.dart';

class PlaylistController extends ChangeNotifier {
  LibraryController? _library;
  void bind(LibraryController library) {
    _library = library;
    library.activity.addListener(_refresh);
    library.addListener(_refresh);
  }

  List<LocalTrack>? _lastTracks;
  LibraryActivity? _lastActivity;
  void _refresh() {
    final library = _library;
    if (library == null) return;
    final tracks = library.result?.tracks;
    if (identical(tracks, _lastTracks) &&
        identical(library.activity.value, _lastActivity)) {
      return;
    }
    _lastTracks = tracks;
    _lastActivity = library.activity.value;
    if (!_lists.any((list) => list.rule != null)) return;
    final resolved = _resolve(_lists);
    if (!listEquals(resolved, _lists)) {
      _lists = resolved;
      notifyListeners();
    }
  }

  List<LocalPlaylist> _resolve(List<LocalPlaylist> lists) {
    final library = _library;
    final tracks = library?.result?.tracks;
    if (library == null || tracks == null) return lists;
    final now = DateTime.now();
    return List.unmodifiable(
      lists.map((list) {
        final ids = list.rule?.resolve(tracks, library.activity.value, now);
        return ids == null || listEquals(ids, list.trackIds)
            ? list
            : list.copy(ids: ids);
      }),
    );
  }

  Future<({int id, int missing})?> importFile() async {
    final data = await _store.pick();
    if (data == null) return null;
    final path = data['path'] as String;
    final bytes = data['bytes'] as Uint8List;
    final tracks = _library?.result?.tracks ?? const <LocalTrack>[];
    final parsed = await compute((_) => M3u.decode(bytes, path, tracks), null);
    final ids = parsed.ids;
    if (ids.isEmpty) throw const FormatException();
    final name =
        parsed.name ??
        (data['displayName'] as String? ?? path.split('/').last.split(':').last)
            .replaceFirst(RegExp(r'\.m3u8?$', caseSensitive: false), '');
    final id = await create(
      name.trim().isEmpty ? 'Importada' : name,
      trackIds: ids,
      preserveOrder: true,
    );
    if (id == null) throw const FormatException();
    return (
      id: id,
      missing: ids.where((id) => id.startsWith('missing:')).length,
    );
  }

  Future<bool?> exportFile(LocalPlaylist list, String extension) =>
      _store.export(
        '${list.name}.$extension',
        M3u.encode(list.trackIds, name: list.name),
      );
  Future<bool> favorite(LocalPlaylist list) =>
      _replace(list.copy(favorite: !list.favorite));
  Future<bool> changeRule(LocalPlaylist list, SmartRule rule) =>
      _replace(list.copy(rule: rule));
  Future<bool> _replace(LocalPlaylist changed) => _save([
    for (final item in _lists)
      if (item.id == changed.id) changed else item,
  ]);

  Future<bool> addMany(Set<int> targets, List<String> ids) => _save([
    for (final list in _lists)
      if (targets.contains(list.id) && list.rule == null)
        list.copy(ids: _append(list.trackIds, ids))
      else
        list,
  ]);
  List<String> _append(List<String> existing, Iterable<String> ids) {
    final seen = existing.toSet();
    return [...existing, ...ids.where(seen.add)];
  }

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
      _lists = _resolve(await _store.read());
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
    SmartRule? rule,
    bool preserveOrder = false,
  }) async {
    final text = name.trim();
    if (text.isEmpty) return null;
    final id = _nextId;
    final saved = await _save([
      ..._lists,
      LocalPlaylist(
        id: id,
        name: text,
        rule: rule,
        trackIds: preserveOrder ? trackIds.toList() : trackIds.toSet().toList(),
      ),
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
    if (list == null || list.rule != null) return Future.value(false);
    return addMany({id}, trackIds.toList());
  }

  Future<bool> removeAt(int id, int index) {
    final list = find(id);
    if (list == null ||
        list.rule != null ||
        index < 0 ||
        index >= list.trackIds.length) {
      return Future.value(false);
    }
    return _update(id, trackIds: list.trackIds.toList()..removeAt(index));
  }

  Future<bool> reorder(int id, int from, int to) {
    final list = find(id);
    if (list == null || list.rule != null || from == to) {
      return Future.value(false);
    }
    final ids = list.trackIds.toList();
    if (from < 0 || from >= ids.length || to < 0 || to >= ids.length) {
      return Future.value(false);
    }
    final track = ids.removeAt(from);
    ids.insert(to, track);
    return _save([
      for (final item in _lists)
        if (item.id == id) list.copy(ids: ids) else item,
    ], optimistic: true);
  }

  Future<bool> _update(int id, {String? name, List<String>? trackIds}) {
    final list = find(id);
    if (list == null) return Future.value(false);
    return _replace(list.copy(name: name, ids: trackIds));
  }

  Future<bool> _save(
    List<LocalPlaylist> next, {
    bool optimistic = false,
  }) async {
    if (busy || !loaded || _disposed) return false;
    final previous = _lists;
    busy = true;
    error = null;
    if (optimistic) _lists = List.unmodifiable(next);
    notifyListeners();
    try {
      await _store.write(next);
      if (!optimistic) _lists = _resolve(List.unmodifiable(next));
      return true;
    } catch (_) {
      if (optimistic) _lists = _resolve(previous);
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
    _library?.activity.removeListener(_refresh);
    _library?.removeListener(_refresh);
    _disposed = true;
    super.dispose();
  }
}
