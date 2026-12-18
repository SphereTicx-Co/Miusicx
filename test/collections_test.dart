import 'dart:convert';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:miusicx/features/playlists/presentation/playlist_controller.dart';

import 'package:miusicx/features/playlists/domain/m3u.dart';
import 'package:miusicx/features/playlists/domain/local_playlist.dart';
import 'package:miusicx/features/library/domain/library_activity.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miusicx/features/library/domain/library_catalog.dart';
import 'package:miusicx/features/library/domain/local_track.dart';

void main() {
  final id = Uri(
    scheme: 'content',
    host: 'com.android.externalstorage.documents',
    pathSegments: ['document', 'primary:Música/🎶 #1.flac'],
  ).toString();
  final track = LocalTrack(
    id: id,
    uri: Uri.parse(id),
    title: 'A',
    artist: null,
    album: null,
    duration: null,
  );
  test('M3U8 rutas, BOM, faltantes y repeticiones', () {
    final data = utf8.encode(
      '\ufeff#EXTM3U\r\n../Música/🎶 #1.flac\nno.mp3\n/storage/emulated/0/Música/🎶 #1.flac\n',
    );
    final parsed = M3u.parse(data, 'primary:Listas/a.m3u8', [track]);
    expect(parsed, [id, 'missing:no.mp3', id]);
    expect(
      M3u.parse(utf8.encode(M3u.encode(parsed)), 'primary:Listas/a.m3u', [
        track,
      ]),
      parsed,
    );
  });
  test('M3U conserva el título original aunque cambie el documento', () {
    const title = 'Música: Ñ / #1 🎵';
    final decoded = M3u.decode(
      utf8.encode(M3u.encode([id], name: title)),
      '123.m3u8',
      [track],
    );
    expect(decoded.name, title);
    expect(decoded.ids, [id]);
    expect(() => M3u.encode([id], name: 'A\nB'), throwsFormatException);
  });
  testWidgets(
    'El orden cambia antes de guardar y se revierte en caso de error',
    (tester) async {
      final gate = Completer<void>();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.sphereticx.miusicx/playlists'),
        (call) async {
          if (call.method == 'read') {
            return '[{"id":1,"name":"Lista","tracks":["a","b","a"]}]';
          }
          await gate.future;
          throw PlatformException(code: 'write');
        },
      );
      final lists = PlaylistController();
      addTearDown(lists.dispose);
      await lists.load();
      final saved = lists.reorder(1, 0, 1);
      expect(lists.find(1)!.trackIds, ['b', 'a', 'a']);
      gate.complete();
      expect(await saved, isFalse);
      expect(lists.find(1)!.trackIds, ['a', 'b', 'a']);
    },
  );
  test('Reglas combinadas según UTC', () {
    final now = DateTime.utc(2026, 12, 13);
    final data = LibraryActivity(
      tracks: {
        id: (
          added: null,
          played: now.subtract(const Duration(days: 8)).millisecondsSinceEpoch,
          plays: 6,
        ),
      },
      favorites: {id},
    );
    expect(
      const SmartRule(
        minimum: 5,
        days: 30,
        favorites: true,
      ).resolve([track], data, now),
      [id],
    );
    expect(const SmartRule(days: 7).resolve([track], data, now), isEmpty);
    expect(
      const SmartRule(never: true)
          .resolve([track], const LibraryActivity(), now),
      [id],
    );
  });

  for (final n in [1000, 5000, 10000]) {
    test('Coincidencias en $n pistas', () {
      final tracks = List.generate(
        n,
        (i) => LocalTrack(
          id: '$i',
          uri: Uri.parse('file:///$i'),
          title: '🎵 $i',
          artist: 'Á',
          album: null,
          duration: const Duration(seconds: 17),
          size: i == 1 ? 42 : i + 42,
        ),
      );
      expect(LibraryCatalog(tracks).duplicates, tracks.take(2).toList());
    });
  }
}
