import '../../library/domain/alphabet.dart';

typedef LookupRows = List<Map<String, String>>;
typedef SearchProvider = Future<LookupRows> Function(MusicQuery query);

enum SearchKind { metadata, artwork, lyrics, commons }

String musicKey(String text) =>
    alphabetKey(text.replaceAll(RegExp(r'[\u0300-\u036f]'), ''))
        .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), ' ')
        .trim();
final _variants = RegExp(
  r'\b(live|en vivo|remix|remaster(?:ed|izado)?|deluxe|acoustic|instrumental|karaoke|radio edit)\b',
);
String edition(String text) => _variants
    .allMatches(musicKey(text))
    .map(
      (m) => m[0]!
          .replaceFirst(RegExp('^remaster.*'), 'remaster')
          .replaceFirst('en vivo', 'live'),
    )
    .toSet()
    .join(' ');
String publicTerm(String s) {
  final v = s.trim();
  if (RegExp(r'(^|\s)/|/[^ ]+/|\\|://|@|[\x00-\x1f]').hasMatch(v)) {
    throw const FormatException('Usa términos sin rutas ni datos personales.');
  }
  return v;
}

final _editionSuffix = RegExp(
  r'\s*(?:[\[(]\s*|[-–—:]\s*|\s+)(?:(?:\d{4}\s+)?(?:itunes\s+exclusive|deluxe(?:\s+(?:edition|version))?|remaster(?:ed|izado)?(?:\s+(?:version|edition))?)(?:\s+\d{4})?)(?:\s*[\])])?\s*$',
  caseSensitive: false,
);
String searchTerm(String value) {
  var term = value.trim().replaceAll(RegExp(r'\s+'), ' ');
  while (term.isNotEmpty) {
    final base = term.replaceFirst(_editionSuffix, '').trim();
    if (base.isEmpty || base == term) break;
    term = base;
  }
  return term;
}

typedef MusicTerms = ({String title, String artist, String album});

bool squareCover(String? size) {
  final parts = size?.split(' × ');
  if (parts == null || parts.length != 2) return false;
  final w = int.tryParse(parts.first) ?? 0, h = int.tryParse(parts.last) ?? 0;
  return w >= 200 && h >= 200 && (w - h).abs() <= 0.08 * h;
}

class MusicQuery {
  const MusicQuery(
    this.kind,
    this.text, {
    this.title = '',
    this.artist = '',
    this.album = '',
    this.seconds = 0,
    this.isrc = '',
    this.mbid = '',
  });
  final SearchKind kind;
  final String text, title, artist, album, isrc, mbid;
  final int seconds;
  void validate() {
    for (final s in [title, artist, album, text]) {
      publicTerm(s);
    }
  }

  Iterable<MusicTerms> get attempts sync* {
    final t = searchTerm(
      title.isEmpty && album.isEmpty && artist.isEmpty ? text : title,
    );
    final a = artist.trim().replaceAll(RegExp(r'\s+'), ' ');
    final b = searchTerm(album);
    final tried = <MusicTerms>{};
    for (final fields in [
      (title: t, artist: a, album: b),
      if (t.isNotEmpty) (title: t, artist: a, album: ''),
      if (kind == SearchKind.artwork && b.isNotEmpty)
        (title: '', artist: a, album: b),
      (
        title: musicKey(t),
        artist: musicKey(a),
        album: t.isEmpty ? musicKey(b) : '',
      ),
    ]) {
      if ((fields.title + fields.artist + fields.album).isNotEmpty &&
          tried.add(fields)) {
        yield fields;
      }
    }
  }

  Iterable<Uri> get recordings sync* {
    String quote(String value) =>
        '"${value.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';
    final art = kind == SearchKind.artwork;
    if (art && album.trim().isNotEmpty) {
      yield Uri.https('musicbrainz.org', '/ws/2/release', {
        'query': [
          'release:${quote(searchTerm(album))}',
          if (artist.isNotEmpty) 'artist:${quote(artist)}',
          'status:official',
        ].join(' AND '),
        'fmt': 'json',
        'limit': '16',
      });
    }
    final clauses = <String>{};
    if (RegExp(r'^[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}$')
        .hasMatch(mbid)) {
      clauses.add('rid:$mbid');
    }
    if (RegExp(r'^[A-Z]{2}[A-Z0-9]{3}[0-9]{7}$').hasMatch(isrc)) {
      clauses.add('isrc:$isrc');
    }
    for (final t in attempts) {
      if (art && (t.album.isNotEmpty || t.title.isEmpty)) continue;
      final clause = [
        if (t.title.isNotEmpty) 'recording:${quote(t.title)}',
        if (t.artist.isNotEmpty) 'artist:${quote(t.artist)}',
        if (t.album.isNotEmpty) 'release:${quote(t.album)}',
      ].join(' AND ');
      if (seconds > 3 && t.title.isNotEmpty && t == attempts.first) {
        clauses.add(
          '$clause AND dur:[${(seconds - 3) * 1000} TO ${(seconds + 3) * 1000}]',
        );
      }
      clauses.add(clause);
    }
    for (final value in clauses) {
      yield Uri.https('musicbrainz.org', '/ws/2/recording', {
        'query': value,
        'fmt': 'json',
        'limit': '16',
      });
    }
  }

