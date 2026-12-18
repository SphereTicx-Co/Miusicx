import 'local_fonts.dart';

import 'dart:convert';
import 'dart:io';

import 'package:miusicx/features/library/presentation/library_controller.dart';
import 'package:miusicx/features/library/presentation/music_folders_screen.dart';
import 'package:miusicx/features/playback/presentation/now_playing_screen.dart';

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miusicx/app/theme/app_theme.dart';
import 'package:miusicx/features/playback/data/lookup_results.dart';
import 'package:miusicx/features/playback/data/music_lookup.dart';
import 'package:miusicx/features/playback/data/lyric_store.dart';
import 'package:miusicx/features/playback/domain/lyrics.dart';
import 'package:miusicx/features/playback/domain/playback_state.dart';
import 'package:miusicx/features/playback/presentation/playback_controller.dart';
import 'package:miusicx/features/playback/presentation/playback_feature_screens.dart';
import 'package:miusicx/features/playback/presentation/lyrics_screen.dart';
import 'package:miusicx/features/playback/presentation/song_lookup.dart';

class _Player extends PlaybackController {
  Duration at = const Duration(seconds: 2);
  @override
  PlaybackState get state => PlaybackState(
    title: 'Luz de diciembre',
    trackUri: 'local',
    hasTrack: true,
    position: at,
    duration: const Duration(minutes: 3),
  );
  @override
  Future<void> seek(Duration position) async {
    at = position;
    notifyListeners();
  }

