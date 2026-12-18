import 'dart:convert';

import '../../library/domain/local_track.dart';

class M3u {
  static String _path(String value) {
    if (value.startsWith('file://')) {
      value = Uri.tryParse(value)?.pathSegments.join('/') ?? value;
      value = '/$value';
    }
    value = value
        .replaceAll('\\', '/')
        .replaceFirst(RegExp(r'^primary:'), '/storage/emulated/0/');
    value = value.replaceFirstMapped(
      RegExp(r'^([a-fA-F0-9]{4}-[a-fA-F0-9]{4}):'),
      (m) => '/storage/${m[1]}/',
    );
    final parts = <String>[];
    for (final part in value.split('/')) {
      if (part.isEmpty || part == '.') continue;
      if (part == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else {
        parts.add(part);
      }
    }
    return (value.startsWith('/') ? '/' : '') + parts.join('/');
  }

  static String reference(String id) {
    if (id.startsWith('missing:')) return id.substring(8);
    final uri = Uri.tryParse(id);
    if (uri == null ||
        uri.host != 'com.android.externalstorage.documents' ||
        uri.pathSegments.isEmpty) {
      return id;
    }
    return _path(uri.pathSegments.last);
  }

  static List<String> parse(
    List<int> bytes,
    String source,
    List<LocalTrack> tracks,
  ) => decode(bytes, source, tracks).ids;
  static ({String? name, List<String> ids}) decode(
    List<int> bytes,
    String source,
    List<LocalTrack> tracks,
  ) {
    String data;
    try {
      data = utf8.decode(bytes);
    } on FormatException {
      if (!source.toLowerCase().endsWith('.m3u')) rethrow;
      data = latin1.decode(bytes);
    }
    if (data.contains('\x00')) throw const FormatException();
    final path = _path(source);
    final base = path.substring(0, path.lastIndexOf('/') + 1);
    final exact = <String, String>{};
    final suffix = <String, String?>{};
    for (final track in tracks) {
      final ref = reference(track.id);
      exact[track.uri.toString()] = track.id;
      exact[track.id] = track.id;
      exact[ref] = track.id;
      final parts = ref.split('/');
      for (int i = parts.length - 1; i >= 0 && i >= parts.length - 6; i--) {
        final key = parts.skip(i).join('/');
        suffix[key] = suffix.containsKey(key) ? null : track.id;
      }
    }
    final ids = <String>[];
    String? name;
    for (final raw in const LineSplitter().convert(data)) {
      if (raw.startsWith('#PLAYLIST:') && ids.isEmpty) {
        final title = raw.substring(10).trim();
        if (title.isNotEmpty) name ??= title;
      }
      if (raw.trim().isEmpty || raw.startsWith('#')) continue;
      final relative =
          !raw.startsWith('/') && !raw.contains(':') && !raw.startsWith('\\');
      final normalized = _path(raw);
      final id =
          exact[raw] ??
          (relative
              ? exact[_path(base + raw)] ??
                    (base.isEmpty ? suffix[normalized] : null)
              : exact[normalized]);
      ids.add(id ?? 'missing:$raw');
    }
    return (name: name, ids: ids);
  }

  static String encode(Iterable<String> ids, {String? name}) {
    final out = StringBuffer('#EXTM3U\n');
    if (name != null) {
      if (name.contains(RegExp(r'[\r\n]'))) throw const FormatException();
      out.writeln('#PLAYLIST:$name');
    }
    for (final id in ids) {
      final path = reference(id);
      if (path.contains(RegExp(r'[\r\n]'))) throw const FormatException();
      out.writeln(path);
    }
    return out.toString();
  }
}
