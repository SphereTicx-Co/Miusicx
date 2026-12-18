import '../../library/domain/library_activity.dart';
import '../../library/domain/local_track.dart';

class LocalPlaylist {
  const LocalPlaylist({
    required this.id,
    required this.name,
    this.favorite = false,
    this.rule,
    this.trackIds = const [],
  });

  final bool favorite;
  final SmartRule? rule;
  LocalPlaylist copy({
    String? name,
    bool? favorite,
    List<String>? ids,
    SmartRule? rule,
  }) => LocalPlaylist(
    id: id,
    name: name ?? this.name,
    favorite: favorite ?? this.favorite,
    trackIds: ids ?? trackIds,
    rule: rule ?? this.rule,
  );
  final int id;
  final String name;
  final List<String> trackIds;
}

class SmartRule {
  const SmartRule({
    this.minimum = 0,
    this.days = 0,
    this.favorites = false,
    this.never = false,
  });
  final int minimum, days;
  final bool favorites, never;
  factory SmartRule.from(Map<String, Object?> map) => SmartRule(
    minimum: map['minimum'] as int,
    days: map['days'] as int,
    favorites: map['favorites'] as bool,
    never: map['never'] as bool,
  );
  Map<String, Object> toJson() => {
    'minimum': minimum,
    'days': days,
    'favorites': favorites,
    'never': never,
  };

  List<String> resolve(
    List<LocalTrack> tracks,
    LibraryActivity activity,
    DateTime now,
  ) {
    final cutoff = now
        .toUtc()
        .subtract(Duration(days: days))
        .millisecondsSinceEpoch;
    return tracks
        .where((track) {
          final row = activity.tracks[track.id];
          if (favorites && !activity.favorites.contains(track.id)) return false;
          if (never) return (row?.plays ?? 0) == 0;
          return (row?.plays ?? 0) >= minimum &&
              (days == 0 || (row?.played ?? 0) >= cutoff);
        })
        .map((t) => t.id)
        .toList();
  }
}
