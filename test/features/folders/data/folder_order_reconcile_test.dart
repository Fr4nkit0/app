import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/folders/data/remote/folders_remote.dart';
import 'package:app/features/folders/data/repositories/drift.folders.repository.dart';
import 'package:app/features/folders/domain/usecases/reorder_folder_day.usecase.dart';
import 'package:app/features/folders/domain/usecases/refresh_folders.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';

import '../fake_folders_remote.dart';
import '../folders_fixture.dart';

/// FT7 S5: the driver's order of a weekday folder shows at once, offline,
/// and a later download of the folders does not undo it while the server
/// has not accepted it (the route stop order rule).
void main() {
  late AppDatabase db;
  late DriftFoldersRepository repository;
  late ReorderFolderDayUseCase reorder;
  late RefreshFoldersUseCase refresh;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repository = DriftFoldersRepository(db);
    reorder = ReorderFolderDayUseCase(
      repository: repository,
      transaction: driftTransactionRunner(db),
    );
    refresh = RefreshFoldersUseCase(
      remote: FakeFoldersRemote.answering(foldersBody()),
      repository: repository,
      transaction: driftTransactionRunner(db),
      clock: () => DateTime(2026, 12, 22, 9, 30),
    );
    await repository.replaceSnapshot(
      parseFolders(foldersBody()),
      fetchedAt: DateTime(2026, 12, 21, 18),
    );
  });
  tearDown(() => db.close());

  Future<List<(int, int)>> mondayOrder() async {
    final snapshot = (await repository.watchSnapshot().first)!;
    return [
      for (final c in snapshot.customersOf(DateTime.monday))
        (c.order, c.serverCustomerId),
    ];
  }

  Future<List<PendingChange>> queued() async =>
      (await DriftPendingChangeRepository(db).getPending())
          .where((c) => c.entity == PendingEntity.folderOrder)
          .toList();

  test('saving rewrites the day 1..n and queues one folder order', () async {
    await reorder(DateTime.monday, [13, 11, 12]);

    expect(await mondayOrder(), [(1, 13), (2, 11), (3, 12)]);
    final change = (await queued()).single;
    expect(change.entityId, '${DateTime.monday}');
    expect(change.action, PendingAction.update);
    expect(change.payload?['customers'], [13, 11, 12]);
    expect(change.payload?['uuid'], isA<String>());
    // Other days keep the server's order.
    final snapshot = (await repository.watchSnapshot().first)!;
    expect(
      [
        for (final c in snapshot.customersOf(DateTime.wednesday))
          c.serverCustomerId,
      ],
      [14, 11],
    );
  });

  test(
    'the driver placing the whole day leaves no customer unplaced',
    () async {
      await reorder(DateTime.monday, [13, 11, 12]);

      final snapshot = (await repository.watchSnapshot().first)!;
      expect(
        snapshot.customersOf(DateTime.monday).map((c) => c.placed),
        everyElement(isTrue),
      );
    },
  );

  test('a failed save writes nothing: no order, no queue entry', () async {
    await expectLater(
      driftTransactionRunner(db)(() async {
        await repository.reorderDay(DateTime.monday, [13, 11, 12]);
        throw StateError('boom');
      }),
      throwsA(anything),
    );

    expect(await mondayOrder(), [(1, 11), (2, 12), (3, 13)]);
    expect(await queued(), isEmpty);
  });

  test(
    'a download while the order is unsent keeps the driver\'s order',
    () async {
      await reorder(DateTime.monday, [13, 11, 12]);

      await refresh();

      expect(await mondayOrder(), [(1, 13), (2, 11), (3, 12)]);
    },
  );

  test('a customer the download adds goes after the driver\'s order and '
      'one it removes is left out', () async {
    await reorder(DateTime.monday, [13, 11, 12]);
    final body = foldersBody();
    final monday =
        ((body['data'] as Map)['days'] as List).first as Map<String, dynamic>;
    final customers = (monday['customers'] as List)
        .cast<Map<String, dynamic>>();
    // The server drops Kiosco Sol (12) and adds customer 16 first.
    customers.removeWhere((c) => c['customer_id'] == 12);
    customers.insert(0, {
      ...customers.first,
      'customer_id': 16,
      'name': 'Nuevo',
    });
    for (final (i, c) in customers.indexed) {
      c['order'] = i + 1;
    }

    await repository.replaceSnapshot(
      parseFolders(body),
      fetchedAt: DateTime(2026, 12, 22, 9, 30),
    );

    expect(await mondayOrder(), [(1, 13), (2, 11), (3, 16)]);
  });

  test(
    'once the server accepted it, the download is the order again',
    () async {
      await reorder(DateTime.monday, [13, 11, 12]);
      final id = (await queued()).single.id;
      await DriftPendingChangeRepository(db).markSent([id]);

      await refresh();

      expect(await mondayOrder(), [(1, 11), (2, 12), (3, 13)]);
    },
  );

  test(
    'a rejected order leaves the server\'s order on the next download',
    () async {
      await reorder(DateTime.monday, [13, 11, 12]);
      final id = (await queued()).single.id;
      await DriftPendingChangeRepository(db).markRejected(id, 'No.');

      await refresh();

      expect(await mondayOrder(), [(1, 11), (2, 12), (3, 13)]);
    },
  );

  test('the latest unsent order of a day wins over an older one', () async {
    await reorder(DateTime.monday, [13, 11, 12]);
    await reorder(DateTime.monday, [12, 13, 11]);

    await refresh();

    expect(await mondayOrder(), [(1, 12), (2, 13), (3, 11)]);
    expect(
      [for (final c in await queued()) jsonEncode(c.payload?['customers'])],
      ['[13,11,12]', '[12,13,11]'],
    );
  });
}
