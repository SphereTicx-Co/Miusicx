import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miusicx/app/theme/app_theme.dart';
import 'package:miusicx/features/library/domain/local_track.dart';
import 'package:miusicx/features/playback/presentation/song_tools.dart';

void main() {
  testWidgets(
    'Compartir omite desconocidos, separa audio y espera confirmación',
    (tester) async {
      const channel = MethodChannel('com.sphereticx.miusicx/song');
      final calls = <Map<Object?, Object?>>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'share');
        calls.add(call.arguments as Map<Object?, Object?>);
        return true;
      });
      String? copied;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
      });
      final track = LocalTrack(
        id: '1',
        uri: Uri.parse('content://music/1'),
        title: 'Bésame',
        artist: 'Camila',
        album: 'Álbum desconocido',
        year: 2010,
        duration: const Duration(seconds: 183),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: miusicxDarkTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => shareTracks(ctx, [track]),
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String label) async {
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await tap('Abrir');
      await tap('Copiar información');
      expect(
        copied,
        'Bésame\nArtista: Camila\nAño: 2010\nDuración: 3:03\n\nCompartido desde Miusicx',
      );
      expect(calls, isEmpty);
      await tap('Abrir');
      await tap('Solo audio');
      expect(calls.single.containsKey('text'), isFalse);
      await tap('Abrir');
      await tap('Solo información');
      expect(calls.last['text'], copied);
      await tap('Abrir');
      await tap('Audio e información');
      await tap('Compartir juntos');
      expect(calls.last['mode'], 'both');
      await tap('Abrir');
      await tap('Audio e información');
      await tap('En dos pasos');
      expect(calls.last['mode'], 'info');
      await tap('Cancelar');
      expect(calls, hasLength(4));
      await tap('Abrir');
      await tap('Audio e información');
      await tap('En dos pasos');
      await tap('Compartir audio');
      expect(calls.map((e) => e['mode']), [
        'audio',
        'info',
        'both',
        'info',
        'info',
        'audio',
      ]);
    },
  );
}
