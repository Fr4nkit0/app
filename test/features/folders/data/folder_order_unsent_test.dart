import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/folders/data/remote/folders_remote.dart';
import 'package:app/features/folders/data/repositories/drift.folders.repository.dart';
import 'package:app/features/folders/domain/usecases/reorder_folder_day.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/push/folder_order_pusher.dart';

import '../folders_fixture.dart';

void main() {
  late AppDatabase db;
  late DriftFoldersRepository repository;
  late ReorderFolderDayUseCase reorder;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repository = DriftFoldersRepository(db);
    reorder = ReorderFolderDayUseCase(
      repository: repository,
      transaction: driftTransactionRunner(db),
    );
    await repository.replaceSnapshot(
      parseFolders(foldersBody()),
      fetchedAt: DateTime(2026, 12, 21, 18),
    );
  });
  tearDown(() => db.close());

  Future<List<int>> dayIds(int day) async {
    final snapshot = (await repository.watchSnapshot().first)!;
    return [for (final c in snapshot.customersOf(day)) c.serverCustomerId];
  }

  Future<List<int>> dayOrders(int day) async {
    final snapshot = (await repository.watchSnapshot().first)!;
    return [for (final c in snapshot.customersOf(day)) c.order];
  }

  Future<List<PendingChange>> queued() async =>
      (await DriftPendingChangeRepository(db).getPending())
          .where((c) => c.entity == PendingEntity.folderOrder)
          .toList();

  Map<String, dynamic> withoutMondayCustomer(int id) {
    final body = foldersBody();
    final monday =
        ((body['data'] as Map)['days'] as List).first as Map<String, dynamic>;
    (monday['customers'] as List).removeWhere(
      (c) => (c as Map)['customer_id'] == id,
    );
    return body;
  }

  test(
    'duplicate and unknown ids are dropped from the order and the payload',
    () async {
      await reorder(DateTime.monday, [13, 13, 99, 11]);
      expect(await dayIds(DateTime.monday), [13, 11, 12]);
      expect(await dayOrders(DateTime.monday), [1, 2, 3]);
      expect((await queued()).single.payload?['customers'], [13, 11, 12]);
    },
  );

  test('a download without the unsent day does not bring it back', () async {
    await reorder(DateTime.monday, [13, 11, 12]);
    final body = foldersBody();
    ((body['data'] as Map)['days'] as List).removeAt(0);
    await repository.replaceSnapshot(
      parseFolders(body),
      fetchedAt: DateTime(2026, 12, 22),
    );
    expect(await dayIds(DateTime.monday), isEmpty);
  });

  test('after a sent order only the latest pending one is laid', () async {
    await reorder(DateTime.monday, [13, 11, 12]);
    await DriftPendingChangeRepository(
      db,
    ).markSent([(await queued()).single.id]);
    await reorder(DateTime.monday, [12, 11, 13]);
    await repository.replaceSnapshot(
      parseFolders(foldersBody()),
      fetchedAt: DateTime(2026, 12, 22),
    );
    expect(await dayIds(DateTime.monday), [12, 11, 13]);
  });

  test('planning twice keeps the uuid and settles the older order', () async {
    await reorder(DateTime.monday, [13, 11, 12]);
    await reorder(DateTime.monday, [12, 13, 11]);
    final pusher = FolderOrderPusher(db);
    final a = await pusher.plan(await queued());
    final b = await pusher.plan(await queued());
    expect(a.records.single.uuid, b.records.single.uuid);
    expect(a.settled, [(await queued()).first.id]);
    expect(a.records.single.body['day_of_week'], 1);
    expect(a.records.single.body['customers'], [
      {'id': 12},
      {'id': 13},
      {'id': 11},
    ]);
  });

  test('a customer the office removed while the order was unsent is left '
      'out of the pushed record, so the server does not reject it', () async {
    await reorder(DateTime.monday, [13, 11, 12]);
    await repository.replaceSnapshot(
      parseFolders(withoutMondayCustomer(12)),
      fetchedAt: DateTime(2026, 12, 22),
    );
    expect(await dayIds(DateTime.monday), [13, 11]);
    final plan = await FolderOrderPusher(db).plan(await queued());
    expect(plan.records.single.body['customers'], [
      {'id': 13},
      {'id': 11},
    ]);
  });
}
