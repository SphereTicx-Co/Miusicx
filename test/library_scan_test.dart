import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miusicx/app/miusicx_app.dart';
import 'package:miusicx/features/library/data/android_music_library.dart';
import 'package:miusicx/features/library/data/artist_portraits.dart';
import 'package:miusicx/features/library/data/library_artwork.dart';
import 'package:miusicx/features/library/domain/library_activity.dart';
import 'package:miusicx/features/library/domain/library_catalog.dart';
import 'package:miusicx/features/library/domain/library_scan.dart';
import 'package:miusicx/features/library/domain/local_track.dart';

const _channel = MethodChannel('com.sphereticx.miusicx/music_library');
const _tree = 'content://provider/tree/music';
const _folder = {'uri': _tree, 'name': 'Música', 'status': 'ready'};
const _track = {
  'id': 'content://provider/document/song',
  'uri': 'content://provider/tree/music/document/song',
  'title': 'Canción de prueba',
  'artist': 'Artista de prueba',
  'album': 'Álbum de prueba',
  'durationMs': 64000,
};

void _mock(Future<Object?> Function(MethodCall) handler) {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_channel, handler);
  addTearDown(() => messenger.setMockMethodCallHandler(_channel, null));
}

void _mockSettings() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.sphereticx.miusicx/playback'),
    (call) async => call.method == 'dynamicMode' ? false : null,
  );
  messenger.setMockMethodCallHandler(
    const MethodChannel('com.sphereticx.miusicx/cache'),
    (call) async => call.method == 'stats'
        ? {
            for (final k in [
              'total',
              'covers',
              'portraits',
              'collages',
              'queries',
              'images',
            ])
              k: 0,
            'limit': 100,
            'automatic': true,
          }
        : null,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'portadas de artista por álbum, deduplicación e invalidación selectiva',
    () async {
      var reads = 0;
      _mock((call) async {
        reads++;
        final uri = Uri.parse(call.arguments['uri'] as String);
        return Uint8List.fromList([int.parse(uri.pathSegments.last)]);
      });
      final art = LibraryArtwork();
      List<LocalTrack> tracks(int revision) => [
        for (var i = 0; i < 5; i++)
          LocalTrack(
            id: '$i',
            uri: Uri.parse('content://test/$i'),
            title: null,
            artist: 'B',
            album: 'Disco ${i == 0 ? 1 : i}',
            duration: null,
            modified: i == 3 ? revision : 1,
            size: 20,
          ),
      ];
      final songs = tracks(1);
      art.updateTracks(songs);
      expect(await art.artist('B', songs.take(4).toList()), hasLength(1));
      final results = await Future.wait([
        art.artist('B', songs),
        art.artist('B', songs),
      ]);
      expect(results.first.map((b) => b.first), [0, 2, 3, 4]);
      expect(reads, 4);
      final changed = tracks(2);
      art.updateTracks(changed);
      expect(await art.artist('B', changed), hasLength(4));
      expect(reads, 5);
      expect(await art.playlist(1, changed), hasLength(4));
      expect(await art.playlist(1, changed), hasLength(4));
      expect(reads, 6);
    },
  );

  test(
    'retratos comparte solicitudes y descarta artistas que ya no se ven',
    () async {
      const channel = MethodChannel('com.sphereticx.miusicx/artist_portraits');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final first = Completer<void>();
      final requests = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        requests.add(call.arguments);
        await first.future;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const service = ArtistPortraits();
      var visible = true;
      final jobs = [
        service.portrait('Uno', visible: () => true),
        service.portrait('UNO', visible: () => true),
        service.portrait('Dos', visible: () => visible),
        service.portrait('Tres', visible: () => true),
      ];
      await Future<void>.delayed(Duration.zero);
      expect(requests, ['Uno']);
      visible = false;
      first.complete();
      await Future.wait(jobs);
      expect(requests, ['Uno', 'Tres']);
    },
  );

  test('el catálogo reutiliza agrupaciones y actualiza las colecciones tras una escucha', () {
    final songs = List.generate(
      5000,
      (i) => LocalTrack(
        id: 'id$i',
        uri: Uri.parse('content://provider/document/$i'),
        title: 'Pista $i',
        artist: i.isEven ? ' Artista ' : 'ARTISTA',
        album: null,
        duration: null,
      ),
    );
    final catalog = LibraryCatalog(songs);
    final artists = catalog.artists;
    expect(artists.single.songs, orderedEquals(songs));
    final before = catalog.collections(const LibraryActivity());
    expect(before.popular, isEmpty);
    final updated = LibraryActivity(
      tracks: {songs.last.id: (added: 1000, played: 2000, plays: 1)},
      favorites: {songs.first.id},
    );
    final after = catalog.collections(updated);
    expect(after.recent, [songs.last]);
    expect(after.added, [songs.last]);
    expect(after.popular, [songs.last]);
    expect(after.favorites, [songs.first]);
    expect(catalog.collections(updated).popular, same(after.popular));
    expect(catalog.artists, same(artists));
    final rescanned = LibraryCatalog([songs.first]).collections(updated);
    expect(rescanned.popular, isEmpty);
    expect(rescanned.favorites, [songs.first]);
  });

  testWidgets(
    'la búsqueda local encuentra títulos con tildes desde Biblioteca',
    (tester) async {
      _mock((call) async {
        if (call.method == 'artwork') return null;
        return {
          'folders': [_folder],
          'tracks': [_track],
        };
      });

      await tester.pumpWidget(const MiusicxApp());
      await tester.pumpAndSettle();
      expect(find.text('Escuchadas recientemente'), findsNothing);
      await tester.tap(find.text('Biblioteca'));
      await tester.pumpAndSettle();
      expect(find.text('Carpetas'), findsOneWidget);
      expect(find.text('Artistas'), findsOneWidget);

      await tester.tap(find.byTooltip('Buscar música'));
      await tester.pumpAndSettle();
      expect(find.text('Canción de prueba'), findsOneWidget);
      expect(find.text('Álbum de prueba'), findsOneWidget);
      await tester.tap(find.byTooltip('Opciones de Canción de prueba'));
      await tester.pumpAndSettle();
      expect(find.text('Reproducir desde aquí'), findsOneWidget);
      await tester.tap(find.text('Información'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cerrar'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText), 'cancion prueba');
      await tester.pump(const Duration(milliseconds: 180));
      expect(find.text('Álbum de prueba'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Canción de prueba'), findsOneWidget);
    },
  );

  testWidgets('Inicio mantiene el índice en las canciones y admite arrastre', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    _mock((call) async {
      if (call.method == 'artwork') return null;
      return {
        'folders': [_folder],
        'tracks': [
          for (final letter in ['A', 'B', 'C', 'D'])
            for (var i = 0; i < 12; i++)
              {
                ..._track,
                'id': 'id$letter$i',
                'uri': 'content://provider/document/$letter$i',
                'title': '$letter pista $i',
              },
        ],
      };
    });

    await tester.pumpWidget(const MiusicxApp());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.text('Reproducir')).width, greaterThan(0));
    for (final label in ['Todas', 'Recientes', 'Más escuchadas']) {
      expect(find.text(label), findsNothing);
    }

    final first = find.text('A');
    final last = find.text('D');
    expect(
      tester.getTopLeft(first).dy,
      greaterThan(tester.getBottomLeft(find.text('Todas las canciones')).dy),
    );
    expect(find.text('A–Z'), findsNothing);
    await tester.drag(find.text('A pista 1'), const Offset(0, -1900));
    await tester.pumpAndSettle();
    expect(last.hitTestable(), findsOneWidget);
    expect(find.text('D pista 0').hitTestable(), findsOneWidget);
    expect(find.text('A pista 0').hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Inicio mantiene el índice fijo con recientes', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 542);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    _mock((call) async {
      if (call.method == 'artwork') return null;
      return {
        'folders': [_folder],
        'tracks': [
          for (final letter in 'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split(''))
            for (var i = 0; i < 3; i++)
              {
                ..._track,
                'id': 'id$letter$i',
                'uri': 'content://provider/document/$letter$i',
                'title': '$letter pista $i',
              },
        ],
        'activity': {
          'tracks': {
            'idA1': [100, 200, 1],
          },
        },
      };
    });

    await tester.pumpWidget(const MiusicxApp());
    await tester.pumpAndSettle();
    expect(find.text('Escuchadas recientemente'), findsOneWidget);
    final a = find.text('A');
    expect(a.hitTestable(), findsOneWidget);
    final scroll = Scrollable.of(tester.element(a)).position;
    final offset =
        tester.getTopLeft(a).dy -
        tester.getTopLeft(find.byType(CustomScrollView).first).dy;
    scroll.jumpTo(offset + 18);
    await tester.pump();
    final top = tester.getTopLeft(a).dy;
    scroll.jumpTo(offset + 70);
    await tester.pump();
    expect(tester.getTopLeft(a).dy, top);
    expect(a.hitTestable(), findsOneWidget);
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('Z').hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
  });

  test(
    'lee la actividad, une favoritos por ID y filtra pistas no disponibles',
    () async {
      _mock(
        (_) async => {
          'folders': [_folder],
          'tracks': [_track],
          'activity': {
            'tracks': {
              _track['id']: [1000, 2000, 2],
              'fuera-de-la-biblioteca': [3000, 4000, 5],
            },
            'favorites': [_track['id']],
          },
        },
      );

      final scan = await const AndroidMusicLibrary().scan();
      final track = scan.tracks.single;
      expect(scan.activity.recentlyAdded(scan.tracks), [track]);
      expect(scan.activity.recentlyPlayed(scan.tracks), [track]);
      expect(scan.activity.mostPlayed(scan.tracks), [track]);
      expect(scan.activity.favorites, {track.id});
    },
  );

  test('lee metadatos y conserva un ID distinto de la URI del árbol', () async {
    _mock(
      (_) async => {
        'folders': [_folder],
        'tracks': [_track],
      },
    );

    final result = await const AndroidMusicLibrary().scan();
    final track = result.tracks.single;
    expect(result.folders.single.status, FolderStatus.ready);
    expect(track.id, _track['id']);
    expect(track.uri.toString(), _track['uri']);
    expect(track.title, _track['title']);
    expect(track.artist, _track['artist']);
    expect(track.album, _track['album']);
    expect(track.duration, const Duration(seconds: 64));
  });

  testWidgets(
    'la bienvenida espera la selección y permite cancelar el selector',
    (tester) async {
      final methods = <String>[];
      var selected = false;
      _mock((call) async {
        if (call.method == 'artwork') return null;
        methods.add(call.method);
        if (call.method == 'pickFolder') return selected;
        return {
          'folders': selected ? [_folder] : const <Object?>[],
          'tracks': selected ? [_track] : const <Object?>[],
        };
      });

      await tester.pumpWidget(const MiusicxApp());
      await tester.pumpAndSettle();
      expect(find.text('Bienvenido a Miusicx'), findsOneWidget);
      expect(methods, ['scan']);

      await tester.tap(find.text('Seleccionar carpeta'));
      await tester.pumpAndSettle();
      expect(find.text('Bienvenido a Miusicx'), findsOneWidget);
      expect(methods, ['scan', 'pickFolder']);

      selected = true;
      await tester.tap(find.text('Seleccionar carpeta'));
      await tester.pumpAndSettle();
      expect(methods, ['scan', 'pickFolder', 'pickFolder', 'scan']);
      expect(find.text('Canción de prueba'), findsOneWidget);
      expect(find.text('Artista de prueba'), findsOneWidget);
      expect(find.text('1:04'), findsOneWidget);
    },
  );

  testWidgets('Ajustes reescanea las carpetas y elimina solo la selección', (
    tester,
  ) async {
    var hasFolder = true;
    var scans = 0;
    _mock((call) async {
      if (call.method == 'removeFolder') {
        expect(call.arguments, {'uri': _tree});
        hasFolder = false;
        return null;
      }
      expect(call.method, 'scan');
      scans++;
      return {
        'folders': hasFolder ? [_folder] : const <Object?>[],
        'tracks': hasFolder ? [_track] : const <Object?>[],
      };
    });

    await tester.pumpWidget(const MiusicxApp());
    await tester.pumpAndSettle();
    expect(find.text('Canción de prueba'), findsOneWidget);
    _mockSettings();
    await tester.tap(find.byTooltip('Ajustes'));
    await tester.pumpAndSettle();
    expect(find.text('Carpetas musicales'), findsOneWidget);

    await tester.tap(find.text('Volver a escanear'));
    await tester.pumpAndSettle();
    expect(scans, 2);

    await tester.tap(find.byTooltip('Quitar Música'));
    await tester.pumpAndSettle();
    expect(scans, 3);
    expect(find.text('Aún no has añadido carpetas.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Bienvenido a Miusicx'), findsOneWidget);
    expect(find.text('Canción de prueba'), findsNothing);
  });

  testWidgets('distingue una carpeta sin acceso de una biblioteca vacía', (
    tester,
  ) async {
    var status = 'unavailable';
    _mock(
      (_) async => {
        'folders': [
          {..._folder, 'status': status},
        ],
        'tracks': const <Object?>[],
      },
    );

    await tester.pumpWidget(const MiusicxApp());
    await tester.pumpAndSettle();
    expect(
      find.text('Revisa el acceso a tus carpetas en Ajustes.'),
      findsOneWidget,
    );
    _mockSettings();
    await tester.tap(find.byTooltip('Ajustes'));
    await tester.pumpAndSettle();
    expect(
      find.text('Sin acceso. Vuelve a añadir la carpeta.'),
      findsOneWidget,
    );

    status = 'ready';
    await tester.tap(find.text('Volver a escanear'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      find.text('No se encontraron canciones en las carpetas seleccionadas.'),
      findsOneWidget,
    );
  });

  testWidgets(
    'permite reintentar un error y bloquea acciones durante la consulta',
    (tester) async {
      final pending = Completer<Object?>();
      var scans = 0;
      _mock((_) {
        if (++scans == 1) {
          return Future.error(PlatformException(code: 'scan_failed'));
        }
        return pending.future;
      });

      await tester.pumpWidget(const MiusicxApp());
      await tester.pumpAndSettle();
      expect(find.text('No se pudieron leer las carpetas.'), findsOneWidget);

      await tester.tap(find.text('Reintentar'));
      await tester.pump();
      expect(find.bySemanticsLabel('Buscando canciones'), findsOneWidget);
      _mockSettings();
      await tester.tap(find.byTooltip('Ajustes'));
      expect(scans, 2);

      pending.complete({'folders': <Object?>[], 'tracks': <Object?>[]});
      await tester.pumpAndSettle();
      expect(find.text('Bienvenido a Miusicx'), findsOneWidget);
    },
  );
}
