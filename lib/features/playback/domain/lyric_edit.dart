import 'lyrics.dart';

class LyricEdit {
  LyricEdit(this.lines, this.index);

  factory LyricEdit.open(String raw) {
    final lines = parseLyrics(raw, keepBlanks: true);
    if (lines.isEmpty) lines.add((ms: null, text: ''));
    return LyricEdit(lines, 0);
  }
  final List<Verse> lines;
  final int index;
  String get text => lines.map((v) => v.text).join('\n');
  String get raw => serializeLyrics(lines);

  late final rows = [
    for (int i = 0; i < lines.length; i++)
      if (usable(i)) i,
  ];
  late final timeline = Timeline(lines);
  bool get timed => timeline.indices.isNotEmpty;
  int previous(int from) {
    for (int i = from - 1; i >= 0; i--) {
      if (usable(i)) return i;
    }
    return -1;
  }

  String? bounds(int ms, int duration, int delay) {
    if (ms < 0 || ms + delay < 0) return 'El tiempo no puede ser negativo.';
    if (ms > 5999999999 ||
        duration > 0 && (ms > duration || ms + delay > duration)) {
      return 'La marca supera la duración de la canción.';
    }
    return null;
  }

  String? checkTime(int i, int ms, int duration, int delay) {
    final error = bounds(ms, duration, delay);
    if (error != null) return error;
    for (int j = i - 1; j >= 0; j--) {
      final before = lines[j].ms;
      if (before == null) continue;
      if (ms < before) {
        return 'El tiempo debe ser posterior a ${timestamp(before)}.';
      }
      break;
    }
    for (int j = i + 1; j < lines.length; j++) {
      final after = lines[j].ms;
      if (after == null) continue;
      if (ms > after) {
        return 'El tiempo debe ser anterior a ${timestamp(after)}.';
      }
      break;
    }
    return null;
  }

  static final _negative = RegExp(r'^\s*\[-\d+:');
  String? issue(int duration, int delay) {
    int previous = -1;
    for (final (n, i) in rows.indexed) {
      final line = lines[i];
      final ms = line.ms;
      final label = 'Verso ${n + 1}';
      if (_negative.hasMatch(line.text)) {
        return '$label · Tiempo negativo.';
      }
      if (ms == null) continue;
      if (ms < previous) return '$label · Marca fuera de orden.';
      final error = bounds(ms, duration, delay);
      if (error != null) return '$label · $error';
      previous = ms;
    }
    return null;
  }

  bool usable(int i) => lines[i].ms != null || lines[i].text.trim().isNotEmpty;

  int next(int from) {
    for (var i = from; i < lines.length; i++) {
      if (usable(i)) return i;
    }
    return lines.length;
  }

  LyricEdit select(int i) => LyricEdit(lines, i);

  // Keep the timestamps of unchanged lines on both sides of a paste or deletion.
  LyricEdit rewrite(String value, int cursor) {
    final parts = value.split('\n');
    int start = 0, tail = 0;
    while (start < parts.length &&
        start < lines.length &&
        parts[start] == lines[start].text) {
      start++;
    }
    while (tail < parts.length - start &&
        tail < lines.length - start &&
        parts[parts.length - 1 - tail] == lines[lines.length - 1 - tail].text) {
      tail++;
    }
    final result = <Verse>[
      ...lines.take(start),
      for (var i = start; i < parts.length - tail; i++)
        (ms: i < lines.length - tail ? lines[i].ms : null, text: parts[i]),
      ...lines.skip(lines.length - tail),
    ];
    return LyricEdit(result, cursor.clamp(0, result.length - 1));
  }

  LyricEdit stamp(int i, int? ms, {bool advance = false}) {
    final copy = List.of(lines);
    copy[i] = (ms: ms, text: lines[i].text);
    return LyricEdit(copy, advance ? next(i + 1) : i);
  }

  LyricEdit shift(int step) => LyricEdit([
    for (final v in lines)
      (ms: v.ms == null ? null : v.ms! + step, text: v.text),
  ], index);

  LyricEdit move(int from, int to) {
    if (to < 0 || to >= lines.length) return this;
    final copy = List.of(lines);
    copy.insert(to, copy.removeAt(from));
    return LyricEdit(copy, to);
  }
}
