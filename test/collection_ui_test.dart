import 'local_fonts.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miusicx/app/miusicx_app.dart';
import 'package:miusicx/app/theme/app_theme.dart';
import 'package:miusicx/features/playback/presentation/playback_controller.dart';
import 'package:miusicx/features/playback/presentation/playback_queue_sheet.dart';
import 'package:miusicx/features/playback/presentation/song_tools.dart';
import 'package:miusicx/features/playlists/presentation/playlist_controller.dart';

Future<void> capture(WidgetTester tester, String name) async {
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  if (!const bool.fromEnvironment('CAPTURE')) return;
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(const Key('review')),
  );
  await tester.runAsync(() async {
    final img = await boundary.toImage();
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File('build/$name.png').writeAsBytesSync(data!.buffer.asUint8List());
    img.dispose();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadLocalFonts);
  testWidgets('Jerarquía local y texto multilingüe al 200 %', (tester) async {
    final theme = miusicxDarkTheme;
    for (final t in [theme.textTheme, theme.primaryTextTheme]) {
      for (final style in [
        t.displayLarge,
        t.displayMedium,
        t.displaySmall,
        t.headlineLarge,
        t.headlineMedium,
        t.headlineSmall,
        t.titleLarge,
        t.titleMedium,
        t.titleSmall,
        t.bodyLarge,
        t.bodyMedium,
        t.bodySmall,
        t.labelLarge,
        t.labelMedium,
        t.labelSmall,
        Inferno.verse,
      ]) {
        expect(style!.fontFamily, isIn(['Inter', 'Plus Jakarta Sans']));
        expect(style.height, isNotNull);
        expect(style.letterSpacing, isNotNull);
        expect(
          style.fontWeight,
          style.fontFamily == 'Inter'
              ? isIn([FontWeight.w400, FontWeight.w500, FontWeight.w600])
              : FontWeight.w700,
        );
      }
    }
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);
    const sample =
        'Árbol · canción · pingüino · é · Ελληνικά · Київ · العربية · 日本語';
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: Scaffold(
            body: ListView(
              children: [
                const Text(sample),
                Text(sample, style: theme.textTheme.titleMedium),
                const Text(sample, style: Inferno.verse),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      MediaQuery.textScalerOf(tester.element(find.text(sample).first))
          .scale(14),
      28,
    );
  });
  for (final width in [320.0, 390.0]) {
    testWidgets('Colecciones y cola a $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, width == 320 ? 568 : 844);
      addTearDown(tester.view.reset);
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.sphereticx.miusicx/playback_state'),
        (call) async => null,
      );
      var saved = jsonEncode([
        for (var i = 1; i <= 3; i++)
          {'id': i, 'name': 'Selección $i', 'tracks': <String>[]},
      ]);
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.sphereticx.miusicx/playlists'),
        (call) async {
          if (call.method == 'write') {
            saved =
                (call.arguments as Map<Object?, Object?>)['data']! as String;
          }
          return call.method == 'read' ? saved : null;
        },
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.sphereticx.miusicx/music_library'),
        (call) async => call.method == 'scan'
            ? {
                'folders': [
                  {
                    'name': 'Colección',
                    'uri': 'content://music',
                    'status': 'ready',
                  },
                ],
                'tracks': [
                  for (var i = 0; i < 4; i++)
                    {
                      'id': '$i',
                      'title': 'Pista $i',
                      'artist': 'Artista',
                      'album': 'Álbum',
                      'uri': 'content://music/$i',
                    },
                ],
              }
            : null,
      );
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.sphereticx.miusicx/playback'),
        (call) async => call.method == 'queue'
            ? {
                'revision': 0,
                'names': {'main': 'Principal'},
                'current': 'main',
                'entries': [
                  for (var i = 1; i <= 12; i++)
                    {
                      'title': 'Canción con título largo número $i',
                      'artist': 'Artista',
                    },
                ],
              }
            : null,
      );
      Future<void> tap(Finder f) async {
        await tester.tap(f.first);
        await tester.pumpAndSettle();
      }

      await tester.pumpWidget(
        const RepaintBoundary(key: Key('review'), child: MiusicxApp()),
      );
      await tester.pumpAndSettle();
      await capture(tester, 'home$width');
      await tap(find.byTooltip('Buscar música'));
      await capture(tester, 'search$width');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(find.text('Álbumes'));
      await capture(tester, 'albums$width');
      await tap(find.text('Álbum'));
      await capture(tester, 'album$width');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(find.text('Biblioteca'));
      await capture(tester, 'library$width');
      for (final label in [
        'Carpetas',
        'Artistas',
        'Géneros',
        'Tiempo escuchado',
        'Favoritas',
      ]) {
        final target = find.text(label).first;
        await tester.scrollUntilVisible(
          target,
          180,
          scrollable: find
              .descendant(
                of: find.byKey(const PageStorageKey('library-overview')),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        await tap(target);
        await capture(tester, '$label$width');
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
      }
      await tap(find.text('Listas'));
      await capture(tester, 'lists$width');
      await tap(find.byTooltip('Listas inteligentes e importación'));
      await tap(find.text('Crear lista inteligente'));
      await capture(tester, 'rules$width');
      await tap(find.text('Nunca escuchadas'));
      await tap(find.text('Aplicar reglas'));
      await tester.enterText(find.byType(TextFormField), 'Por descubrir');
      await tester.pumpAndSettle();
      await tap(find.text('Guardar'));
      await capture(tester, 'detail$width');
      expect(find.text('Por descubrir'), findsWidgets);
      final player = PlaybackController();
      final lists = PlaylistController();
      addTearDown(player.dispose);
      addTearDown(lists.dispose);
      await lists.load();
      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('review'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: miusicxDarkTheme,
            home: const Scaffold(body: Text('inicio')),
          ),
        ),
      );
      final ctx = tester.element(find.text('inicio'));
      final adding = choosePlaylist(ctx, lists, ['a']);
      await capture(tester, 'multi$width');
      await tap(find.text('Selección 1'));
      await tap(find.text('Selección 2'));
      await tap(find.text('Añadir (2)'));
      await adding;
      expect(lists.find(1)!.trackIds, ['a']);
      expect(lists.find(2)!.trackIds, ['a']);
      expect(lists.find(3)!.trackIds, isEmpty);
      if (!ctx.mounted) return;
      showPlaybackQueue(ctx, player, footer: const SizedBox.shrink());
      await capture(tester, 'queue$width');
      await tap(find.text('Principal'));
      await capture(tester, 'queues$width');
      expect(find.text('Detener al finalizar la pista'), findsOneWidget);
    });
  }
}
