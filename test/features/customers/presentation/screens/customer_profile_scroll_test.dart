import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/history/presentation/providers/customer_history_download_provider.dart';

import '../../../history/data/fake_customer_history_remote.dart';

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

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('cust-1'),
            name: 'Sanatorio',
            serverId: const drift.Value(10),
          ),
        );
    for (final (id, street, primary) in [
      ('a-1', 'Belgrano 1200', true),
      ('a-2', 'Mitre 50', false),
      ('a-3', 'Caseros 9', false),
      ('a-4', 'Urquiza 300', false),
    ]) {
      await db
          .into(db.customerAddressTable)
          .insert(
            CustomerAddressTableCompanion.insert(
              addressId: drift.Value(id),
              customerId: const drift.Value('cust-1'),
              street: drift.Value(street),
              neighborhood: const drift.Value('Centro'),
              isPrimary: drift.Value(primary),
            ),
          );
    }
    for (final (id, day, start) in [
      ('p-2', 2, '09:00'),
      ('p-3', 3, '09:00'),
      ('p-4', 4, '09:00'),
      ('p-5', 5, '09:00'),
      ('p-6', 3, '14:00'),
      ('p-7', 4, '14:00'),
      ('p-8', 5, '14:00'),
    ]) {
      await db
          .into(db.customerPreferenceTable)
          .insert(
            CustomerPreferenceTableCompanion.insert(
              customerPreferenceId: drift.Value(id),
              customerId: const drift.Value('cust-1'),
              dayOfWeek: drift.Value(day),
              timeWindowStart: start,
            ),
          );
    }
  });
  tearDown(() => db.close());

  Future<void> pumpProfile(
    WidgetTester tester, {
    Size physicalSize = const Size(800, 600),
    double devicePixelRatio = 1,
    double bottomInset = 0,
  }) async {
    tester.view.physicalSize = physicalSize;
    tester.view.devicePixelRatio = devicePixelRatio;
    tester.view.padding = FakeViewPadding(
      bottom: bottomInset * devicePixelRatio,
    );
    tester.view.viewPadding = FakeViewPadding(
      bottom: bottomInset * devicePixelRatio,
    );
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          // The server has no history for the customer (S3).
          customerHistoryRemoteProvider.overrideWithValue(
            FakeCustomerHistoryRemote.alwaysEmpty(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const CustomerProfileScreen(customerId: 'cust-1'),
        ),
      ),
    );
    await settle(tester);
  }

  /// Renders frame by frame, without real-time gaps, so a one-frame loading
  /// state between the write and the reloaded customer is drawn.
  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump();
    }
    await settle(tester);
  }

  // Drift schedules a zero-duration timer when a watched query is cancelled.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  /// The tab row scrolls sideways on a phone: scroll the tab into view as
  /// the driver would, then tap it.
  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pump();
    await tester.tap(find.text(label));
  }

  ScrollPosition profileScroll(WidgetTester tester) => tester
      .state<ScrollableState>(
        find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      )
      .position;

  /// Scrolls until [section] sits under the app bar, hiding the header.
  Future<double> scrollTo(WidgetTester tester, String section) async {
    final position = profileScroll(tester);
    position.jumpTo(
      position.pixels + tester.getTopLeft(find.text(section)).dy - 72,
    );
    await tester.pump();
    final offset = profileScroll(tester).pixels;
    expect(offset, greaterThan(0));
    expect(find.text('Sanatorio').hitTestable(), findsNothing);
    return offset;
  }

  Finder addressOptions(String street) => find.descendant(
    of: find.ancestor(
      of: find.textContaining(street),
      matching: find.byKey(const ValueKey('address_card')),
    ),
    matching: find.byTooltip('Opciones de dirección'),
  );

  Finder preferenceOptions(String day) => find.descendant(
    of: find.ancestor(
      of: find.text(day),
      matching: find.byKey(const ValueKey('preference_card')),
    ),
    matching: find.byTooltip('Opciones de horario'),
  );

  Future<CustomerAddressTableData> address(
    WidgetTester tester,
    String id,
  ) async => (await tester.runAsync(
    () => (db.select(
      db.customerAddressTable,
    )..where((t) => t.addressId.equals(id))).getSingle(),
  ))!;

  Future<CustomerPreferenceTableData> preference(
    WidgetTester tester,
    String id,
  ) async => (await tester.runAsync(
    () => (db.select(
      db.customerPreferenceTable,
    )..where((t) => t.customerPreferenceId.equals(id))).getSingle(),
  ))!;

  void expectStillScrolled(WidgetTester tester, double offset) {
    expect(profileScroll(tester).pixels, offset);
    expect(find.text('Sanatorio').hitTestable(), findsNothing);
  }

  testWidgets('the account data shows no purchase frequency row', (
    tester,
  ) async {
    await pumpProfile(tester);
    await openTab(tester, 'Datos');
    await settle(tester);

    expect(find.text('Teléfono', skipOffstage: false), findsOneWidget);
    expect(
      find.text('Frecuencia de compra', skipOffstage: false),
      findsNothing,
    );
    expect(find.text('Cliente Ocasional', skipOffstage: false), findsNothing);
    await unmount(tester);
  });

  testWidgets('marking the primary address keeps the scroll position', (
    tester,
  ) async {
    await pumpProfile(tester);
    await openTab(tester, 'Datos');
    await settle(tester);
    final offset = await scrollTo(tester, 'Direcciones de entrega');

    await tester.tap(addressOptions('Mitre 50'));
    await settle(tester);
    await tester.tap(find.text('Marcar como principal'));
    await pumpFrames(tester);

    expect((await address(tester, 'a-2')).isPrimary, isTrue);
    expectStillScrolled(tester, offset);
    await tester.pump(const Duration(seconds: 5));
    await unmount(tester);
  });

  testWidgets('adding a preference keeps the scroll position', (tester) async {
    await pumpProfile(tester);
    await openTab(tester, 'Preferencias');
    await settle(tester);
    final offset = await scrollTo(tester, 'Horarios de Visita Preferidos');

    await tester.tap(find.text('Agregar preferencia'));
    await settle(tester);
    await tester.tap(find.text('Agregar horario'));
    await pumpFrames(tester);

    final added = await tester.runAsync(
      () => (db.select(
        db.customerPreferenceTable,
      )..where((t) => t.dayOfWeek.equals(1))).get(),
    );
    expect(added, hasLength(1));
    expectStillScrolled(tester, offset);
    await tester.pump(const Duration(seconds: 5));
    await unmount(tester);
  });

  testWidgets('disabling an address keeps the scroll position', (tester) async {
    await pumpProfile(tester);
    await openTab(tester, 'Datos');
    await settle(tester);
    final offset = await scrollTo(tester, 'Direcciones de entrega');

    await tester.tap(addressOptions('Mitre 50'));
    await settle(tester);
    await tester.tap(find.text('Dar de baja'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Dar de baja'));
    await pumpFrames(tester);

    expect((await address(tester, 'a-2')).enabled, isFalse);
    expectStillScrolled(tester, offset);
    await tester.pump(const Duration(seconds: 5));
    await unmount(tester);
  });

  testWidgets('editing a preference keeps the scroll position', (tester) async {
    await pumpProfile(tester);
    await openTab(tester, 'Preferencias');
    await settle(tester);
    final offset = await scrollTo(tester, 'Horarios de Visita Preferidos');

    await tester.tap(preferenceOptions('Martes'));
    await settle(tester);
    await tester.tap(find.text('Editar'));
    await settle(tester);
    await tester.tap(find.text('Martes').last);
    await settle(tester);
    await tester.tap(find.text('Sábado').last);
    await settle(tester);
    await tester.tap(find.text('Guardar cambios'));
    await pumpFrames(tester);

    expect((await preference(tester, 'p-2')).dayOfWeek, 6);
    expectStillScrolled(tester, offset);
    await tester.pump(const Duration(seconds: 5));
    await unmount(tester);
  });

  testWidgets('disabling a preference keeps the scroll position', (
    tester,
  ) async {
    await pumpProfile(tester);
    await openTab(tester, 'Preferencias');
    await settle(tester);
    final offset = await scrollTo(tester, 'Horarios de Visita Preferidos');

    await tester.tap(preferenceOptions('Martes'));
    await settle(tester);
    await tester.tap(find.text('Dar de baja'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Dar de baja'));
    await pumpFrames(tester);

    expect((await preference(tester, 'p-2')).enabled, isFalse);
    expectStillScrolled(tester, offset);
    await tester.pump(const Duration(seconds: 5));
    await unmount(tester);
  });

  group('Visitar ahora never covers an options menu on a Moto G6', () {
    /// The menus fully inside the scroll viewport, and those of them a tap
    /// at their center reaches. A menu cut by the viewport edge counts in
    /// neither: only a fully shown one can be covered by Visitar ahora.
    (int, int) visibleAndReachable(WidgetTester tester, String tooltip) {
      final viewport = tester.getRect(
        find
            .descendant(
              of: find.byType(SingleChildScrollView),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      final menus = find.byTooltip(tooltip);
      var visible = 0;
      var reachable = 0;
      for (var i = 0; i < menus.evaluate().length; i++) {
        final menu = menus.at(i);
        final rect = tester.getRect(menu);
        if (viewport.contains(rect.topLeft) &&
            viewport.contains(rect.bottomRight)) {
          visible++;
          if (menu.hitTestable().evaluate().isNotEmpty) reachable++;
        }
      }
      return (visible, reachable);
    }

    for (final (tab, tooltip) in [
      ('Datos', 'Opciones de dirección'),
      ('Preferencias', 'Opciones de horario'),
    ]) {
      testWidgets('$tooltip in $tab, at rest and scrolled to the end', (
        tester,
      ) async {
        // The test font (Ahem) draws every glyph as a square, much wider than
        // the real one, so the balance cards' header rows overflow here only.
        final onError = FlutterError.onError;
        FlutterError.onError = (details) {
          if (details.exceptionAsString().contains('RenderFlex overflowed')) {
            return;
          }
          onError?.call(details);
        };
        addTearDown(() => FlutterError.onError = onError);

        await pumpProfile(
          tester,
          // A Moto G6 with the 3-button navigation bar.
          physicalSize: const Size(1080, 2160),
          devicePixelRatio: 2.625,
          bottomInset: 48,
        );
        await openTab(tester, tab);
        await settle(tester);

        final position = profileScroll(tester);
        for (final offset in [
          0.0,
          position.maxScrollExtent / 2,
          position.maxScrollExtent,
        ]) {
          position.jumpTo(offset);
          await tester.pump();
          final (visible, reachable) = visibleAndReachable(tester, tooltip);
          if (offset == position.maxScrollExtent) {
            expect(visible, greaterThan(0), reason: 'at the end');
          }
          expect(reachable, visible, reason: 'at offset $offset');
        }

        // The last menu opens its own options, not the visit.
        await tester.tap(find.byTooltip(tooltip).last);
        await settle(tester);
        expect(find.text('Dar de baja'), findsWidgets);

        await tester.pump(const Duration(seconds: 5));
        await unmount(tester);
      });
    }

    testWidgets('a preference menu is on screen at rest', (tester) async {
      final onError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('RenderFlex overflowed')) {
          return;
        }
        onError?.call(details);
      };
      addTearDown(() => FlutterError.onError = onError);
      await pumpProfile(
        tester,
        physicalSize: const Size(1080, 2160),
        devicePixelRatio: 2.625,
        bottomInset: 48,
      );
      await openTab(tester, 'Preferencias');
      await settle(tester);

      // Guards the test above: at rest it really checks a menu.
      final (visible, reachable) = visibleAndReachable(
        tester,
        'Opciones de horario',
      );
      expect(visible, greaterThan(0));
      expect(reachable, visible);

      await tester.pump(const Duration(seconds: 5));
      await unmount(tester);
    });
  });

  testWidgets('Visitar ahora without a route of today says so and stays '
      'on the profile', (tester) async {
    await pumpProfile(tester);

    final button = find.widgetWithText(FilledButton, 'Visitar ahora');
    expect(button.hitTestable(), findsOneWidget);
    await tester.tap(button);
    await settle(tester);

    expect(find.text('No tenés una ruta de hoy para sumarlo.'), findsOneWidget);
    expect(find.byType(CustomerProfileScreen), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await unmount(tester);
  });
}
