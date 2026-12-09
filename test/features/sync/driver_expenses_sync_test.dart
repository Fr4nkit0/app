import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/expenses/data/repositories/driver_expense.repository.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/expenses/domain/usecases/cancel_driver_expense.usecase.dart';
import 'package:app/features/expenses/domain/usecases/register_driver_expense.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/pull/pull_applier.dart' show dateOnly;
import 'package:app/features/sync/push/driver_expense_cancellation_pusher.dart';
import 'package:app/features/sync/push/driver_expense_pusher.dart';
import 'package:app/features/sync/push/payment_cancellation_pusher.dart';
import 'package:app/features/sync/push/payment_pusher.dart';
import 'package:app/features/sync/push/sale_cancellation_pusher.dart'
    show cancellationUuid;
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';

typedef Json = Map<String, dynamic>;

/// S2 (#16): `driver_expenses` and `driver_expense_cancellations` pushed
/// after the payments only with the flag on; the bootstrap and the pull
/// bring the day's expenses and the office's ones back.
void main() {
  late AppDatabase db;
  late DriftDriverExpenseRepository repo;
  late DriftPendingChangeRepository queue;
  final now = DateTime.now();
  final spentAt = DateTime(now.year, now.month, now.day, 9, 15);
  final today = dateOnly(now);
  var ids = 0;

  setUp(() {
    ids = 0;
    db = AppDatabase(NativeDatabase.memory());
    repo = DriftDriverExpenseRepository(db);
    queue = DriftPendingChangeRepository(db);
  });
  tearDown(() => db.close());

  Future<DriverExpense> spend(
    ExpenseCategory category,
    int amount, {
    String? note,
  }) => RegisterDriverExpenseUseCase(
    repo: repo,
    transaction: driftTransactionRunner(db),
    enabled: true,
    now: () => spentAt,
    newId: () => 'exp-${++ids}',
  ).execute(category: category, amount: amount, note: note);

  Future<void> cancel(String id, String reason) => CancelDriverExpenseUseCase(
    repo: repo,
    transaction: driftTransactionRunner(db),
    now: () => spentAt.add(const Duration(hours: 2)),
  ).execute(id, reason: reason);

  group('push', () {
    final pushed = <Json>[];
    late Json Function(String entity, Json record) answer;

    Dio dio() =>
        Dio(BaseOptions(baseUrl: 'https://api.example.test'))
          ..httpClientAdapter = FakeHttpAdapter((options) {
            final body = Map<String, dynamic>.from(options.data as Map);
            pushed.add(body);
            return FakeHttpAdapter.json(200, {
              'data': {
                for (final MapEntry(:key, :value) in body.entries)
                  key: [
                    for (final r in value as List)
                      answer(key, Map<String, dynamic>.from(r as Map)),
                  ],
              },
              'message': null,
            });
          });

    SyncEngine engine({required bool driverExpenses}) {
      final client = dio();
      return SyncEngine(
        dio: client,
        db: db,
        sync: SyncService(client, db),
        now: () => spentAt,
        driverExpenses: driverExpenses,
      );
    }

    setUp(() {
      pushed.clear();
      var serverIds = 500;
      answer = (_, r) => {
        'uuid': r['uuid'],
        'status': 'accepted',
        'server_id': ++serverIds,
      };
    });

    test('with the flag on an expense travels as driver_expenses and turns '
        'confirmed', () async {
      await spend(ExpenseCategory.cng, 5000, note: 'Carga');
      await spend(ExpenseCategory.other, 1200, note: 'Peaje');

      await engine(driverExpenses: true).push();

      expect(pushed, hasLength(1));
      expect(pushed.single['driver_expenses'], [
        {
          'uuid': 'exp-1',
          'category': 'CNG',
          'amount': 5000,
          'note': 'Carga',
          'spent_at': spentAt.toUtc().toIso8601String(),
        },
        {
          'uuid': 'exp-2',
          'category': 'OTHER',
          'amount': 1200,
          'note': 'Peaje',
          'spent_at': spentAt.toUtc().toIso8601String(),
        },
      ]);
      expect(await queue.getPending(), isEmpty);
      final stored = await repo.watchDay(spentAt).first;
      expect(stored.map((e) => e.status), [
        DriverExpenseStatus.confirmed,
        DriverExpenseStatus.confirmed,
      ]);
      final rows = await db.select(db.driverExpenseTable).get();
      expect(rows.map((r) => r.serverId), [501, 502]);
    });

    test('an edit before the push travels once with the last values', () async {
      final expense = await spend(ExpenseCategory.food, 100);
      await repo.update(
        expense.copyWith(category: ExpenseCategory.oil, amount: 900),
      );

      await engine(driverExpenses: true).push();

      expect(pushed.single['driver_expenses'], [
        {
          'uuid': 'exp-1',
          'category': 'OIL',
          'amount': 900,
          'note': null,
          'spent_at': spentAt.toUtc().toIso8601String(),
        },
      ]);
      expect(await queue.getPending(), isEmpty);
    });

    test('a cancellation after the push travels as '
        'driver_expense_cancellations', () async {
      await spend(ExpenseCategory.cng, 5000);
      await engine(driverExpenses: true).push();
      await cancel('exp-1', 'Cargado dos veces');
      final changeId = (await queue.getPending()).single.id;

      await engine(driverExpenses: true).push();

      final uuid = cancellationUuid('driver_expense', 'exp-1', changeId);
      expect(pushed.last, {
        'driver_expense_cancellations': [
          {
            'uuid': uuid,
            'driver_expense_uuid': 'exp-1',
            'cancelled_at': spentAt
                .add(const Duration(hours: 2))
                .toUtc()
                .toIso8601String(),
            'reason': 'Cargado dos veces',
          },
        ],
      });
      expect(await queue.getPending(), isEmpty);
      final stored = (await repo.watchDay(spentAt).first).single;
      expect(stored.status, DriverExpenseStatus.cancelled);
    });

    test('a rejected cancellation is taken back', () async {
      await spend(ExpenseCategory.cng, 5000);
      await engine(driverExpenses: true).push();
      await cancel('exp-1', 'Error');
      answer = (_, r) => {
        'uuid': r['uuid'],
        'status': 'rejected',
        'error': 'Ya rendido.',
      };

      await engine(driverExpenses: true).push();

      final stored = (await repo.watchDay(spentAt).first).single;
      expect(stored.status, DriverExpenseStatus.confirmed);
      expect(stored.cancelledAt, isNull);
      expect((await queue.getRejected()).single.rejectionReason, 'Ya rendido.');
    });

    test('a rejected expense leaves the day and keeps its reason', () async {
      await spend(ExpenseCategory.cng, 5000);
      answer = (_, r) => {
        'uuid': r['uuid'],
        'status': 'rejected',
        'error': 'Fuera de la ventana de 3 días.',
      };

      await engine(driverExpenses: true).push();

      expect(await repo.watchDay(spentAt).first, isEmpty);
      final rejected = (await queue.getRejected()).single;
      expect(rejected.entity, PendingEntity.driverExpense);
      expect(rejected.rejectionReason, 'Fuera de la ventana de 3 días.');
    });

    test('with the flag off nothing about expenses is pushed', () async {
      // Queued while the flag was on in another build.
      await spend(ExpenseCategory.cng, 5000);

      await engine(driverExpenses: false).push();

      expect(pushed, isEmpty);
      expect(
        (await queue.getPending()).single.entity,
        PendingEntity.driverExpense,
      );
    });

    test('the expense pushers come right after their payment pushers and '
        'only with the flag on', () {
      final on = SyncEngine.defaultPushers(db, driverExpenses: true);
      final off = SyncEngine.defaultPushers(db);

      int at<T>(List<Object> pushers) => pushers.indexWhere((p) => p is T);
      expect(at<DriverExpensePusher>(on), at<PaymentPusher>(on) + 1);
      expect(
        at<DriverExpenseCancellationPusher>(on),
        at<PaymentCancellationPusher>(on) + 1,
      );
      expect(
        on.whereType<DriverExpensePusher>().single.wireKey,
        'driver_expenses',
      );
      expect(
        on.whereType<DriverExpenseCancellationPusher>().single.wireKey,
        'driver_expense_cancellations',
      );
      expect(off.whereType<DriverExpensePusher>(), isEmpty);
      expect(off.whereType<DriverExpenseCancellationPusher>(), isEmpty);
    });
  });

  group('download', () {
    late Json bootstrap;
    late Json pull;

    Json expenseRow(
      int id,
      String uuid, {
      String category = 'CNG',
      Object amount = '1500.00',
      String? note,
      String status = 'CONFIRMED',
      String? cancelledAt,
      String? origin,
    }) => {
      'id': id,
      'uuid': uuid,
      'category': category,
      'amount': amount,
      'note': note,
      'spent_at': '${today}T12:00:00.000000Z',
      'route_id': 7,
      'status': status,
      'cancelled_at': cancelledAt,
      'origin': ?origin,
    };

    Json day({List<Json>? expenses}) => {
      'data': {
        'customers': const [],
        'container_types': const [],
        'payment_methods': const [],
        'visits': const [],
        'sales': const [],
        'payments': const [],
        'container_movements': const [],
        'driver_expenses': ?expenses,
        'server_time': '${today}T12:30:00+00:00',
      },
      'message': null,
    };

    Json page(Map<String, List<Json>> rows) => {
      'data': rows,
      'meta': {
        'page': 1,
        'per_page': 200,
        'is_last_page': true,
        'until': '${today}T13:00:00+00:00',
        'cursor': '${today}T12:59:55+00:00',
      },
      'message': null,
    };

    SyncService service({bool driverExpenses = true}) => SyncService(
      Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..httpClientAdapter = FakeHttpAdapter(
          (options) => FakeHttpAdapter.json(
            200,
            options.path == '/sync/bootstrap' ? bootstrap : pull,
          ),
        ),
      db,
      today: () => now,
      driverExpenses: driverExpenses,
    );

    Future<Map<String, DriverExpense>> stored() async => {
      for (final e in await repo.watchDay(now).first) e.id: e,
    };

    test('the bootstrap stores the day with its office and cancelled '
        'expenses and links the driver\'s own', () async {
      final own = await spend(ExpenseCategory.food, 800);
      await queue.markSent([for (final c in await queue.getPending()) c.id]);
      bootstrap = day(
        expenses: [
          expenseRow(11, own.id, category: 'FOOD', amount: 800),
          expenseRow(
            12,
            'office-uuid',
            category: 'OIL',
            amount: '2500.00',
            note: 'Cambio de aceite',
            origin: 'OFFICE',
          ),
          expenseRow(
            13,
            'gone-uuid',
            status: 'CANCELLED',
            cancelledAt: '${today}T12:20:00.000000Z',
          ),
          expenseRow(14, 'weird-uuid', category: 'NAFTA', amount: 10),
        ],
      );

      await service().bootstrap();

      final byId = await stored();
      expect(byId.keys, containsAll([own.id, 'office-uuid', 'gone-uuid']));
      expect(byId[own.id]!.status, DriverExpenseStatus.confirmed);
      expect(byId[own.id]!.origin, ExpenseOrigin.driver);
      final office = byId['office-uuid']!;
      expect(office.origin, ExpenseOrigin.office);
      expect(office.category, ExpenseCategory.oil);
      expect(office.amount, 2500);
      expect(office.note, 'Cambio de aceite');
      expect(office.spentAt, DateTime.parse('${today}T12:00:00Z').toLocal());
      expect(office.canEdit || office.canCancel, isFalse);
      final gone = byId['gone-uuid']!;
      expect(gone.status, DriverExpenseStatus.cancelled);
      expect(gone.cancelledAt, DateTime.parse('${today}T12:20:00Z').toLocal());
      expect(byId['weird-uuid']!.category, ExpenseCategory.other);
      final rows = {
        for (final r in await db.select(db.driverExpenseTable).get())
          r.expenseId: r,
      };
      expect(rows[own.id]!.serverId, 11);
      expect(rows['office-uuid']!.routeServerId, 7);
      expect(await queue.getPending(), isEmpty);
    });

    test('the bootstrap keeps an unsent local expense as it is', () async {
      final own = await spend(ExpenseCategory.food, 800);
      bootstrap = day(
        expenses: [expenseRow(11, own.id, category: 'CNG', amount: 1)],
      );

      await service().bootstrap();

      final kept = (await stored())[own.id]!;
      expect(kept.category, ExpenseCategory.food);
      expect(kept.amount, 800);
    });

    test('the bootstrap tolerates no driver_expenses and the flag off '
        'ignores them', () async {
      bootstrap = day();
      await service().bootstrap();
      expect(await stored(), isEmpty);

      bootstrap = day(expenses: [expenseRow(12, 'office-uuid')]);
      await service(driverExpenses: false).bootstrap();
      expect(await stored(), isEmpty);
    });

    test('the pull applies office expenses and cancellations, and settles '
        'a queued cancellation', () async {
      await db
          .into(db.syncStateTable)
          .insert(
            SyncStateTableCompanion.insert(
              key: SyncService.pullCursorKey,
              value: '${today}T00:00:00+00:00',
            ),
          );
      final mine = await spend(ExpenseCategory.cng, 5000);
      final other = await spend(ExpenseCategory.food, 700);
      await queue.markSent([for (final c in await queue.getPending()) c.id]);
      await repo.linkServerId(mine.id, 21);
      await repo.linkServerId(other.id, 22);
      await cancel(other.id, 'Me equivoqué');
      pull = page({
        'driver_expenses': [
          expenseRow(30, 'office-2', category: 'FOOD', origin: 'office'),
        ],
        'driver_expense_cancellations': [
          {
            'driver_expense_id': 21,
            'cancelled_at': '${today}T13:00:00.000000Z',
            'reason': 'Anulado por la oficina',
          },
          {
            'driver_expense_uuid': other.id,
            'cancelled_at': '${today}T13:05:00.000000Z',
            'reason': 'Me equivoqué',
          },
          {'driver_expense_id': 999, 'reason': 'No está en el teléfono'},
        ],
      });

      await service().pull();

      final byId = await stored();
      expect(byId['office-2']!.origin, ExpenseOrigin.office);
      expect(byId[mine.id]!.status, DriverExpenseStatus.cancelled);
      expect(byId[mine.id]!.cancellationReason, 'Anulado por la oficina');
      expect(
        byId[mine.id]!.cancelledAt,
        DateTime.parse('${today}T13:00:00Z').toLocal(),
      );
      // Already cancelled here: kept as the driver did it.
      expect(byId[other.id]!.cancellationReason, 'Me equivoqué');
      expect(await queue.getPending(), isEmpty);
    });

    test('the pull tolerates the keys absent', () async {
      await db
          .into(db.syncStateTable)
          .insert(
            SyncStateTableCompanion.insert(
              key: SyncService.pullCursorKey,
              value: '${today}T00:00:00+00:00',
            ),
          );
      pull = page({});

      await service().pull();

      expect(await stored(), isEmpty);
    });
  });

  test('the queue entity names are stable', () {
    expect(PendingEntity.driverExpense.wireName, 'driver_expense');
    expect(
      PendingEntity.driverExpenseCancellation.wireName,
      'driver_expense_cancellation',
    );
  });
}
