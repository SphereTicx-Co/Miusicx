class LocalPlaylist {
  const LocalPlaylist({
    required this.id,
    required this.name,
    this.trackIds = const [],
  });

  final int id;
  final String name;
  final List<String> trackIds;
}
