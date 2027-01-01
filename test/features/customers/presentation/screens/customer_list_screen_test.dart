import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/widgets/motion/appear.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/customers/presentation/screens/customer_list_screen.dart';
import 'package:app/features/customers/presentation/widgets/customer_list_tile.dart';
import 'package:app/features/customers/presentation/widgets/new_customer_button.dart';

import '../../../../support/real_fonts.dart';

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

void main() {
  late AppDatabase db;

  setUpAll(() async {
    expect(
      await loadRealFonts(),
      isTrue,
      reason: 'Roboto was not found in the Flutter SDK cache',
    );
  });

  // Nine customers with a phone, as on the field-test device.
  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    for (var i = 1; i <= 9; i++) {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: drift.Value('c-$i'),
              name: 'Cliente $i',
              phone: drift.Value('387400000$i'),
            ),
          );
    }
  });
  tearDown(() => db.close());

  testWidgets(
    'at the end of the list the new-customer button leaves the last WhatsApp button free',
    (tester) async {
      // Moto G6 (1080x2160), the device of the field test.
      tester.view.physicalSize = const Size(1080, 2160);
      tester.view.devicePixelRatio = 2.625;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            // The list lives in a tab above the app's bottom navigation bar.
            home: Scaffold(
              body: const CustomerListScreen(),
              bottomNavigationBar: NavigationBar(
                destinations: const [
                  NavigationDestination(icon: Icon(Icons.route), label: 'Ruta'),
                  NavigationDestination(
                    icon: Icon(Icons.people),
                    label: 'Clientes',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await settle(tester);
      expect(find.text('Cliente 1'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -3000));
      await settle(tester);

      final whatsapp = find.byTooltip('WhatsApp');
      final lastWhatsapp = tester.getRect(whatsapp.last);
      final fab = tester.getRect(find.byType(NewCustomerButton));
      expect(find.text('Cliente 9'), findsOneWidget);
      expect(
        lastWhatsapp.overlaps(fab),
        isFalse,
        reason: 'WhatsApp $lastWhatsapp, FAB $fab',
      );
      expect(whatsapp.last.hitTestable(), findsOneWidget);

      // Drift schedules a zero-duration timer when a watched query is cancelled.
      await tester.pumpWidget(const SizedBox());
      await tester.pump(Duration.zero);
    },
  );

  Future<void> pumpList(WidgetTester tester) => tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db)],
      child: MaterialApp(
        theme: AppTheme.lightTheme,
        home: const CustomerListScreen(),
      ),
    ),
  );

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  testWidgets(
    'while the first page loads it shows a skeleton, not a spinner (S3)',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            paginatedCustomerListProvider.overrideWith(_FirstPageLoading.new),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const CustomerListScreen(),
          ),
        ),
      );
      // The first page is asked for after the first frame.
      await tester.pump();

      expect(find.bySemanticsLabel('Cargando'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Sin clientes'), findsNothing);
    },
  );

  testWidgets('the first customers enter staggered (S4)', (tester) async {
    await pumpList(tester);
    await settle(tester);

    final appears = tester.widgetList<Appear>(
      find.ancestor(
        of: find.byType(CustomerListTile),
        matching: find.byType(Appear),
      ),
    );
    expect(appears, isNotEmpty);
    expect(
      [for (final a in appears) a.index],
      [for (var i = 0; i < appears.length; i++) i],
    );
    await unmount(tester);
  });

  testWidgets('customers scrolled into view after the first entrance show at '
      'once (S4)', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 560));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await pumpList(tester);
    await settle(tester);
    expect(find.text('Cliente 9'), findsNothing);

    await tester.drag(find.byType(ListView), const Offset(0, -3000));
    await tester.pump();

    final opacity = tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.text('Cliente 9'),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    expect(opacity, 1);
    await unmount(tester);
  });
}

/// A first page that never arrives.
class _FirstPageLoading extends PaginatedCustomerList {
  @override
  PaginatedCustomerListState build() => PaginatedCustomerListState();

  @override
  Future<void> loadNextPage() async => state = state.copyWith(isLoading: true);
}
