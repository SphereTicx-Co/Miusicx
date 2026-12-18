import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:miusicx/features/playback/presentation/song_title.dart';

void main() {
  testWidgets('Solo desplaza títulos largos y reinicia al cambiar de pista', (
    tester,
  ) async {
    const title = 'abcdefghijklmnop';
    Future<void> showTitle(
      String uri, {
      String text = title,
      bool reduced = false,
    }) async {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: SizedBox(
                width: 100,
                child: SongTitle(
                  text,
                  trackUri: uri,
                  style: const TextStyle(fontSize: 14),
                ),
              ),
            ),
          ),
        ),
      );
    }

    final canvas = find.descendant(
      of: find.byType(SongTitle),
      matching: find.byType(CustomPaint),
    );
    void checkPosition(double x) {
      expect(canvas, paints..paragraph(offset: Offset(x, 0)));
    }

    await showTitle('a', text: 'Sol');
    expect(canvas, findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
    await showTitle('a');
    checkPosition(0);
    await tester.pump(const Duration(seconds: 1));
    checkPosition(-32);
    await tester.pump(const Duration(seconds: 1));
    checkPosition(-64);
    // Ahem: 16 caracteres de 14 px + 32 de separación = 8 s por vuelta.
    await tester.pump(const Duration(milliseconds: 4500));
    expect(
      canvas,
      paints
        ..paragraph(offset: const Offset(-208, 0))
        ..paragraph(offset: const Offset(48, 0)),
    );
    await tester.pump(const Duration(milliseconds: 1500));
    checkPosition(0);
    await tester.pump(const Duration(milliseconds: 500));
    checkPosition(-16);
    await showTitle('b');
    checkPosition(0);
    await showTitle('b', reduced: true);
    expect(canvas, findsNothing);
    expect(
      tester.widget<Text>(find.text(title)).overflow,
      TextOverflow.ellipsis,
    );
  });
}
