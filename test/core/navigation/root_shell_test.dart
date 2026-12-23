import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/navigation/root_shell.dart';
import 'package:app/core/theme/app.theme.dart';

void main() {
  Future<void> pumpShell(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: const RootShell(
          pages: [
            Text('route page'),
            Text('customers page'),
            Text('truck page'),
            Text('history page'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  String label(WidgetTester tester, int i) => tester
      .widgetList<NavigationDestination>(find.byType(NavigationDestination))
      .elementAt(i)
      .label;

  testWidgets('has four tabs: Ruta, Clientes, Carga and Historial', (
    tester,
  ) async {
    await pumpShell(tester);

    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(
      [for (var i = 0; i < 4; i++) label(tester, i)],
      ['Ruta', 'Clientes', 'Camión', 'Historial'],
    );
  });

  testWidgets('there is no Venta tab', (tester) async {
    await pumpShell(tester);

    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Venta'),
      ),
      findsNothing,
    );
  });

  testWidgets('starts on Ruta and each tab shows its page', (tester) async {
    await pumpShell(tester);

    final bar = find.byType(NavigationBar);
    expect(tester.widget<NavigationBar>(bar).selectedIndex, 0);

    await tester.tap(find.descendant(of: bar, matching: find.text('Camión')));
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationBar>(bar).selectedIndex, 2);
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 2);

    await tester.tap(
      find.descendant(of: bar, matching: find.text('Historial')),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 3);
  });
}
