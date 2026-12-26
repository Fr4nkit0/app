import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/payments/presentation/widgets/transfer_date_field.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/rentals/domain/rental_due_dates.dart';
import 'package:app/features/rentals/presentation/widgets/customer_rental_section.dart';
import 'package:app/features/rentals/presentation/widgets/rental_prepayment_panel.dart';
import 'package:app/features/rentals/presentation/widgets/rental_prepayment_sheet.dart';
import 'package:app/features/rentals/presentation/widgets/rental_subscription_card.dart';
import 'package:app/features/rentals/presentation/widgets/visit_rental_section.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// Every text as painted (its own style merged with the inherited one) is
/// at least 12; the harness' "open" button is not checked.
void expectFontFloor(WidgetTester tester) {
  for (final text in tester.widgetList<Text>(find.byType(Text))) {
    if (text.data == 'open') continue;
    final paragraph = tester.renderObject<RenderParagraph>(find.byWidget(text));
    // Without a size the engine paints the default 14.
    expect(
      paragraph.text.style?.fontSize ?? 14.0,
      greaterThanOrEqualTo(12),
      reason: text.data,
    );
  }
}

/// S6 (#7): "Pagado hasta" / "Próximo vencimiento" on the rental, the
/// "Adelantar cuotas" sheet and the list with "Anular"; D5 negative units
/// read "Debe N bidones".
void main() {
  final now = DateTime(2026, 12, 7, 10);

  RentalPrepayment prepayment({
    String id = 'p-1',
    int periods = 3,
    int consumed = 0,
    RentalPrepaymentStatus status = RentalPrepaymentStatus.active,
    RentalPrepaymentMethod method = RentalPrepaymentMethod.cash,
    bool pushed = true,
  }) => RentalPrepayment(
    id: id,
    rentalId: 'rent-1',
    customerId: 'cust-1',
    periods: periods,
    periodFee: 43000,
    amount: periods * 43000,
    method: method,
    recordedAt: now,
    status: status,
    consumedPeriods: consumed,
    pushed: pushed,
  );

  group('the panel', () {
    Future<void> pump(
      WidgetTester tester, {
      RentalDueDates dueDates = const RentalDueDates(
        paidUntil: '2027-03-04',
        nextDue: '2027-03-05',
      ),
      List<RentalPrepayment> prepayments = const [],
      VoidCallback? onPrepay,
      ValueChanged<RentalPrepayment>? onCancel,
    }) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: RentalPrepaymentPanel(
            dueDates: dueDates,
            prepayments: prepayments,
            onPrepay: onPrepay,
            onCancel: onCancel,
          ),
        ),
      ),
    );

    testWidgets('shows "Pagado hasta" and "Próximo vencimiento"', (
      tester,
    ) async {
      await pump(tester);

      expect(find.text('Pagado hasta 04/03'), findsOneWidget);
      expect(find.text('Próximo vencimiento 05/03'), findsOneWidget);
    });

    testWidgets('without a paid until neither date shows', (tester) async {
      await pump(
        tester,
        dueDates: const RentalDueDates(paidUntil: null, nextDue: '2026-12-05'),
      );

      expect(find.textContaining('Pagado hasta'), findsNothing);
      expect(find.textContaining('Próximo vencimiento'), findsNothing);
    });

    testWidgets('lists the prepayments with "Anular" only while unconsumed', (
      tester,
    ) async {
      final cancelled = <String>[];
      await pump(
        tester,
        onPrepay: () {},
        onCancel: (p) => cancelled.add(p.id),
        prepayments: [
          prepayment(),
          prepayment(id: 'p-2', periods: 1, consumed: 1),
          prepayment(
            id: 'p-3',
            periods: 2,
            status: RentalPrepaymentStatus.cancelled,
            method: RentalPrepaymentMethod.transfer,
          ),
        ],
      );

      expect(find.text('Adelantar cuotas'), findsOneWidget);
      expect(find.text(r'3 cuotas · $129.000 · Efectivo'), findsOneWidget);
      expect(find.text(r'1 cuota · $43.000 · Efectivo'), findsOneWidget);
      expect(find.text('1 de 1 usada'), findsOneWidget);
      expect(find.text(r'2 cuotas · $86.000 · Transferencia'), findsOneWidget);
      expect(find.text('Anulado'), findsOneWidget);
      expect(find.text('Anular'), findsOneWidget);
      await tester.tap(find.text('Anular'));
      expect(cancelled, ['p-1']);
      expectFontFloor(tester);
    });
  });

  group('the sheet', () {
    RentalDueDates coverageFor(int periods) =>
        const RentalDueDates(paidUntil: '2027-01-04', nextDue: '2027-01-05');

    Future<void> open(
      WidgetTester tester, {
      bool showTransferDate = true,
      void Function(RentalPrepaymentRequest)? onSubmit,
    }) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showRentalPrepaymentSheet(
                  context,
                  periodFee: 43000,
                  today: now,
                  showTransferDate: showTransferDate,
                  coverageFor: coverageFor,
                  onSubmit: (r) async => onSubmit?.call(r),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('1 period by default, the fee and the total follow the '
        'stepper up to 12', (tester) async {
      await open(tester);

      expect(find.text('Adelantar cuotas'), findsWidgets);
      expect(find.text(r'Cuota $43.000'), findsOneWidget);
      expect(find.text(r'Total $43.000'), findsOneWidget);
      final count = find.byKey(RentalPrepaymentSheet.periodsCountKey);
      expect(tester.widget<Text>(count).data, '1');
      final fewer = tester.widget<IconButton>(
        find.byKey(RentalPrepaymentSheet.periodsFewerKey),
      );
      expect(fewer.onPressed, isNull);

      await tester.tap(find.byKey(RentalPrepaymentSheet.periodsMoreKey));
      await tester.pump();
      await tester.tap(find.byKey(RentalPrepaymentSheet.periodsMoreKey));
      await tester.pump();
      expect(find.text(r'Total $129.000'), findsOneWidget);

      for (var i = 0; i < 12; i++) {
        await tester.tap(find.byKey(RentalPrepaymentSheet.periodsMoreKey));
        await tester.pump();
      }
      expect(tester.widget<Text>(count).data, '12');
      expect(
        tester
            .widget<IconButton>(
              find.byKey(RentalPrepaymentSheet.periodsMoreKey),
            )
            .onPressed,
        isNull,
      );
      expect(find.text(r'Total $516.000'), findsOneWidget);
      expectFontFloor(tester);
    });

    testWidgets('the transfer date shows only on Transferencia with the '
        'flag on, and the choice comes back', (tester) async {
      RentalPrepaymentRequest? choice;
      await open(tester, onSubmit: (r) => choice = r);

      expect(find.byKey(TransferDateField.fieldKey), findsNothing);
      await tester.tap(find.text('Transferencia'));
      await tester.pump();
      expect(find.byKey(TransferDateField.fieldKey), findsOneWidget);
      await tester.tap(find.byKey(RentalPrepaymentSheet.periodsMoreKey));
      await tester.pump();
      await tester.tap(find.byKey(RentalPrepaymentSheet.confirmKey));
      await tester.pumpAndSettle();

      expect(choice?.periods, 2);
      expect(choice?.method, RentalPrepaymentMethod.transfer);
      expect(choice?.transferDate, DateTime(2026, 12, 7));
    });

    testWidgets('with the transfer date flag off there is no date field', (
      tester,
    ) async {
      await open(tester, showTransferDate: false);
      await tester.tap(find.text('Transferencia'));
      await tester.pump();

      expect(find.byKey(TransferDateField.fieldKey), findsNothing);
    });
  });

  group('on the profile', () {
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
      await db
          .into(db.productTable)
          .insert(
            ProductTableCompanion.insert(
              productId: const drift.Value('rental'),
              name: 'Alquiler',
              price: 43000,
              isRental: const drift.Value(true),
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
              fee: const drift.Value(43000),
              serverId: const drift.Value(80),
            ),
          );
    });
    tearDown(() => db.close());

    Future<void> pump(WidgetTester tester, {required bool enabled}) async {
      tester.view.physicalSize = const Size(1080, 2600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => now),
            rentalPrepaymentsEnabledProvider.overrideWithValue(enabled),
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

    testWidgets('prepaying 3 periods shows the optimistic paid until and '
        'the list; "Anular" before the push removes it', (tester) async {
      await pump(tester, enabled: true);

      expect(find.textContaining('Pagado hasta'), findsNothing);
      await tester.tap(find.text('Adelantar cuotas'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(RentalPrepaymentSheet.periodsMoreKey));
      await tester.pump();
      await tester.tap(find.byKey(RentalPrepaymentSheet.periodsMoreKey));
      await tester.pump();
      await tester.tap(find.byKey(RentalPrepaymentSheet.confirmKey));
      await tester.pumpAndSettle();
      await settle(tester);

      final rows = await tester.runAsync(
        () => db.select(db.rentalPrepaymentTable).get(),
      );
      expect(rows!.single.periods, 3);
      expect(rows.single.amount, 129000);
      // Next charge 05/12 + 3 months = 05/03, minus a day.
      expect(find.text('Pagado hasta 04/03'), findsOneWidget);
      expect(find.text('Próximo vencimiento 05/03'), findsOneWidget);
      expect(find.text(r'3 cuotas · $129.000 · Efectivo'), findsOneWidget);
      // D1: the balance is untouched.
      final balances = await tester.runAsync(
        () => db.select(db.customerBalanceTable).get(),
      );
      expect(balances, isEmpty);

      await tester.tap(find.text('Anular'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(RentalPrepaymentPanel.cancelReasonKey),
        'Me equivoqué',
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Anular adelanto'));
      await tester.pumpAndSettle();
      await settle(tester);

      expect(find.textContaining('Pagado hasta'), findsNothing);
      final left = await tester.runAsync(
        () => DriftPendingChangeRepository(db).getPending(),
      );
      expect(left, isEmpty);
      await unmount(tester);
    });

    testWidgets('a Mixto prepayment from the profile stores both parts, '
        'closes the sheet and lists them (field test 8, S4)', (tester) async {
      await pump(tester, enabled: true);

      await tester.tap(find.text('Adelantar cuotas'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(RentalPrepaymentSheet.periodsMoreKey));
      await tester.pump();
      expect(
        find.text('Pagado hasta 04/02 · Próximo vencimiento 05/02'),
        findsOneWidget,
      );
      await tester.tap(
        find.byKey(
          RentalPrepaymentSheet.methodKey(RentalPrepaymentMethod.mixed),
        ),
      );
      await tester.pump();
      await tester.enterText(
        find.byKey(RentalPrepaymentSheet.cashKey),
        '50.000',
      );
      await tester.enterText(
        find.byKey(RentalPrepaymentSheet.transferKey),
        '36.000',
      );
      await tester.pump();
      await tester.tap(find.byKey(RentalPrepaymentSheet.confirmKey));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
      await settle(tester);

      expect(find.byType(RentalPrepaymentSheet), findsNothing);
      final row = (await tester.runAsync(
        () => db.select(db.rentalPrepaymentTable).getSingle(),
      ))!;
      expect(
        [row.paymentMethod, row.amount, row.cashAmount, row.transferAmount],
        ['MIXED', 86000, 50000, 36000],
      );
      expect(
        find.text(
          r'2 cuotas · $86.000 · Mixto (Efectivo $50.000 + '
          r'Transferencia $36.000)',
        ),
        findsOneWidget,
      );
      await unmount(tester);
    });

    testWidgets('with the flag off there is nothing of it', (tester) async {
      await db
          .into(db.rentalPrepaymentTable)
          .insert(
            RentalPrepaymentTableCompanion.insert(
              prepaymentId: const drift.Value('p-1'),
              rentalId: 'rent-1',
              customerId: 'cust-1',
              periods: 1,
              periodFee: 43000,
              amount: 43000,
              paymentMethod: 'CASH',
              recordedAt: now,
            ),
          );
      await pump(tester, enabled: false);

      expect(find.text('Adelantar cuotas'), findsNothing);
      expect(find.textContaining('Pagado hasta'), findsNothing);
      expect(find.textContaining('cuota ·'), findsNothing);
      await unmount(tester);
    });
  });

  group('on the visit', () {
    Future<AppDatabase> seeded() async {
      final db = AppDatabase(NativeDatabase.memory());
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: const drift.Value('cust-1'),
              name: 'Sanatorio',
            ),
          );
      await db
          .into(db.productTable)
          .insert(
            ProductTableCompanion.insert(
              productId: const drift.Value('rental'),
              name: 'Alquiler',
              price: 43000,
            ),
          );
      await db
          .into(db.customerRentalTable)
          .insert(
            CustomerRentalTableCompanion.insert(
              rentalId: const drift.Value('rent-1'),
              customerId: 'cust-1',
              productId: 'rental',
              nextChargeOn: const drift.Value('2026-12-05'),
              chargeDay: const drift.Value(5),
              fee: const drift.Value(43000),
              prepaidPeriods: const drift.Value(2),
              paidUntil: const drift.Value('2027-02-04'),
              nextDueOn: const drift.Value('2027-02-05'),
            ),
          );
      return db;
    }

    Future<void> pump(
      WidgetTester tester,
      AppDatabase db, {
      required bool enabled,
      bool isDone = false,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => now),
            rentalPrepaymentsEnabledProvider.overrideWithValue(enabled),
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
                isDone: isDone,
              ),
            ),
          ),
        ),
      );
      await settle(tester);
    }

    testWidgets('shows the server\'s paid until and "Adelantar cuotas" with '
        'the flag on; a closed visit hides the action', (tester) async {
      final db = await tester.runAsync(seeded);
      addTearDown(db!.close);

      await pump(tester, db, enabled: true);
      expect(find.text('Pagado hasta 04/02'), findsOneWidget);
      expect(find.text('Próximo vencimiento 05/02'), findsOneWidget);
      expect(find.text('Adelantar cuotas'), findsOneWidget);

      await pump(tester, db, enabled: true, isDone: true);
      expect(find.text('Pagado hasta 04/02'), findsOneWidget);
      expect(find.text('Adelantar cuotas'), findsNothing);

      await pump(tester, db, enabled: false);
      expect(find.textContaining('Pagado hasta'), findsNothing);
      expect(find.text('Adelantar cuotas'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    });
  });

  group('D5: negative units read "Debe N bidones"', () {
    testWidgets('on the rental card', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: RentalSubscriptionCard(
              rentals: const [
                CustomerRental(
                  id: 'rent-1',
                  customerId: 'cust-1',
                  productId: 'rental',
                  productName: 'Alquiler',
                  nextChargeOn: '2026-12-05',
                ),
              ],
              units: const [
                UnitsInFavor(
                  productId: 'water',
                  productName: 'Bidón',
                  units: -2,
                ),
              ],
              onEnd: (_) {},
            ),
          ),
        ),
      );

      expect(find.text('Debe 2 bidones'), findsOneWidget);
    });

    testWidgets('on the visit summary', (tester) async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: const drift.Value('cust-1'),
              name: 'Sanatorio',
            ),
          );
      for (final id in ['rental', 'water']) {
        await db
            .into(db.productTable)
            .insert(
              ProductTableCompanion.insert(
                productId: drift.Value(id),
                name: id,
                price: 100,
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
              nextChargeOn: const drift.Value('2026-12-05'),
            ),
          );
      await db
          .into(db.customerProductCreditTable)
          .insert(
            CustomerProductCreditTableCompanion.insert(
              customerId: 'cust-1',
              productId: 'water',
              balance: const drift.Value(-2),
            ),
          );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => now),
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

      expect(find.text('Alquiler · Debe 2 bidones'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await settle(tester);
    });
  });
}