  @override
  Future<String?> recentSleep() async => null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const files = MethodChannel('com.sphereticx.miusicx/song');
  const picker = MethodChannel('com.sphereticx.miusicx/playlists');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    for (final c in [files, picker]) {
      messenger.setMockMethodCallHandler(c, null);
    }
  });
  test('LRC múltiple, Unicode, offset, saltos y entradas dañadas', () {
    final v = parseLyrics(
      '\uFEFF[ti:Prueba]\r\n[00:05.1][00:01.02]Árbol 音\n[offset:+100]\n[00:02.005]Sol',
    );
    expect(v.map((e) => e.ms), [920, 1905, 5000]);
    expect(parseLyrics(serializeLyrics(v)), v);
    final t = Timeline(v);
    expect([t.active(919), t.active(5000), t.active(2100)], [-1, 2, 1]);
    expect(
      parseLyrics('[00:99]bad\n[broken]\nHola').every((v) => v.ms == null),
      true,
    );
    expect(parseLyrics('[offset:-500]\n[00:00]Letra').single.ms, 500);
    expect(() => parseLyrics('[01:00]' * 150), throwsFormatException);
  });
  test('LRC limita también versos sin marca tras expandir tiempos', () {
    final full = ('[00:01]' * 100 + 'Sol\n') * 100;
    expect(parseLyrics(full.trimRight()), hasLength(10000));
    expect(() => parseLyrics('${full}Fin'), throwsFormatException);
    expect(() => parseLyrics(full, keepBlanks: true), throwsFormatException);
  });
  test(
    'Guardados simultáneos conservan borrador y desfase al reabrir',
    () async {
      String? data;
      messenger.setMockMethodCallHandler(files, (call) async {
        if (call.method == 'lyrics') return data;
        data = call.arguments['data'] as String;
        return null;
      });
      final store = LyricStore('local');
      await Future.wait([
        store.update((s) => s.draft = 'Luz'),
        store.update((s) => s.delay = 300),
      ]);
      final reopened = LyricStore('local');
      await reopened.load();
      expect(reopened.draft, 'Luz');
      expect(reopened.delay, 300);
    },
  );
  test(
    'Un fallo de escritura se propaga y no contamina el siguiente guardado',
    () async {
      var writes = 0;
      messenger.setMockMethodCallHandler(files, (call) async {
        if (++writes == 1) throw PlatformException(code: 'write');
        return null;
      });
      final store = LyricStore('local');
      final failed = expectLater(
        store.update((s) => s.draft = 'Error'),
        throwsA(isA<PlatformException>()),
      );
      await store.update((s) => s.delay = 200);
      await failed;
      expect(store.draft, isNull);
      expect(store.delay, 200);
    },
  );
  test('LRCLIB filtra coincidencias incompletas y distingue errores', () {
    LookupRows parse(String s) =>
        parseLookup(('lrclib.net', '', '', utf8.encode(s)));
    expect(
      parse('[{},{"trackName":"Luz","plainLyrics":"texto"},{"trackName":"A"}]')
          .single['lyrics'],
      'texto',
    );
    expect(() => parse('{}'), throwsA(LookupFailure.invalid));
    expect(() => parse('[{}]'), throwsA(LookupFailure.invalid));
    expect(parse('[]'), isEmpty);
    expect(
      LookupFailure.from(const SocketException('offline')),
      LookupFailure.unavailable,
    );
  });
  test('modo sin conexión corta antes del transporte', () async {
    int checks = 0;
    messenger.setMockMethodCallHandler(files, (call) async {
      expect(call.method, 'offline');
      checks++;
      return true;
    });
    await expectLater(
      MusicLookup().fetch(
        'https://coverartarchive.org/release/example/front-250',
      ),
      throwsA(LookupFailure.disabled),
    );
    expect(checks, 1);
  });
  test(
    'importa, guarda por pista y exporta sin escribir el original',
    () async {
      final db = <String, String>{};
      messenger.setMockMethodCallHandler(files, (call) async {
        final args = call.arguments as Map;
        final key = args['uri'] as String;
        if (call.method == 'lyrics') return db[key];
        db[key] = args['data'] as String;
        return null;
      });
      messenger.setMockMethodCallHandler(picker, (call) async {
        if (call.method == 'importLyrics') return '[00:01]Hola';
        expect((call.arguments as Map)['text'], '[00:01.000]Hola');
        return true;
      });
      final store = LyricStore('a')
        ..delay = 500
        ..selected = 'Importada'
        ..draft = 'Borrador';
      store.sources['Importada'] = (await LyricStore.pick())!;
      await store.save();
      final a = LyricStore('a'), b = LyricStore('b');
      await a.load();
      await b.load();
      expect([a.delay, b.delay, a.draft], [500, 0, 'Borrador']);
      expect(await LyricStore.export(a.text, 'Luz'), true);
    },
  );
  testWidgets(
    'lector, salto, seguimiento manual, editor, temporizador y consentimiento',
    (tester) async {
      if (const bool.fromEnvironment('REVIEW')) {
        await tester.runAsync(loadLocalFonts);
      }
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 680);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final player = _Player();
      String? savedEdit;
      addTearDown(player.dispose);
      int checks = 0;
      messenger.setMockMethodCallHandler(files, (call) async {
        if (call.method == 'offline') {
          checks++;
          return true;
        }
        if (call.method == 'saveLyrics') {
          final data = jsonDecode(call.arguments['data'] as String);
          savedEdit = data['sources']['Mi edición'] as String?;
        }
        if (call.method == 'lyrics') {
          return jsonEncode({
            'local': {
              'Archivo LRC':
                  '[00:00]Luces en la ciudad\n[00:02]Una voz en el aire\n[00:04]Cruzando el mar\n[00:06]Vuelve la calma\n${'[00:08]Sobre la arena\n' * 15}',
            },
          });
        }
        return null;
      });
      final boundary = GlobalKey();
      Future<void> mount(Widget home) async {
        await tester.pumpWidget(
          RepaintBoundary(
            key: boundary,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: miusicxDarkTheme,
              // pumpAndSettle necesita que el título circular esté detenido.
              home: home is LyricsScreen
                  ? MediaQuery(
                      data: MediaQueryData.fromView(tester.view)
                          .copyWith(disableAnimations: true),
                      child: home,
                    )
                  : home,
            ),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
      }

      Future<void> capture(String name) async {
        if (!const bool.fromEnvironment('REVIEW')) return;
        await tester.runAsync(() async {
          final render =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = await render.toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('build/review-$name.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      await mount(LyricsScreen(player, const SizedBox.shrink()));
      await tester.pumpAndSettle();
      await capture('lyrics');
      await tester.tap(find.text('Cruzando el mar'));
      await tester.pumpAndSettle();
      expect(player.at.inSeconds, 4);
      await tester.drag(find.byType(ListView), const Offset(0, -220));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Verso actual'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Gestionar letras'));
      await tester.pumpAndSettle();
      await capture('menu');
      await tester.tap(find.text('Ajustar desfase'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('+100'));
      await tester.pumpAndSettle();
      await capture('delay');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Gestionar letras'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Editar o crear letra'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Nuevo verso');
      await tester.tap(find.text('Sincronización'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Marcar verso'));
      await tester.pumpAndSettle();
      expect(find.text('00:04.000'), findsWidgets);
      await capture('editor');
      await tester.tap(find.byTooltip('Vista previa'));
      await tester.pumpAndSettle();
      expect(find.text('Nuevo verso'), findsOneWidget);
      await capture('preview');
      await tester.tap(find.text('Editar'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Guardar y aplicar'));
      await tester.pumpAndSettle();
      expect(savedEdit, '[00:04.000]Nuevo verso');
      await mount(Scaffold(body: SleepSheet(player)));
      await capture('timer');
      await tester.tap(find.text('Horas y minutos'));
      await tester.pumpAndSettle();
      await capture('custom');
      await tester.tap(find.text('Aceptar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Canciones'));
      await tester.pumpAndSettle();
      expect(find.text('Actual'), findsOneWidget);
      expect(find.text('1 pista'), findsOneWidget);
      await capture('songs');
      await mount(NowPlayingScreen(controller: player));
      await capture('player');
      final library = LibraryController();
      addTearDown(library.dispose);
      await mount(MusicFoldersScreen(controller: library));
      await tester.drag(
        find.byType(CustomScrollView).first,
        const Offset(0, -580),
      );
      await tester.pump(const Duration(seconds: 1));
      await capture('settings');
      const cache = MethodChannel('com.sphereticx.miusicx/cache');
      messenger.setMockMethodCallHandler(cache, (_) async => null);
      addTearDown(() => messenger.setMockMethodCallHandler(cache, null));
      await mount(
        const Scaffold(
          key: ValueKey('art'),
          body: SongLookup(
            'Bésame',
            art: true,
            artist: 'Camila',
            album: 'Dejarte de amar',
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(checks, greaterThan(0));
      final artChecks = checks;
      await mount(const Scaffold(body: SongLookup('Luz', art: false)));
      await tester.pump(const Duration(seconds: 1));
      expect(checks, greaterThan(artChecks));
      await capture('lookup');
      await tester.tap(find.text('Artista y álbum'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNWidgets(3));
      final edits = checks;
      await tester.enterText(find.byType(TextField).at(1), 'Jesse & Joy');
      await tester.enterText(
        find.byType(TextField).last,
        '¿Con quién se queda el perro?',
      );
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      expect(checks, greaterThan(edits));
      await capture('fields');
      await tester.tap(find.byTooltip('Limpiar búsqueda'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widgetList<TextField>(find.byType(TextField))
            .every((f) => f.controller!.text.isEmpty),
        isTrue,
      );
      expect(find.textContaining("Modo sin conexión activo"), findsNothing);
      await mount(LyricsScreen(player, const SizedBox.shrink()));
      await tester.tap(find.byTooltip('Gestionar letras'));
      await tester.pumpAndSettle();
      final before = checks;
      await tester.tap(find.text('Buscar en LRCLIB'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      expect(checks, greaterThan(before));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      await capture('lrclib');
      expect(find.textContaining('Modo sin conexión activo'), findsOneWidget);
    },
  );
}
