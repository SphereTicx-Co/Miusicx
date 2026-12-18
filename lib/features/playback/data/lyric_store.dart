import 'dart:convert';

import 'package:flutter/services.dart';

import '../domain/lyrics.dart';

class LyricStore {
  LyricStore(this.uri);
  final String uri;
  static const _files = MethodChannel('com.sphereticx.miusicx/song');
  static const _picker = MethodChannel('com.sphereticx.miusicx/playlists');
  final sources = <String, String>{};
  String? selected, draft;
  int delay = 0;
  LyricStyle style = defaultLyrics;
  static bool original(String? key) =>
      key == 'Archivo LRC' || (key?.startsWith('Incrustada') ?? false);

  Future<void> setStyle(LyricStyle next) async {
    await _files.invokeMethod<void>('lyricStyle', {
      'uri': uri,
      'style': jsonEncode({
        'size': next.size,
        'bold': next.bold,
        'center': next.center,
      }),
    });
    style = next;
  }

  Future<void> _pending = Future.value();

  Future<void> update(void Function(LyricStore) edit) {
    final write = _pending.then((_) => _commit(edit));
    // The caller receives the original error. Later edits use the last good state.
    _pending = write.then<void>((_) {}, onError: (Object _) {});
    return write;
  }

  Future<void> _commit(void Function(LyricStore) edit) async {
    final next = LyricStore(uri)
      ..sources.addAll(sources)
      ..selected = selected
      ..draft = draft
      ..delay = delay;
    edit(next);
    await next.save();
    sources
      ..clear()
      ..addAll(next.sources);
    selected = next.selected;
    draft = next.draft;
    delay = next.delay;
  }

  Future<void> apply(String key, {String? value, bool clearDraft = false}) =>
      update((next) {
        if (value != null) next.sources[key] = value;
        next.selected = key;
        if (clearDraft) next.draft = null;
      });

  String get text => sources[selected] ?? '';
  Future<void> load() async {
    final raw = await _files.invokeMethod<String>('lyrics', {'uri': uri});
    final data = jsonDecode(raw ?? '{}') as Map;
    if (data['style'] case final String rawStyle) {
      final options = jsonDecode(rawStyle);
      if (options case {
        'size': final int size,
        'bold': final bool bold,
        'center': final bool center,
      }) {
        style = (size: size.clamp(16, 36), bold: bold, center: center);
      }
    }
    bool changed = false;
    for (final group in ['sources', 'local']) {
      final values = data[group] as Map<String, dynamic>?;
      if (values == null) continue;
      for (final e in values.entries) {
        final value = e.value;
        if (value is! String) continue;
        try {
          if (parseLyrics(value).isNotEmpty) {
            if (group == 'local' && sources[e.key] != value) changed = true;
            sources[e.key] = value;
          }
        } on FormatException {
          continue;
        }
      }
    }
    delay = data['delay'] as int? ?? 0;
    draft = data['draft'] as String?;
    if (draft != null) {
      try {
        parseLyrics(draft!);
      } on FormatException {
        draft = null;
      }
    }
    selected = sources.containsKey(data['selected'])
        ? data['selected'] as String?
        : sources.keys.firstOrNull;
    if (changed) await save();
  }

  Future<void> save() => _files.invokeMethod<void>('saveLyrics', {
    'uri': uri,
    'data': jsonEncode({
      'sources': sources,
      'selected': selected,
      'draft': draft,
      'delay': delay,
    }),
  });
  static Future<String?> pick() async {
    final text = await _picker.invokeMethod<String>(
      'importLyrics',
      <String, String>{},
    );
    if (text != null &&
        (text.contains('\u0000') || parseLyrics(text).isEmpty)) {
      throw const FormatException();
    }
    return text;
  }

  static Future<bool> export(
    String text,
    String title, {
    bool plain = false,
    int delay = 0,
  }) async {
    final lines = parseLyrics(text);
    if (lines.isEmpty) throw const FormatException();
    return await _picker.invokeMethod<bool>('export', {
          'text': plain ? plainLyrics(text) : serializeLyrics(lines, delay),
          'name':
              '${title.replaceAll(RegExp(r"[^\wÀ-ÿ -]"), "_")}.${plain ? 'txt' : 'lrc'}',
        }) ??
        false;
  }
}
