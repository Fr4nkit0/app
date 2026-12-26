import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/data/repositories/drift.customer_agreement.repository.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/data/repositories/rental_prepayment.repository.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/rentals/domain/rental_fee.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_prepayment.usecase.dart';
import 'package:app/features/rentals/presentation/widgets/customer_rental_section.dart';
import 'package:app/features/rentals/presentation/widgets/rental_prepayment_sheet.dart';
import 'package:app/features/rentals/presentation/widgets/visit_rental_section.dart';

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// Field test 7, S3: the rental fee is the customer's price for the rental
/// product today (agreement in force, else list price) × the dispensers, as
/// the server computes it; the stored fee only when it cannot be priced.
void main() {
  final now = DateTime(2026, 12, 7, 10);

  Future<AppDatabase> seeded({
    int listPrice = 43000,
    int quantity = 1,
    int? storedFee = 43000,
    int? unitFee,
    bool productEnabled = true,
  }) async {
    final db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('cust-1'),
            name: 'Sanatorio',
            serverId: const drift.Value(10),
          ),
        );
    await db
        .into(db.productTable)
        .insert(
          ProductTableCompanion.insert(
            productId: const drift.Value('rental'),
            name: 'Alquiler',
            price: listPrice,
            isRental: const drift.Value(true),
            enabled: drift.Value(productEnabled),
            serverId: const drift.Value(3),
          ),
        );
    await db
        .into(db.customerRentalTable)
        .insert(
          CustomerRentalTableCompanion.insert(
            rentalId: const drift.Value('rent-1'),
            customerId: 'cust-1',
            productId: 'rental',
            startedOn: const drift.Value('2026-11-05'),
            nextChargeOn: const drift.Value('2026-12-05'),
            chargeDay: const drift.Value(5),
            fee: drift.Value(storedFee),
            quantity: drift.Value(quantity),
            unitFee: drift.Value(unitFee),
            serverId: const drift.Value(80),
          ),
        );
    return db;
  }

  Future<String> agree(AppDatabase db, int unitPrice) =>
      DriftCustomerAgreementRepository(db, now: () => now).create(
        customerId: 'cust-1',
        productId: 'rental',
        unitPrice: unitPrice,
        validFrom: '2026-12-01',
      );

  group('the Alquiler tab', () {
    Future<void> pump(WidgetTester tester, AppDatabase db) async {
      tester.view.physicalSize = const Size(1080, 2600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => now),
            rentalPrepaymentsEnabledProvider.overrideWithValue(true),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: const Scaffold(
              body: SingleChildScrollView(
                child: CustomerRentalSection(customerId: 'cust-1'),
              ),
            ),
          ),
        ),
      );
      await settle(tester);
    }

    Future<void> unmount(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    }

    testWidgets('without an agreement the cuota is the list price', (
      tester,
    ) async {
      final db = await tester.runAsync(() => seeded(storedFee: 40000));
      addTearDown(db!.close);

      await pump(tester, db);

      expect(find.text(r'Cuota $43.000'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('creating an agreement changes the cuota at once; deleting '
        'it goes back to the list price', (tester) async {
      final db = await tester.runAsync(() => seeded());
      addTearDown(db!.close);
      await pump(tester, db);
      expect(find.text(r'Cuota $43.000'), findsOneWidget);

      final id = await tester.runAsync(() => agree(db, 50000));
      await settle(tester);

      expect(find.text(r'Cuota $50.000'), findsOneWidget);
      expect(find.text(r'Cuota $43.000'), findsNothing);

      await tester.runAsync(
        () => DriftCustomerAgreementRepository(db).deleteUnsynced(id!),
      );
      await settle(tester);

      expect(find.text(r'Cuota $43.000'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('with several dispensers it is the agreed price × quantity', (
      tester,
    ) async {
      final db = await tester.runAsync(
        () => seeded(quantity: 2, storedFee: 86000, unitFee: 43000),
      );
      addTearDown(db!.close);
      await tester.runAsync(() => agree(db, 50000));

      await pump(tester, db);

      expect(find.text(r'2 dispensers · Cuota $100.000'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('a rental product that cannot be priced keeps the stored '
        'fee', (tester) async {
      final db = await tester.runAsync(
        () => seeded(productEnabled: false, storedFee: 41000),
      );
      addTearDown(db!.close);

      await pump(tester, db);

      expect(find.text(r'Cuota $41.000'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('"Adelantar cuotas" charges the agreed fee', (tester) async {
      final db = await tester.runAsync(() => seeded());
      addTearDown(db!.close);
      await pump(tester, db);
      await tester.runAsync(() => agree(db, 50000));
      await settle(tester);

      await tester.tap(find.text('Adelantar cuotas'));
      await tester.pumpAndSettle();
      expect(find.text(r'Cuota $50.000'), findsWidgets);
      await tester.tap(find.byKey(RentalPrepaymentSheet.periodsMoreKey));
      await tester.pump();
      expect(find.text(r'Total $100.000'), findsOneWidget);
      await tester.tap(find.byKey(RentalPrepaymentSheet.confirmKey));
      await tester.pumpAndSettle();
      await settle(tester);

      final rows = await tester.runAsync(
        () => db.select(db.rentalPrepaymentTable).get(),
      );
      expect(rows!.single.periods, 2);
      expect(rows.single.periodFee, 50000);
      expect(rows.single.amount, 100000);
      expect(find.text(r'2 cuotas · $100.000 · Efectivo'), findsOneWidget);
      await unmount(tester);
    });
  });

  testWidgets('on the visit "Adelantar cuotas" offers the agreed fee', (
    tester,
  ) async {
    final db = await tester.runAsync(() => seeded());
    addTearDown(db!.close);
    await tester.runAsync(() => agree(db, 50000));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          rentalPrepaymentsEnabledProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: VisitRentalSection(
              customer: Customer(
                id: 'cust-1',
                name: 'Sanatorio',
                addresses: const [],
                preferences: const [],
              ),
              debt: 0,
              visitId: 'stop-1',
              isDone: false,
            ),
          ),
        ),
      ),
    );
    await settle(tester);

    await tester.tap(find.text('Adelantar cuotas'));
    await tester.pumpAndSettle();

    expect(find.text(r'Cuota $50.000'), findsOneWidget);
    expect(find.text(r'Total $50.000'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await settle(tester);
  });

  group('the prepayment use case', () {
    late AppDatabase db;

    RegisterRentalPrepaymentUseCase register() =>
        RegisterRentalPrepaymentUseCase(
          repo: DriftRentalPrepaymentRepository(db),
          rentals: DriftRentalRepository(db),
          fees: RentalFeeResolver(
            products: DriftProductRepository(db),
            now: () => now,
          ),
          transaction: driftTransactionRunner(db),
          enabled: true,
          now: () => now,
          newId: () => 'pre-1',
        );

    tearDown(() => db.close());

    test('with an agreement the amount is checked against the agreed '
        'fee', () async {
      db = await seeded();
      await agree(db, 50000);

      await expectLater(
        register().execute(
          rentalId: 'rent-1',
          periods: 2,
          method: RentalPrepaymentMethod.cash,
          amount: 86000,
        ),
        throwsA(
          isA<ValidationFailure>().having(
            (f) => f.message,
            'message',
            r'El monto no coincide con 2 cuotas de $50.000.',
          ),
        ),
      );
      expect(await db.select(db.rentalPrepaymentTable).get(), isEmpty);

      final prepayment = await register().execute(
        rentalId: 'rent-1',
        periods: 2,
        method: RentalPrepaymentMethod.cash,
        amount: 100000,
      );
      expect(prepayment.periodFee, 50000);
      expect(prepayment.amount, 100000);
    });

    test('without an agreement the list price × quantity is the fee', () async {
      db = await seeded(quantity: 2, storedFee: 80000, unitFee: 40000);

      final prepayment = await register().execute(
        rentalId: 'rent-1',
        periods: 1,
        method: RentalPrepaymentMethod.cash,
        amount: 86000,
      );
      expect(prepayment.periodFee, 86000);
    });

    test(
      'a product that cannot be priced falls back to the stored fee',
      () async {
        db = await seeded(productEnabled: false, storedFee: 41000);

        final prepayment = await register().execute(
          rentalId: 'rent-1',
          periods: 1,
          method: RentalPrepaymentMethod.cash,
          amount: 41000,
        );
        expect(prepayment.periodFee, 41000);
      },
    );
  });
}
