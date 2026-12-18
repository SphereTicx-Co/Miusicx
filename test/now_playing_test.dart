import 'dart:convert';

import 'package:miusicx/features/playback/presentation/playback_backdrop.dart';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miusicx/app/theme/app_theme.dart';
import 'package:miusicx/features/playback/presentation/now_playing_screen.dart';
import 'package:miusicx/features/playback/presentation/playback_controller.dart';

void main() {
  testWidgets('el reproductor conserva posiciones al cargar metadatos largos', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 655);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final messenger = tester.binding.defaultBinaryMessenger;
    const commands = MethodChannel('com.sphereticx.miusicx/playback');
    const events = 'com.sphereticx.miusicx/playback_state';
    MethodCall? lastCommand;
    messenger.setMockMethodCallHandler(commands, (call) async {
      lastCommand = call;
      return null;
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel(events),
      (_) async => null,
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(commands, null);
      messenger.setMockMethodCallHandler(const MethodChannel(events), null);
    });
    final controller = PlaybackController();
    addTearDown(controller.dispose);
    await controller.connect();

    Future<void> playState(
      String text,
      String status, {
      bool temporary = false,
    }) async {
      await messenger.handlePlatformMessage(
        events,
        const StandardMethodCodec().encodeSuccessEnvelope({
          'trackUri': temporary
              ? 'temporary:test'
              : 'content://provider/document/$status',
          'temporary': temporary,
          'status': status,
          'title': text,
          'artist': text,
          'album': text,
          'count': 2,
          'index': 0,
          'durationMs': 60000,
          'positionMs': 0,
          'hasTrack': true,
        }),
        (_) {},
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
    }

    await tester.pumpWidget(
      MaterialApp(
        theme: miusicxDarkTheme,
        home: NowPlayingScreen(controller: controller),
      ),
    );
    await playState('Corto', 'playing');
    final bar = tester.getRect(find.byType(Slider));
    expect(find.text('Temporizador').hitTestable(), findsOneWidget);
    final options = tester.getRect(find.text('Cola'));
    expect(
      tester.getCenter(find.text('Letras')).dy,
      tester.getCenter(find.text('Temporizador')).dy,
    );
    final next = tester.getRect(find.byTooltip('Canción siguiente'));

    await playState(List.filled(30, 'Metadatos extensos').join(' '), 'loading');
    expect(tester.getRect(find.byType(Slider)), bar);
    expect(tester.getRect(find.text('Cola')), options);
    expect(tester.getRect(find.byTooltip('Canción siguiente')), next);
    await playState('Archivo', 'playing', temporary: true);
    expect(find.text('REPRODUCCIÓN TEMPORAL'), findsOneWidget);
    expect(find.text('Cola'), findsNothing);
    expect(find.text('Letras'), findsNothing);
    expect(find.byTooltip('Añadir a favoritos'), findsNothing);
    expect(find.byType(Slider), findsOneWidget);
    await tester.tap(find.byTooltip('Pausar'));
    expect(lastCommand?.method, 'pause');
    await tester.tap(find.byTooltip('Cerrar reproducción temporal'));
    expect(lastCommand?.method, 'closeTemporary');
    expect(lastCommand?.arguments, 'temporary:test');
    await playState('Corto', 'paused');
    expect(find.text('Cola'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('el fondo sigue la carátula decodificada y reutiliza su paleta', (
    tester,
  ) async {
    const first = 'content://provider/document/green';
    const second = 'content://provider/document/blue';
    final greenCover = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGOIfVsDAANxAceXJO/LAAAAAElFTkSuQmCC',
    );
    final blueCover = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGPwrP0JAALSAcBu7ixJAAAAAElFTkSuQmCC',
    );
    final messenger = tester.binding.defaultBinaryMessenger;
    const commands = MethodChannel('com.sphereticx.miusicx/playback');
    const events = 'com.sphereticx.miusicx/playback_state';
    var requests = 0;
    messenger.setMockMethodCallHandler(commands, (call) async {
      if (call.method == 'queue') return {'revision': 0, 'entries': <Object>[]};
      if (call.method != 'originalArtwork') return null;
      requests++;
      final green =
          call.arguments is Map &&
          (call.arguments as Map<Object?, Object?>)['uri'] == first;
      return {
        'bytes': green ? greenCover : blueCover,
        'colors': [green ? 0xFF5DED7C : 0xFF497DF9],
      };
    });
    messenger.setMockMethodCallHandler(
      const MethodChannel(events),
      (_) async => null,
    );
    addTearDown(() {
      messenger.setMockMethodCallHandler(commands, null);
      messenger.setMockMethodCallHandler(const MethodChannel(events), null);
    });
    final controller = PlaybackController();
    addTearDown(controller.dispose);
    await controller.connect();
    await tester.pumpWidget(
      MaterialApp(
        theme: miusicxDarkTheme,
        home: NowPlayingScreen(controller: controller),
      ),
    );

    List<Color> background() {
      final decorated = tester.widget<AnimatedContainer>(
        find.byWidgetPredicate(
          (widget) =>
              widget is AnimatedContainer &&
              (widget.decoration as BoxDecoration?)?.gradient is LinearGradient,
        ),
      );
      return ((decorated.decoration! as BoxDecoration).gradient!
              as LinearGradient)
          .colors;
    }

    Future<void> changeTrack(String uri, {bool pending = false}) async {
      await messenger.handlePlatformMessage(
        events,
        const StandardMethodCodec().encodeSuccessEnvelope({
          'trackUri': uri,
          'status': 'paused',
          'count': 2,
          'index': 0,
          'durationMs': 60000,
          'positionMs': 0,
          'hasTrack': true,
          'artworkPending': pending,
          'originalArtworkAvailable': !pending,
        }),
        (_) {},
      );
      if (!pending) await controller.originalArtwork(uri);
      await tester.pump();
      await tester.pump();
      if (!pending) {
        final coverColor = uri == first
            ? const Color(0xFF5DED7C)
            : const Color(0xFF497DF9);
        final expected = Color.lerp(Inferno.background, coverColor, .40);
        // Image decoding completes on an engine worker outside the fake clock.
        for (
          var attempt = 0;
          attempt < 100 && background()[1] != expected;
          attempt++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        expect(background()[1], expected);
      }
      await tester.pumpAndSettle();
    }

    final fallback = background();
    await changeTrack(first);
    final green = background();
    expect(green, isNot(fallback));
    expect(green.last, isNot(Inferno.background));
    final cached = await controller.originalArtwork(first);
    expect(await controller.originalArtwork(first), same(cached));
    expect(requests, 1);

    await changeTrack(second, pending: true);
    expect(background(), green);
    await changeTrack(second);
    final blue = background();
    for (var i = 0; i < green.length; i++) {
      expect(blue[i], isNot(green[i]));
    }
    expect(requests, 2);
    const song = MethodChannel('com.sphereticx.miusicx/song');
    messenger.setMockMethodCallHandler(song, (_) async => '{}');
    addTearDown(() => messenger.setMockMethodCallHandler(song, null));
    for (final label in ['Letras', 'Cola', 'Temporizador']) {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      final gradients = tester
          .widgetList<AnimatedContainer>(
            find.descendant(
              of: find.byType(PlaybackSurface),
              matching: find.byType(AnimatedContainer),
            ),
          )
          .map((c) => c.decoration)
          .whereType<BoxDecoration>()
          .map((d) => d.gradient)
          .whereType<LinearGradient>();
      expect(gradients.any((g) => g.colors[1] == blue[1]), isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    expect(requests, 2);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
