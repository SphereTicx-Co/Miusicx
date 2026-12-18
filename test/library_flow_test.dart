import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:miusicx/app/miusicx_app.dart';

void main() {
  Future<void> open(WidgetTester tester, {bool history = false}) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const channel = MethodChannel('com.sphereticx.miusicx/music_library');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'scan'
          ? {
              if (history)
                'activity': {
                  'tracks': {
                    'Brisa': [1, 200, 1],
                    'Árbol': [1, 100, 4],
                  },
                },
              'folders': [
                {'name': 'Música', 'uri': 'content://music', 'status': 'ready'},
              ],
              'tracks': [
                for (final title in [
                  'Brisa',
                  'Árbol',
                  'Cielo',
                  'Día',
                  'Eco',
                  'Faro',
                  'Giro',
                  'Hora',
                  'Isla',
                  'Luz',
                  'Mar',
                  'Noche',
                ])
                  {
                    'id': title,
                    'title': title,
                    'artist': 'Artista',
                    'album': 'Disco',
                    'uri': 'content://music/$title',
                    'durationMs': 128000,
                    'year': title == 'Brisa' ? 2025 : 2024,
                  },
              ],
            }
          : null,
    );
    await tester.pumpWidget(const MiusicxApp());
    await tester.pumpAndSettle();
  }

  testWidgets('Cancelar el borrado conserva el archivo sin abrir SAF', (
    tester,
  ) async {
    await open(tester);
    var calls = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.sphereticx.miusicx/song'),
      (call) async {
        if (call.method == 'delete') calls++;
        return null;
      },
    );
    await tester.tap(find.byTooltip('Opciones de Brisa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Eliminar canción'));
    await tester.pumpAndSettle();
    expect(find.text('Eliminar del almacenamiento'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(calls, 0);
    expect(find.text('Brisa'), findsOneWidget);
  });
  testWidgets(
    'Álbumes mueve selección al detalle y conserva filtros en búsqueda',
    (tester) async {
      await open(tester);
      Future<void> tap(Finder finder) async {
        await tester.tap(finder.first);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Álbumes'));
      expect(find.byTooltip('Seleccionar'), findsNothing);
      expect(find.text('D'), findsOneWidget);
      await tap(find.byTooltip('Vista de lista'));
      expect(find.byType(SliverGrid), findsNothing);
      await tap(find.text('Disco'));
      expect(find.byTooltip('Seleccionar'), findsOneWidget);
      await tester.tap(find.byTooltip('Buscar música'));
      await tester.pump();
      // Inspect the route independently of the background filter index.
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byTooltip('Filtros'), findsOneWidget);
      expect(find.byTooltip('Aleatorio'), findsNothing);
      expect(find.text('Reproducir'), findsNothing);
    },
  );
  testWidgets(
    'Inicio ordena, usa todo el ancho y abre la selección directamente',
    (tester) async {
      await open(tester);
      expect(find.text('A–Z'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Árbol')).dy,
        lessThan(tester.getTopLeft(find.text('Brisa')).dy),
      );
      expect(tester.getSize(find.byType(FilledButton)).width, 328);
      expect(find.byTooltip('Aleatorio'), findsOneWidget);
      await tester.drag(find.text('Brisa'), const Offset(0, -640));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Aleatorio').hitTestable(), findsNothing);
      expect(find.byTooltip('Opciones de Noche').hitTestable(), findsOneWidget);
      await tester.drag(find.text('Noche'), const Offset(0, 640));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Aleatorio').hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Seleccionar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text('0 de 12'), findsOneWidget);
      await tester.tap(find.byTooltip('Salir de selección'));
      await tester.pumpAndSettle();
      expect(find.text('Todas las canciones'), findsOneWidget);
    },
  );
  Future<void> panel(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.tap(find.byTooltip('Filtros'));
      for (
        var i = 0;
        i < 100 && find.text('Tipo de contenido').evaluate().isEmpty;
        i++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('Filtros'), findsOneWidget);
  }

  Future<void> choose(WidgetTester tester, String name) async {
    final option = find.widgetWithText(ChoiceChip, name);
    await tester.ensureVisible(option);
    await tester.pumpAndSettle();
    await tester.tap(option);
    await tester.pumpAndSettle();
  }

  Future<void> closePanel(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Ver resultados'));
    await tester.pumpAndSettle();
  }

  testWidgets('El panel cambia de tipo y conserva la búsqueda al restablecer', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.byTooltip('Buscar música'));
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNothing);
    await panel(tester);
    await choose(tester, 'Álbumes');
    expect(find.text('Criterios de clasificación'), findsNothing);
    await closePanel(tester);
    expect(find.text('Disco'), findsOneWidget);
    expect(find.byType(SliverGrid), findsOneWidget);
    expect(find.text('Brisa'), findsNothing);
    await tester.enterText(find.byType(TextField), 'brisa');
    await tester.pump(const Duration(milliseconds: 200));
    await panel(tester);
    await choose(tester, 'Canciones');
    await closePanel(tester);
    expect(find.text('Brisa'), findsOneWidget);
    await panel(tester);
    await choose(tester, 'Año');
    await tester.ensureVisible(find.text('2024'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('2024'));
    await tester.pumpAndSettle();
    await closePanel(tester);
    expect(find.text('Brisa'), findsNothing);
    await panel(tester);
    await tester.tap(find.byTooltip('Restablecer filtros'));
    await tester.pumpAndSettle();
    await closePanel(tester);
    expect(find.text('Brisa'), findsOneWidget);
    expect(find.text('brisa'), findsOneWidget);
    expect(find.text('Buscar en estas canciones'), findsNothing);
  });

  testWidgets(
    'Recientes y Más escuchadas usan el historial y combinan año y consulta',
    (tester) async {
      await open(tester, history: true);
      await tester.tap(find.byTooltip('Buscar música'));
      await tester.pumpAndSettle();
      await panel(tester);
      await choose(tester, 'Recientes');
      await closePanel(tester);
      expect(
        tester.getTopLeft(find.text('Brisa')).dy,
        lessThan(tester.getTopLeft(find.text('Árbol')).dy),
      );
      expect(find.text('Cielo'), findsNothing);
      expect(find.byTooltip('Aleatorio'), findsNothing);
      await panel(tester);
      await choose(tester, 'Más escuchadas');
      await closePanel(tester);
      expect(
        tester.getTopLeft(find.text('Árbol')).dy,
        lessThan(tester.getTopLeft(find.text('Brisa')).dy),
      );
      await panel(tester);
      await choose(tester, 'Año');
      await tester.ensureVisible(find.text('2025'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2025'));
      await tester.pumpAndSettle();
      await closePanel(tester);
      expect(find.text('Árbol'), findsNothing);
      expect(find.text('Brisa'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'arbol');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.text('0 resultados encontrados'), findsOneWidget);
    },
  );

  testWidgets(
    'En pantalla compacta combina alternativas de año con otro grupo',
    (tester) async {
      await open(tester);
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Buscar música'));
      await tester.pumpAndSettle();
      await panel(tester);
      await choose(tester, 'Año');
      Future<void> check(String label) async {
        final tile = find.widgetWithText(CheckboxListTile, label);
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();
      }

      await check('2024');
      await check('2025');
      await closePanel(tester);
      expect(find.text('Árbol'), findsOneWidget);
      expect(find.text('Brisa'), findsOneWidget);
      await panel(tester);
      await choose(tester, 'Favoritas');
      await check('Favoritas');
      await closePanel(tester);
      expect(find.text('No hay elementos en esta categoría.'), findsOneWidget);
      await panel(tester);
      await choose(tester, 'Artistas');
      await closePanel(tester);
      expect(find.text('Artista'), findsOneWidget);
      expect(find.text('Brisa'), findsNothing);
    },
  );
}
