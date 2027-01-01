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
            Text('folders page'),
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

  testWidgets('has four tabs: Ruta, Carpetas, Camión and Historial', (
    tester,
  ) async {
    await pumpShell(tester);

    expect(find.byType(NavigationDestination), findsNWidgets(4));
    expect(
      [for (var i = 0; i < 4; i++) label(tester, i)],
      ['Ruta', 'Carpetas', 'Camión', 'Historial'],
    );
  });

  testWidgets('Carpetas has a folder icon and shows the folders page (S6)', (
    tester,
  ) async {
    await pumpShell(tester);

    final bar = find.byType(NavigationBar);
    expect(
      find.descendant(of: bar, matching: find.text('Clientes')),
      findsNothing,
    );
    expect(
      find.descendant(of: bar, matching: find.byIcon(Icons.folder_outlined)),
      findsOneWidget,
    );

    await tester.tap(find.descendant(of: bar, matching: find.text('Carpetas')));
    await tester.pumpAndSettle();
    expect(tester.widget<IndexedStack>(find.byType(IndexedStack)).index, 1);
    expect(
      find.descendant(of: bar, matching: find.byIcon(Icons.folder)),
      findsOneWidget,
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

  testWidgets('each page knows whether its tab is the one showing', (
    tester,
  ) async {
    Widget probe(String name) => Builder(
      builder: (context) =>
          Text('$name ${RootShellTab.isActiveAt(context) ? 'on' : 'off'}'),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: RootShell(
          pages: [
            probe('route'),
            probe('folders'),
            probe('truck'),
            probe('history'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('route on'), findsOneWidget);
    expect(find.text('folders off', skipOffstage: false), findsOneWidget);

    await tester.tap(find.text('Carpetas'));
    await tester.pumpAndSettle();
    expect(find.text('route off', skipOffstage: false), findsOneWidget);
    expect(find.text('folders on'), findsOneWidget);
  });

  testWidgets('the page of a newly selected tab fades in', (tester) async {
    await pumpShell(tester);
    double opacityOf(String text) => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.text(text),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    expect(opacityOf('route page'), 1, reason: 'the first tab shows at once');

    await tester.tap(find.text('Camión'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(opacityOf('truck page'), lessThan(1));

    await tester.pumpAndSettle();
    expect(opacityOf('truck page'), 1);
  });
}
