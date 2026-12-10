class LocalTrack {
  const LocalTrack({
    required this.id,
    required this.uri,
    required this.title,
    required this.artist,
    required this.album,
    required this.duration,
    this.albumArtist,
    this.trackNumber,
    this.discNumber,
    this.year,
    this.modified,
    this.size,
  });

  final String id;
  final Uri uri;
  final String? title;
  final String? artist;
  final String? album;
  final Duration? duration;
  final String? albumArtist;
  final int? trackNumber;
  final int? discNumber;
  final int? year;
  final int? modified;
  final int? size;
}
