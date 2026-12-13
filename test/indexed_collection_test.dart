import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miusicx/features/library/domain/alphabet.dart';
import 'package:miusicx/features/library/presentation/indexed_collection.dart';

void main() {
  test('Las iniciales equivalentes comparten sección', () {
    final sorted = alphabetical([
      'Árbol',
      '中',
      'a\u0301rbol',
      '3',
      'Ñ',
      'Ｚ',
    ], (s) => s);
    expect(sectionsOf(sorted.map(alphabetKey)), [
      (letter: '#', start: 0),
      (letter: 'A', start: 2),
      (letter: 'N', start: 4),
      (letter: 'Z', start: 5),
    ]);
  });

  testWidgets('Arrastre, letra fijada y lista virtualizada', (tester) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    var built = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: IndexedCollection(
            controller: controller,
            leading: const [SliverToBoxAdapter(child: SizedBox(height: 115))],
            sections: const [
              (letter: 'A', start: 0),
              (letter: 'B', start: 600),
            ],
            itemCount: 1200,
            itemExtent: 56,
            shuffle: () {},
            itemBuilder: (_, i) {
              built++;
              return Text('Fila $i');
            },
          ),
        ),
      ),
    );
    controller.jumpTo(500);
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('A')).dy, 6);
    final drag = await tester.startGesture(const Offset(795, 30));
    await drag.moveBy(const Offset(0, 24));
    await tester.pump();
    await drag.moveBy(const Offset(0, 400));
    await tester.pump();
    await tester.pump();
    expect(controller.offset, greaterThan(34000));
    expect(find.text('B'), findsNWidgets(2));
    expect(tester.getTopLeft(find.text('B').first).dy, 6);
    expect(built, lessThan(100));
    await drag.up();
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('B'), findsOneWidget);
  });
}
