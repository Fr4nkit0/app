import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/rentals/presentation/widgets/end_rental_sheet.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// The subscription and units in favor on the customer card (S12, S13).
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
    for (final (id, name, serverId, rental) in [
      ('water', 'Bidón 20L', 1, false),
      ('rental', 'Alquiler', 3, true),
    ]) {
      await db
          .into(db.productTable)
          .insert(
            ProductTableCompanion.insert(
              productId: drift.Value(id),
              name: name,
              price: 6500,
              isRental: drift.Value(rental),
              serverId: drift.Value(serverId),
            ),
          );
    }
    await db
        .into(db.customerRentalTable)
        .insert(
          CustomerRentalTableCompanion.insert(
            rentalId: const drift.Value('rent-1'),
            customerId: 'cust-1',
            productId: 'rental',
            startedOn: const drift.Value('2026-11-05'),
            nextChargeOn: const drift.Value('2026-12-05'),
            serverId: const drift.Value(80),
          ),
        );
    await db
        .into(db.customerProductCreditTable)
        .insert(
          CustomerProductCreditTableCompanion.insert(
            customerId: 'cust-1',
            productId: 'water',
            balance: const drift.Value(4),
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> pumpProfile(WidgetTester tester, {required bool flag}) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          rentalSubscriptionEnabledProvider.overrideWithValue(flag),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const CustomerProfileScreen(customerId: 'cust-1'),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  testWidgets('with the flag on the card shows the subscription and the '
      'units in favor', (tester) async {
    await pumpProfile(tester, flag: true);

    expect(find.text('Abono activo · próximo cargo 05/12'), findsOneWidget);
    expect(find.text('4 Bidón 20L a favor'), findsOneWidget);
    expect(find.text('Dar de baja el abono'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('with the flag off nothing of it shows', (tester) async {
    await pumpProfile(tester, flag: false);

    expect(find.textContaining('Abono activo'), findsNothing);
    expect(find.textContaining('a favor'), findsNothing);
    expect(find.text('Dar de baja el abono'), findsNothing);
    await unmount(tester);
  });

  testWidgets('ending it asks for a reason, "Otro" needs the text, and the '
      'ending is queued', (tester) async {
    await pumpProfile(tester, flag: true);

    await tester.ensureVisible(find.text('Dar de baja el abono'));
    await tester.tap(find.text('Dar de baja el abono'));
    await settle(tester);

    for (final reason in [
      'Dejó de pagar',
      'Devolvió el dispenser',
      'Se mudó',
      'Otro',
    ]) {
      expect(find.text(reason), findsOneWidget);
    }
    final confirm = find.byKey(EndRentalSheet.confirmKey);
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);

    await tester.tap(find.text('Otro'));
    await tester.pump();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(
      find.byKey(EndRentalSheet.otherFieldKey),
      'Cerró el local',
    );
    await tester.pump();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);

    await tester.tap(confirm);
    await settle(tester);

    final rental = await db.select(db.customerRentalTable).getSingle();
    expect(rental.enabled, isFalse);
    expect(rental.endReason, 'Cerró el local');
    final queued = await DriftPendingChangeRepository(db).getPending();
    expect(queued.single.entity, PendingEntity.customerRentalEnding);
    expect(find.textContaining('Abono activo'), findsNothing);
    await unmount(tester);
  });
}
