import 'dart:typed_data';

enum PlaybackStatus {
  idle,
  loading,
  playing,
  paused,
  stopped,
  completed,
  error,
}

enum PlaybackRepeat { off, one, all }

class PlaybackState {
  const PlaybackState({
    this.status = PlaybackStatus.idle,
    this.title,
    this.artist,
    this.album,
    this.year,
    this.favorite = false,
    this.activityRevision = 0,
    this.queueRevision = 0,
    this.trackUri,
    this.artworkPending = false,
    this.artworkAvailable = false,
    this.originalArtworkAvailable = false,
    this.hasTrack = false,
    this.index = -1,
    this.count = 0,
    this.canPrevious = false,
    this.canNext = false,
    this.repeat = PlaybackRepeat.off,
    this.shuffled = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.awaitingFocus = false,
    this.error,
  });

  final PlaybackStatus status;
  final String? title;
  final String? artist;
  final String? album;
  final int? year;
  final bool favorite;
  final int activityRevision;
  final int queueRevision;
  final String? trackUri;
  final bool artworkPending;
  final bool artworkAvailable;
  final bool originalArtworkAvailable;
  final bool hasTrack;
  final int index;
  final int count;
  final bool canPrevious;
  final bool canNext;
  final PlaybackRepeat repeat;
  final bool shuffled;
  final Duration position;
  final Duration duration;
  final bool awaitingFocus;
  final String? error;

  bool get playing => status == PlaybackStatus.playing;
  bool get canPause => playing || awaitingFocus;
  bool get canSeek =>
      duration > Duration.zero &&
      switch (status) {
        PlaybackStatus.playing ||
        PlaybackStatus.paused ||
        PlaybackStatus.completed => true,
        _ => false,
      };
}

class PlaybackArtwork {
  const PlaybackArtwork(this.bytes, this.colors);

  final Uint8List bytes;
  final List<int> colors;
}

typedef PlaybackQueue = ({int revision, List<PlaybackQueueItem> entries});

class PlaybackQueueItem {
  const PlaybackQueueItem(this.title, this.artist, {this.uri});

  final String? title;
  final String? artist;
  final Uri? uri;
}
