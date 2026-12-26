import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/history/data/repositories/history.repository.dart';
import 'package:app/features/history/domain/models/history_entry_type.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/data/repositories/rental_prepayment.repository.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/rentals/domain/rental_prepayment_rules.dart';
import 'package:app/features/rentals/domain/usecases/cancel_rental_prepayment.usecase.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_prepayment.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

/// S6 (#7): whole periods of a rental paid ahead, 1..12, at the rental's
/// current fee (locked), CASH or TRANSFER, cancelled only while no period
/// was used, never touching the customer's balance (D1).
void main() {
  late AppDatabase db;
  late DriftRentalPrepaymentRepository repo;
  late DriftPendingChangeRepository queue;
  final at = DateTime(2026, 12, 7, 10, 30);
  var ids = 0;

  Future<void> seedRental({
    String id = 'r-1',
    int? fee = 43000,
    int quantity = 1,
    int? unitFee,
    String? nextChargeOn = '2026-12-15',
    int? chargeDay = 15,
    bool enabled = true,
  }) => db
      .into(db.customerRentalTable)
      .insert(
        CustomerRentalTableCompanion.insert(
          rentalId: Value(id),
          customerId: 'c-1',
          productId: 'rental',
          startedOn: const Value('2026-11-15'),
          nextChargeOn: Value(nextChargeOn),
          chargeDay: Value(chargeDay),
          fee: Value(fee),
          quantity: Value(quantity),
          unitFee: Value(unitFee),
          enabled: Value(enabled),
          serverId: const Value(80),
        ),
      );

  setUp(() async {
    ids = 0;
    db = AppDatabase(NativeDatabase.memory());
    repo = DriftRentalPrepaymentRepository(db);
    queue = DriftPendingChangeRepository(db);
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const Value('c-1'),
            name: 'Ana',
          ),
        );
    await db
        .into(db.productTable)
        .insert(
          ProductTableCompanion.insert(
            productId: const Value('rental'),
            name: 'Dispenser',
            price: 43000,
          ),
        );
  });
  tearDown(() => db.close());

  RegisterRentalPrepaymentUseCase register({bool enabled = true}) =>
      RegisterRentalPrepaymentUseCase(
        repo: repo,
        rentals: DriftRentalRepository(db),
        transaction: driftTransactionRunner(db),
        enabled: enabled,
        now: () => at,
        newId: () => 'pre-${++ids}',
      );

  CancelRentalPrepaymentUseCase cancelUseCase() =>
      CancelRentalPrepaymentUseCase(
        repo: repo,
        transaction: driftTransactionRunner(db),
        now: () => at.add(const Duration(hours: 1)),
      );

  Future<void> expectFailure(Future<void> Function() action, String message) =>
      expectLater(
        action(),
        throwsA(
          isA<ValidationFailure>().having((f) => f.message, 'message', message),
        ),
      );

  Future<List<RentalPrepayment>> stored() => repo.watchForRental('r-1').first;

  group('rules', () {
    test('the messages are the server\'s', () {
      expect(
        RentalPrepaymentRules.invalidPeriods,
        'Podés adelantar de 1 a 12 cuotas.',
      );
      expect(
        RentalPrepaymentRules.rentalNotChargeable,
        'El alquiler no está activo o no tiene día de cobro.',
      );
      expect(
        RentalPrepaymentRules.amountMismatch(3, 43000),
        r'El monto no coincide con 3 cuotas de $43.000.',
      );
      expect(
        RentalPrepaymentRules.consumed,
        'No se puede anular: ya se usó al menos una cuota adelantada.',
      );
    });

    test('periods 1..12 pass; 0 and 13 are refused', () {
      RentalPrepaymentRules.validatePeriods(1);
      RentalPrepaymentRules.validatePeriods(12);
      for (final p in [0, 13, -1]) {
        expect(
          () => RentalPrepaymentRules.validatePeriods(p),
          throwsA(
            isA<ValidationFailure>().having(
              (f) => f.message,
              'message',
              RentalPrepaymentRules.invalidPeriods,
            ),
          ),
        );
      }
    });

    test('the period fee is the whole fee, else one dispenser × quantity', () {
      CustomerRental rental({int? fee, int? unitFee, int quantity = 1}) =>
          CustomerRental(
            id: 'r',
            customerId: 'c',
            productId: 'p',
            productName: 'D',
            fee: fee,
            unitFee: unitFee,
            quantity: quantity,
          );
      expect(RentalPrepaymentRules.periodFeeOf(rental(fee: 86000)), 86000);
      expect(
        RentalPrepaymentRules.periodFeeOf(rental(unitFee: 43000, quantity: 3)),
        129000,
      );
      expect(RentalPrepaymentRules.periodFeeOf(rental()), null);
    });

    test('the amount must be periods × fee', () {
      expect(RentalPrepaymentRules.amountFor(3, 43000), 129000);
      RentalPrepaymentRules.validateAmount(
        amount: 129000,
        periods: 3,
        periodFee: 43000,
      );
      expect(
        () => RentalPrepaymentRules.validateAmount(
          amount: 100000,
          periods: 3,
          periodFee: 43000,
        ),
        throwsA(
          isA<ValidationFailure>().having(
            (f) => f.message,
            'message',
            r'El monto no coincide con 3 cuotas de $43.000.',
          ),
        ),
      );
    });
  });

  group('register', () {
    test('stores periods × the current fee and queues it, without touching '
        'the balance', () async {
      await seedRental(fee: 86000, quantity: 2, unitFee: 43000);

      final p = await register().execute(
        rentalId: 'r-1',
        periods: 3,
        method: RentalPrepaymentMethod.cash,
        amount: 258000,
        visitId: 'stop-1',
      );

      expect(p.id, 'pre-1');
      expect(p.periods, 3);
      expect(p.periodFee, 86000);
      expect(p.amount, 258000);
      expect(p.method, RentalPrepaymentMethod.cash);
      expect(p.transferDate, isNull);
      expect(p.status, RentalPrepaymentStatus.active);
      expect(p.consumedPeriods, 0);
      final list = await stored();
      expect(list.single.id, 'pre-1');
      expect(list.single.pushed, isFalse);
      expect(list.single.visitId, 'stop-1');
      expect(list.single.recordedAt, at);
      final change = (await queue.getPending()).single;
      expect(change.entity, PendingEntity.rentalPrepayment);
      expect(change.entityId, 'pre-1');
      expect(change.payload?['customerId'], 'c-1');
      // D1: no account entry, no balance.
      expect(await db.select(db.customerAccountEntryTable).get(), isEmpty);
      expect(await db.select(db.customerBalanceTable).get(), isEmpty);
      expect(await db.select(db.paymentTable).get(), isEmpty);
    });

    test('a transfer keeps its date; a cash one drops it', () async {
      await seedRental();

      final t = await register().execute(
        rentalId: 'r-1',
        periods: 1,
        method: RentalPrepaymentMethod.transfer,
        transferDate: DateTime(2026, 12, 5),
      );
      final c = await register().execute(
        rentalId: 'r-1',
        periods: 1,
        method: RentalPrepaymentMethod.cash,
        transferDate: DateTime(2026, 12, 5),
      );

      expect(t.transferDate, DateTime(2026, 12, 5));
      expect(c.transferDate, isNull);
    });

    test(
      'a transfer date after today or over 30 days back is refused',
      () async {
        await seedRental();

        await expectFailure(
          () => register().execute(
            rentalId: 'r-1',
            periods: 1,
            method: RentalPrepaymentMethod.transfer,
            transferDate: DateTime(2026, 12, 8),
          ),
          'La fecha de la transferencia no puede ser posterior al pago.',
        );
        await expectFailure(
          () => register().execute(
            rentalId: 'r-1',
            periods: 1,
            method: RentalPrepaymentMethod.transfer,
            transferDate: DateTime(2026, 11, 6),
          ),
          'La fecha de la transferencia no puede ser de más de 30 días antes '
          'del pago.',
        );
        expect(await stored(), isEmpty);
      },
    );

    test('periods outside 1..12 are refused and nothing is stored', () async {
      await seedRental();

      for (final periods in [0, 13]) {
        await expectFailure(
          () => register().execute(
            rentalId: 'r-1',
            periods: periods,
            method: RentalPrepaymentMethod.cash,
          ),
          'Podés adelantar de 1 a 12 cuotas.',
        );
      }
      expect(await stored(), isEmpty);
      expect(await queue.getPending(), isEmpty);
    });

    test('an ended rental or one without a charge day is refused', () async {
      await seedRental(id: 'ended', enabled: false);
      await seedRental(id: 'undated', nextChargeOn: null, chargeDay: null);

      for (final id in ['ended', 'undated', 'missing']) {
        await expectFailure(
          () => register().execute(
            rentalId: id,
            periods: 1,
            method: RentalPrepaymentMethod.cash,
          ),
          'El alquiler no está activo o no tiene día de cobro.',
        );
      }
      expect(await db.select(db.rentalPrepaymentTable).get(), isEmpty);
    });

    test('an amount that is not periods × the fee is refused', () async {
      await seedRental();

      await expectFailure(
        () => register().execute(
          rentalId: 'r-1',
          periods: 2,
          method: RentalPrepaymentMethod.cash,
          amount: 80000,
        ),
        r'El monto no coincide con 2 cuotas de $43.000.',
      );
      expect(await stored(), isEmpty);
    });

    test('with the flag off nothing is stored or queued', () async {
      await seedRental();

      await expectFailure(
        () => register(enabled: false).execute(
          rentalId: 'r-1',
          periods: 1,
          method: RentalPrepaymentMethod.cash,
        ),
        RentalPrepaymentRules.disabled,
      );
      expect(await stored(), isEmpty);
      expect(await queue.getPending(), isEmpty);
    });
  });

  test('the sync history names it with its amount, for its customer, and '
      'its cancellation', () async {
    await seedRental();
    final p = await register().execute(
      rentalId: 'r-1',
      periods: 2,
      method: RentalPrepaymentMethod.cash,
    );
    await queue.markSent([for (final c in await queue.getPending()) c.id]);
    await repo.linkServerId(p.id, 900);
    await cancelUseCase().execute(p.id, reason: 'Error de carga');

    final entries = await DriftHistoryRepository(db).watchHistory().first;
    final made = entries.singleWhere(
      // Its periods and method (field-test-8 S3).
      (e) =>
          e.description ==
          'Cuotas de alquiler adelantadas · 2 cuotas · Efectivo',
    );
    expect(made.type, HistoryEntryType.payment);
    expect(made.customerId, 'c-1');
    expect(made.customerName, 'Ana');
    expect(made.amount, 86000);
    final cancelled = entries.singleWhere(
      (e) => e.description == 'Adelanto de alquiler anulado',
    );
    expect(cancelled.customerName, 'Ana');
  });

  group('cancel', () {
    test('one not pushed yet leaves the device with its queue entry', () async {
      await seedRental();
      final p = await register().execute(
        rentalId: 'r-1',
        periods: 1,
        method: RentalPrepaymentMethod.cash,
      );

      await cancelUseCase().execute(p.id, reason: 'Me equivoqué');

      expect(await stored(), isEmpty);
      expect(await queue.getPending(), isEmpty);
    });

    test('a pushed one without used periods is cancelled and queued', () async {
      await seedRental();
      final p = await register().execute(
        rentalId: 'r-1',
        periods: 2,
        method: RentalPrepaymentMethod.cash,
      );
      await queue.markSent([for (final c in await queue.getPending()) c.id]);
      await repo.linkServerId(p.id, 900);

      await cancelUseCase().execute(p.id, reason: 'Cliente se arrepintió');

      final cancelled = (await stored()).single;
      expect(cancelled.status, RentalPrepaymentStatus.cancelled);
      expect(cancelled.cancellationReason, 'Cliente se arrepintió');
      expect(cancelled.cancelledAt, at.add(const Duration(hours: 1)));
      expect(cancelled.canCancel, isFalse);
      final change = (await queue.getPending()).single;
      expect(change.entity, PendingEntity.rentalPrepaymentCancellation);
      expect(change.entityId, p.id);
    });

    test('one with a used period is refused and stays active', () async {
      await seedRental();
      await repo.storeFromServer(
        RentalPrepayment(
          id: 'srv-1',
          rentalId: 'r-1',
          customerId: 'c-1',
          periods: 3,
          periodFee: 43000,
          amount: 129000,
          method: RentalPrepaymentMethod.cash,
          recordedAt: at,
          status: RentalPrepaymentStatus.active,
          consumedPeriods: 1,
          pushed: true,
        ),
        serverId: 901,
      );
      expect((await stored()).single.canCancel, isFalse);

      await expectFailure(
        () => cancelUseCase().execute('srv-1', reason: 'Error'),
        'No se puede anular: ya se usó al menos una cuota adelantada.',
      );
      expect((await stored()).single.status, RentalPrepaymentStatus.active);
      expect(await queue.getPending(), isEmpty);
    });

    test('a reason shorter than 3 characters is refused', () async {
      await seedRental();
      final p = await register().execute(
        rentalId: 'r-1',
        periods: 1,
        method: RentalPrepaymentMethod.cash,
      );
      await queue.markSent([for (final c in await queue.getPending()) c.id]);
      await repo.linkServerId(p.id, 900);

      await expectFailure(
        () => cancelUseCase().execute(p.id, reason: ' a '),
        RentalPrepaymentRules.reasonTooShort,
      );
      expect((await stored()).single.status, RentalPrepaymentStatus.active);
    });
  });
}