  bool plausible(Map<String, String> row) {
    final wanted = musicKey(searchTerm(title));
    final actual = musicKey(searchTerm(row['title'] ?? ''));
    if (kind == SearchKind.commons) return true;
    final albumMatch =
        album.isNotEmpty &&
        musicKey(searchTerm(album)) ==
            musicKey(searchTerm(row['album'] ?? row['title'] ?? ''));
    if (kind == SearchKind.artwork &&
        album.isNotEmpty &&
        !albumMatch &&
        wanted.isEmpty) {
      return false;
    }
    if (wanted.isNotEmpty &&
        actual != wanted &&
        !(kind == SearchKind.artwork && albumMatch)) {
      return false;
    }
    if (artist.isNotEmpty && row['artist'] != null) {
      final band = musicKey(row['artist']!);
      final hint = musicKey(artist);
      if (band != hint &&
          !band.startsWith('$hint feat ') &&
          !band.startsWith('$hint ft ')) {
        return false;
      }
    }
    if (kind == SearchKind.lyrics) {
      if (edition(searchTerm(title)) !=
          edition(searchTerm(row['title'] ?? ''))) {
        return false;
      }
      final length = int.tryParse(row['seconds'] ?? '');
      if (seconds > 0 &&
          length != null &&
          length > 0 &&
          (length - seconds).abs() > 10) {
        return false;
      }
    }
    return true;
  }

  int score(Map<String, String> r) {
    final song = r['title'] ?? '';
    final band = r['artist'] ?? '';
    final disc = r['album'] ?? '';
    final words = musicKey('$song $band $disc').split(' ').toSet();
    final wanted = musicKey(text).split(' ').toSet();
    int exact(String a, String b, int points) =>
        a.isNotEmpty && musicKey(a) == musicKey(b) ? points : 0;
    var n =
        (wanted.intersection(words).length * 32 ~/ wanted.length) +
        exact(title, song, 32) +
        exact(artist, band, 22) +
        exact(searchTerm(album), searchTerm(disc), 12);
    if (kind == SearchKind.artwork &&
        album.isNotEmpty &&
        musicKey(searchTerm(album)) == musicKey(searchTerm(disc))) {
      n += 230;
      n += exact(album, disc, 24);
    }
    if (kind == SearchKind.artwork && r['release'] != null) {
      n += exact(artist, band, 48) + exact(title, song, 24);
      final types = r['secondaryTypes']?.split('|') ?? const <String>[];
      if (r['edition'] == 'Album' && types.isEmpty) n += 20;
      if (types.contains('Compilation')) n -= 15;
      if (types.contains('Live') &&
          !RegExp(r'\b(live|en vivo)\b').hasMatch(musicKey(text))) {
        n -= 25;
      }
    }
    if (edition(title.isEmpty ? text : title) != edition(song)) n -= 35;
    if (album.isNotEmpty && edition(album) != edition(disc)) n -= 10;
    final duration = int.tryParse(r['seconds'] ?? '');
    if (seconds > 0 && duration != null) {
      final diff = (seconds - duration).abs();
      n += diff <= 2
          ? 18
          : diff <= 6
          ? 4
          : -24;
    }
    if (r['synced'] == 'true') n += 6;
    if (mbid.isNotEmpty && mbid == r['mbid']) n += 150;
    if (isrc.isNotEmpty && isrc == r['isrc']) n += 100;
    return n;
  }

  LookupRows rank(LookupRows rows) {
    final scored = [for (final (i, r) in rows.indexed) (score(r), i, r)];
    scored.sort(
      (a, b) => a.$1 == b.$1 ? a.$2.compareTo(b.$2) : b.$1.compareTo(a.$1),
    );
    final seen = <Object>{};
    final out = <Map<String, String>>[];
    for (final (points, _, r) in scored) {
      final Object key = switch (kind) {
        SearchKind.artwork ||
        SearchKind.commons => r['image'] ?? r['source'] ?? r,
        SearchKind.lyrics => (
          musicKey(r['title'] ?? ''),
          musicKey(r['artist'] ?? ''),
          r['seconds'],
          r['lyrics'],
        ),
        _ => (
          r['mbid'] ?? r['source'] ?? musicKey(r['title'] ?? ''),
          musicKey(r['artist'] ?? ''),
          r['release'],
          musicKey(r['album'] ?? ''),
          r['year'],
          r['trackNumber'],
          r['discNumber'],
        ),
      };
      if (seen.add(key)) {
        out.add({
          ...r,
          if (kind == SearchKind.artwork) 'score': '$points',
          'match': points >= 78
              ? 'Alta coincidencia'
              : points >= 42
              ? 'Posible coincidencia'
              : 'Revisar',
        });
      }
    }
    return out;
  }
}
