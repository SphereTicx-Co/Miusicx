import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

import '../../playback/presentation/playback_cover.dart';
import '../../playlists/presentation/playlist_cover.dart';
import '../data/artist_portraits.dart';
import '../data/library_artwork.dart';
import '../domain/library_catalog.dart';

class ArtistCover extends StatefulWidget {
  const ArtistCover({
    super.key,
    required this.artist,
    this.size = 46,
    required this.artwork,
  });

  final LibraryArtist artist;
  final LibraryArtwork artwork;
  final double size;
  String get name => artist.name;

  @override
  State<ArtistCover> createState() => _ArtistCoverState();
}

class _ArtistCoverState extends State<ArtistCover> {
  static const _portraits = ArtistPortraits();
  Future<List<Uint8List>>? _local;
  Timer? _dwell;
  ArtistPortrait? _portrait;
  late String _name;

  @override
  void initState() {
    super.initState();
    _request();
  }

  @override
  void didUpdateWidget(ArtistCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.artist != oldWidget.artist ||
        widget.artwork != oldWidget.artwork) {
      _request();
    }
  }

  void _request() {
    _dwell?.cancel();
    final name = _name = widget.name;
    _portrait = _portraits.cached(name);
    if (_portrait != null) return;
    _local = widget.artwork.artist(name, widget.artist.songs);
    _dwell = Timer(const Duration(milliseconds: 350), () async {
      try {
        final portrait = await _portraits.portrait(
          name,
          visible: () =>
              mounted &&
              _name == name &&
              (ModalRoute.of(context)?.isCurrent ?? true),
        );
        if (mounted && _name == name && portrait != null) {
          setState(() => _portrait = portrait);
        }
      } on Exception {
        // Keep the default artwork if the Android channel is unavailable.
      }
    });
  }

  @override
  void dispose() {
    _dwell?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final portrait = _portrait;
    final size = widget.size;
    if (portrait == null) {
      return PlaylistCover(
        key: ValueKey(widget.name),
        artwork: _local!,
        size: size,
        radius: size / 2,
      );
    }
    return SizedBox.square(
      dimension: size,
      child: IconButton(
        tooltip: 'Créditos de la imagen de ${widget.name}',
        onPressed: () => showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(widget.name),
            content: SingleChildScrollView(
              child: SelectableText(
                [
                  if (portrait.credit.isNotEmpty) portrait.credit,
                  '${portrait.license} · Miniatura recortada',
                  portrait.source,
                ].join('\n\n'),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Cerrar'),
              ),
            ],
          ),
        ),
        padding: EdgeInsets.zero,
        icon: PlaybackCover(
          bytes: portrait.bytes,
          size: size,
          radius: size / 2,
          decodeToSize: true,
        ),
      ),
    );
  }
}
