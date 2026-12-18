import 'local_track.dart';

class LibraryActivity {
  const LibraryActivity({
    this.listened = const {},
    this.tracks = const {},
    this.favorites = const {},
  });

  final Map<String, ({int? added, int? played, int plays})> tracks;
  final Map<String, int> listened;
  final Set<String> favorites;

  List<LocalTrack> recentlyPlayed(List<LocalTrack> available) =>
      _ordered(available, (entry) => entry.played ?? 0);

  List<LocalTrack> mostPlayed(List<LocalTrack> available) =>
      _ordered(available, (entry) => entry.plays);

  List<LocalTrack> recentlyAdded(List<LocalTrack> available) =>
      _ordered(available, (entry) => entry.added ?? 0);

  List<LocalTrack> _ordered(
    List<LocalTrack> available,
    int Function(({int? added, int? played, int plays})) rank,
  ) {
    final ranked =
        [
          for (final (index, track) in available.indexed)
            if (tracks[track.id] case final entry?)
              if (rank(entry) > 0)
                (rank: rank(entry), index: index, track: track),
        ]..sort((a, b) {
          final difference = b.rank.compareTo(a.rank);
          return difference == 0 ? a.index.compareTo(b.index) : difference;
        });
    return [for (final entry in ranked) entry.track];
  }
}
