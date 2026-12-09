import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/expenses/data/repositories/driver_expense.repository.dart';
import 'package:app/features/expenses/domain/driver_expense_rules.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/expenses/domain/usecases/cancel_driver_expense.usecase.dart';
import 'package:app/features/expenses/domain/usecases/delete_driver_expense.usecase.dart';
import 'package:app/features/expenses/domain/usecases/edit_driver_expense.usecase.dart';
import 'package:app/features/expenses/domain/usecases/register_driver_expense.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

/// S2 (#16): the driver's expenses, validated, queued and editable only
/// until they are pushed.
void main() {
  late AppDatabase db;
  late DriftDriverExpenseRepository repo;
  late DriftPendingChangeRepository queue;
  final now = DateTime(2026, 12, 5, 10, 30);
  var nextId = 0;

  RegisterDriverExpenseUseCase register({bool enabled = true}) =>
      RegisterDriverExpenseUseCase(
        repo: repo,
        transaction: driftTransactionRunner(db),
        enabled: enabled,
        now: () => now,
        newId: () => 'exp-${++nextId}',
      );
  EditDriverExpenseUseCase edit() => EditDriverExpenseUseCase(
    repo: repo,
    transaction: driftTransactionRunner(db),
  );
  DeleteDriverExpenseUseCase delete() => DeleteDriverExpenseUseCase(
    repo: repo,
    transaction: driftTransactionRunner(db),
  );
  CancelDriverExpenseUseCase cancel() => CancelDriverExpenseUseCase(
    repo: repo,
    transaction: driftTransactionRunner(db),
    now: () => now.add(const Duration(hours: 1)),
  );

  setUp(() {
    nextId = 0;
    db = AppDatabase(NativeDatabase.memory());
    repo = DriftDriverExpenseRepository(db);
    queue = DriftPendingChangeRepository(db);
  });
  tearDown(() => db.close());

  Future<List<DriverExpense>> today() => repo.watchDay(now).first;

  /// What the server answered for the push of [id]: it was accepted.
  Future<void> markPushed(String id) async {
    final ids = [
      for (final c in await queue.getPending())
        if (c.entityId == id) c.id,
    ];
    await queue.markSent(ids);
    await repo.linkServerId(id, 900);
  }

  Future<void> expectRejected(
    Future<Object?> Function() action,
    String message,
  ) async {
    final before = await queue.getPending();
    final rows = await db.select(db.driverExpenseTable).get();
    await expectLater(
      action(),
      throwsA(
        isA<ValidationFailure>().having((f) => f.message, 'message', message),
      ),
    );
    expect((await queue.getPending()).map((c) => c.id), [
      for (final c in before) c.id,
    ]);
    expect(await db.select(db.driverExpenseTable).get(), rows);
  }

  group('register', () {
    test('stores a pending expense of today and queues its insert', () async {
      final expense = await register().execute(
        category: ExpenseCategory.cng,
        amount: 5000,
        note: '  Carga completa ',
      );

      expect(expense.id, 'exp-1');
      final listed = await today();
      expect(listed, hasLength(1));
      final stored = listed.single;
      expect(stored.category, ExpenseCategory.cng);
      expect(stored.amount, 5000);
      expect(stored.note, 'Carga completa');
      expect(stored.spentAt, now);
      expect(stored.status, DriverExpenseStatus.pending);
      expect(stored.origin, ExpenseOrigin.driver);
      expect(stored.canEdit, isTrue);
      expect(stored.canCancel, isFalse);
      final pending = await queue.getPending();
      expect(pending, hasLength(1));
      expect(pending.single.entity, PendingEntity.driverExpense);
      expect(pending.single.entityId, 'exp-1');
      expect(pending.single.action, PendingAction.insert);
    });

    test('takes the bounds 1 and 1.000.000 and a blank note as none', () async {
      await register().execute(category: ExpenseCategory.food, amount: 1);
      await register().execute(
        category: ExpenseCategory.oil,
        amount: 1000000,
        note: '   ',
      );

      final listed = await today();
      expect(listed.map((e) => e.amount), containsAll([1, 1000000]));
      expect(listed.map((e) => e.note), everyElement(isNull));
    });

    test('rejects an amount outside 1..1.000.000', () async {
      for (final amount in [0, -5, 1000001]) {
        await expectRejected(
          () =>
              register().execute(category: ExpenseCategory.cng, amount: amount),
          DriverExpenseRules.invalidAmount,
        );
      }
      expect(
        DriverExpenseRules.invalidAmount,
        'El monto debe ser entre \$1 y \$1.000.000, sin centavos.',
      );
    });

    test('requires a note of at least 3 characters for Otro', () async {
      for (final note in [null, '', '  ab  ']) {
        await expectRejected(
          () => register().execute(
            category: ExpenseCategory.other,
            amount: 100,
            note: note,
          ),
          DriverExpenseRules.noteRequired,
        );
      }
      expect(
        DriverExpenseRules.noteRequired,
        'Para "Otro" escribí una nota (al menos 3 caracteres).',
      );
      final ok = await register().execute(
        category: ExpenseCategory.other,
        amount: 100,
        note: 'abc',
      );
      expect(ok.note, 'abc');
    });

    test('rejects a note over 500 characters', () async {
      await expectRejected(
        () => register().execute(
          category: ExpenseCategory.food,
          amount: 100,
          note: 'x' * 501,
        ),
        DriverExpenseRules.noteTooLong,
      );
      expect(
        DriverExpenseRules.noteTooLong,
        'La nota no puede superar los 500 caracteres.',
      );
      final ok = await register().execute(
        category: ExpenseCategory.food,
        amount: 100,
        note: 'x' * 500,
      );
      expect(ok.note, hasLength(500));
    });

    test('with the flag off nothing is stored or queued', () async {
      await expectRejected(
        () => register(
          enabled: false,
        ).execute(category: ExpenseCategory.cng, amount: 100),
        DriverExpenseRules.disabled,
      );
      expect(await today(), isEmpty);
      expect(await queue.getPending(), isEmpty);
    });

    test('the categories read GNC, Aceite, Comida and Otro', () {
      expect(
        {for (final c in ExpenseCategory.values) c.wireName: c.label},
        {'CNG': 'GNC', 'OIL': 'Aceite', 'FOOD': 'Comida', 'OTHER': 'Otro'},
      );
      expect(ExpenseCategory.fromWire('NAFTA'), ExpenseCategory.other);
    });
  });

  group('before the push', () {
    late DriverExpense expense;
    setUp(() async {
      expense = await register().execute(
        category: ExpenseCategory.cng,
        amount: 5000,
      );
    });

    test('an edit changes the row and queues an update', () async {
      await edit().execute(
        id: expense.id,
        category: ExpenseCategory.other,
        amount: 7000,
        note: 'Peaje',
      );

      final stored = (await today()).single;
      expect(stored.category, ExpenseCategory.other);
      expect(stored.amount, 7000);
      expect(stored.note, 'Peaje');
      expect(stored.spentAt, now);
      expect(stored.status, DriverExpenseStatus.pending);
      final pending = await queue.getPending();
      expect(pending.map((c) => (c.entity, c.action)), [
        (PendingEntity.driverExpense, PendingAction.insert),
        (PendingEntity.driverExpense, PendingAction.update),
      ]);
    });

    test('an edit validates like a new expense', () async {
      await expectRejected(
        () => edit().execute(
          id: expense.id,
          category: ExpenseCategory.cng,
          amount: 0,
        ),
        DriverExpenseRules.invalidAmount,
      );
    });

    test('a delete removes the row and its queued changes', () async {
      await delete().execute(expense.id);

      expect(await today(), isEmpty);
      expect(await queue.getPending(), isEmpty);
    });

    test('it cannot be cancelled yet', () async {
      await expectRejected(
        () => cancel().execute(expense.id, reason: 'Me equivoqué'),
        DriverExpenseRules.notPushedYet,
      );
    });
  });

  group('after the push', () {
    late DriverExpense expense;
    setUp(() async {
      expense = await register().execute(
        category: ExpenseCategory.food,
        amount: 3000,
      );
      await markPushed(expense.id);
    });

    test('it is confirmed and only cancellable', () async {
      final stored = (await today()).single;
      expect(stored.status, DriverExpenseStatus.confirmed);
      expect(stored.canEdit, isFalse);
      expect(stored.canCancel, isTrue);
    });

    test('an edit or a delete is refused', () async {
      await expectRejected(
        () => edit().execute(
          id: expense.id,
          category: ExpenseCategory.food,
          amount: 10,
        ),
        DriverExpenseRules.alreadyPushed,
      );
      await expectRejected(
        () => delete().execute(expense.id),
        DriverExpenseRules.alreadyPushed,
      );
      expect(
        DriverExpenseRules.alreadyPushed,
        'Este gasto ya se sincronizó: solo se puede anular.',
      );
    });

    test('a cancel with a reason marks it cancelled and queues the '
        'cancellation', () async {
      await cancel().execute(expense.id, reason: '  Cargado dos veces ');

      final stored = (await today()).single;
      expect(stored.status, DriverExpenseStatus.cancelled);
      expect(stored.cancelledAt, now.add(const Duration(hours: 1)));
      expect(stored.cancellationReason, 'Cargado dos veces');
      expect(stored.canCancel, isFalse);
      final pending = await queue.getPending();
      expect(pending.single.entity, PendingEntity.driverExpenseCancellation);
      expect(pending.single.entityId, expense.id);
    });

    test(
      'a cancel needs a reason of 3..500 characters and only once',
      () async {
        await expectRejected(
          () => cancel().execute(expense.id, reason: ' a '),
          DriverExpenseRules.reasonTooShort,
        );
        await expectRejected(
          () => cancel().execute(expense.id, reason: 'x' * 501),
          DriverExpenseRules.reasonTooLong,
        );
        await cancel().execute(expense.id, reason: 'Error');
        await expectRejected(
          () => cancel().execute(expense.id, reason: 'Otra vez'),
          DriverExpenseRules.alreadyCancelled,
        );
      },
    );
  });

  test('an office expense is read-only on the phone', () async {
    await repo.storeFromServer(
      DriverExpense(
        id: 'office-1',
        category: ExpenseCategory.oil,
        amount: 2500,
        spentAt: now,
        origin: ExpenseOrigin.office,
        status: DriverExpenseStatus.confirmed,
      ),
      serverId: 77,
    );

    final stored = (await today()).single;
    expect(stored.origin, ExpenseOrigin.office);
    expect(stored.canEdit, isFalse);
    expect(stored.canCancel, isFalse);
    await expectRejected(
      () => cancel().execute('office-1', reason: 'No corresponde'),
      DriverExpenseRules.officeReadOnly,
    );
    await expectRejected(
      () => delete().execute('office-1'),
      DriverExpenseRules.officeReadOnly,
    );
  });

  test('an unknown expense is not found', () async {
    await expectLater(
      edit().execute(id: 'nope', category: ExpenseCategory.cng, amount: 1),
      throwsA(isA<NotFoundFailure>()),
    );
  });

  test('the day lists only that day, oldest first', () async {
    await register().execute(category: ExpenseCategory.cng, amount: 1);
    await repo.storeFromServer(
      DriverExpense(
        id: 'yesterday',
        category: ExpenseCategory.oil,
        amount: 2,
        spentAt: now.subtract(const Duration(days: 1)),
        origin: ExpenseOrigin.office,
        status: DriverExpenseStatus.confirmed,
      ),
      serverId: 1,
    );

    expect((await today()).map((e) => e.id), ['exp-1']);
  });
}
