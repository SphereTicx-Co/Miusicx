import 'dart:convert';

typedef Verse = ({int? ms, String text});
final _time = RegExp(r'\[(\d{1,5}):([0-5]\d)(?:[.:](\d{1,3}))?\]\s*');
final _meta = RegExp(
  r'^\[(ar|al|ti|by|length|re|ve|au|offset):.*\]$',
  caseSensitive: false,
);
final _offset = RegExp(
  r'^\[offset:\s*([+-]?\d{1,7})\s*\]$',
  caseSensitive: false,
);

String timestamp(int ms) {
  String two(int n) => n.toString().padLeft(2, '0');
  ms = ms.clamp(0, 5999999999);
  return '[${two(ms ~/ 60000)}:${two(ms ~/ 1000 % 60)}.${(ms % 1000).toString().padLeft(3, '0')}]';
}

String stripTime(String line) {
  var i = 0;
  while (true) {
    final match = _time.matchAsPrefix(line, i);
    if (match == null) break;
    i = match.end;
  }
  line = line.substring(i);
  return line;
}

List<Verse> parseLyrics(String raw, {bool keepBlanks = false}) {
  if (raw.length > 1048576) {
    throw const FormatException('Letra demasiado extensa');
  }
  final input = raw.replaceFirst('\uFEFF', '');
  final trailing =
      input.isEmpty || input.endsWith('\n') || input.endsWith('\r');
  // LineSplitter omits the final empty line, which the editor preserves.
  final lines = LineSplitter.split(input)
      .followedBy(trailing ? const [''] : const []);
  var count = 0;
  var rows = 0;
  int offset = 0;
  final verses = <Verse>[];
  var expanded = 0;
  for (var line in lines) {
    if (++count > 10000) {
      throw const FormatException('Letra demasiado extensa');
    }
    line = line.trim();
    final tag = _offset.firstMatch(line);
    if (tag != null) offset = int.parse(tag[1]!);
    if (line.isEmpty) {
      // Reserve the same space for blank lines when opening in the editor.
      if (++rows > 10000) throw const FormatException();
      if (keepBlanks) verses.add((ms: null, text: ''));
      continue;
    }
    if (_meta.hasMatch(line)) continue;
    final marks = <int>[];
    int start = 0;
    while (true) {
      final match = _time.matchAsPrefix(line, start);
      if (match == null) break;
      marks.add(
        int.parse(match[1]!) * 60000 +
            int.parse(match[2]!) * 1000 +
            int.parse((match[3] ?? '').padRight(3, '0')),
      );
      start = match.end;
      if (marks.length > 128) throw const FormatException();
    }
    final text = line.substring(start);
    expanded += text.length * (marks.length + 1);
    rows += marks.isEmpty ? 1 : marks.length;
    if (expanded > 2097152 || rows > 10000) {
      throw const FormatException();
    }
    if (marks.isEmpty) verses.add((ms: null, text: text));
    for (final ms in marks) {
      verses.add((ms: ms, text: text));
    }
  }
  // LRC positive offsets advance the display.
  final result = offset == 0
      ? verses
      : <Verse>[
          for (final v in verses)
            (
              ms: v.ms == null ? null : (v.ms! - offset).clamp(0, 5999999999),
              text: v.text,
            ),
        ];
  if (!keepBlanks && result.every((v) => v.ms != null)) {
    result.sort((a, b) => a.ms!.compareTo(b.ms!));
  }
  return result;
}

String serializeLyrics(List<Verse> lines, [int delta = 0]) => lines
    .map((v) => (v.ms == null ? '' : timestamp(v.ms! + delta)) + v.text)
    .join('\n');

class Timeline {
  Timeline(this.lines) {
    for (final (index, v) in lines.indexed) {
      if (v.ms != null) indices.add(index);
    }
    indices.sort((a, b) {
      final order = lines[a].ms!.compareTo(lines[b].ms!);
      return order == 0 ? a.compareTo(b) : order;
    });
  }
  final List<Verse> lines;
  final indices = <int>[];
  int active(int time) {
    int lo = 0, hi = indices.length;
    while (lo < hi) {
      final mid = (lo + hi) ~/ 2;
      if (lines[indices[mid]].ms! <= time) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo == 0 ? -1 : indices[lo - 1];
  }
}

String plainLyrics(String raw) {
  final lines = parseLyrics(raw, keepBlanks: true);
  if (lines.where((v) => v.text.isNotEmpty).every((v) => v.ms != null)) {
    return parseLyrics(raw).map((v) => v.text).join('\n').trim();
  }
  return lines.map((v) => v.text).join('\n').trim();
}

typedef LyricStyle = ({int size, bool bold, bool center});
const defaultLyrics = (size: 24, bold: true, center: false);
