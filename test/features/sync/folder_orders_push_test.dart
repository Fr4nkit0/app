import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show OrderingTerm;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/folders/data/remote/folders_remote.dart';
import 'package:app/features/folders/data/repositories/drift.folders.repository.dart';
import 'package:app/features/folders/domain/usecases/reorder_folder_day.usecase.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';
import '../folders/folders_fixture.dart';

typedef Json = Map<String, dynamic>;

/// Accepts every folder order with its day as server id (L4) unless
/// [answer] says otherwise.
class _FakeServer {
  final List<Json> pushBodies = [];
  Json? Function(Json record)? answer;

  Future<ResponseBody> handle(RequestOptions options) async {
    final body = Map<String, dynamic>.from(options.data as Map);
    pushBodies.add(body);
    return FakeHttpAdapter.json(200, {
      'data': {
        'folder_orders': [
          for (final r in (body['folder_orders'] as List? ?? const []))
            answer?.call(Map<String, dynamic>.from(r as Map)) ??
                {
                  'uuid': (r as Map)['uuid'],
                  'status': 'accepted',
                  'server_id': r['day_of_week'],
                },
        ],
      },
      'message': null,
    });
  }
}

/// FT7 S5/S6: a folder order saved on the device is pushed as
/// `folder_orders` with the whole wanted order of the weekday folder.
void main() {
  late AppDatabase db;
  late _FakeServer server;
  late SyncEngine engine;
  late ReorderFolderDayUseCase reorder;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    server = _FakeServer();
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter(server.handle);
    engine = SyncEngine(dio: dio, db: db, sync: SyncService(dio, db));
    final folders = DriftFoldersRepository(db);
    reorder = ReorderFolderDayUseCase(
      repository: folders,
      transaction: driftTransactionRunner(db),
    );
    await folders.replaceSnapshot(
      parseFolders(foldersBody()),
      fetchedAt: DateTime(2026, 12, 21, 18),
    );
  });

  tearDown(() => db.close());

  Future<List<PendingChangeTableData>> orderChanges() =>
      (db.select(db.pendingChangeTable)
            ..where((t) => t.entity.equals(PendingEntity.folderOrder.wireName))
            ..orderBy([(t) => OrderingTerm.asc(t.pendingChangeId)]))
          .get();

  test('the pusher is registered right after the route stop orders', () {
    final keys = SyncEngine.defaultPushers(db).map((p) => p.wireKey).toList();
    expect(
      keys.indexOf('folder_orders'),
      keys.indexOf('route_stop_orders') + 1,
    );
  });

  test('pushes the whole order of the day by server id with its uuid and '
      'the app folder day', () async {
    await reorder(DateTime.monday, [13, 11, 12]);
    final queued = await orderChanges();
    expect(queued, hasLength(1));
    final uuid = (jsonDecode(queued.single.payload!) as Map)['uuid'] as String;

    await engine.push();

    final orders = server.pushBodies.single['folder_orders'] as List;
    expect(orders, [
      {
        'uuid': uuid,
        'day_of_week': 1,
        'customers': [
          {'id': 13},
          {'id': 11},
          {'id': 12},
        ],
      },
    ]);
  });

  test(
    'only the latest order of a day travels; each day travels once',
    () async {
      await reorder(DateTime.monday, [13, 11, 12]);
      await reorder(DateTime.wednesday, [11, 14]);
      await reorder(DateTime.monday, [12, 13, 11]);
      final latestMonday =
          (jsonDecode((await orderChanges()).last.payload!) as Map)['uuid'];

      await engine.push();

      final orders = [
        for (final o in server.pushBodies.single['folder_orders'] as List)
          o as Map,
      ];
      expect(orders.map((o) => o['day_of_week']), unorderedEquals([1, 3]));
      final monday = orders.firstWhere((o) => o['day_of_week'] == 1);
      expect(monday['uuid'], latestMonday);
      expect(monday['customers'], [
        {'id': 12},
        {'id': 13},
        {'id': 11},
      ]);
      expect(
        (await orderChanges()).map((c) => c.status),
        everyElement(PendingStatus.sent.wireName),
      );
    },
  );

  test(
    'an accepted order settles its queue entry and is not sent again',
    () async {
      await reorder(DateTime.monday, [13, 11, 12]);

      await engine.push();
      await engine.push();

      expect(server.pushBodies, hasLength(1));
      expect((await orderChanges()).single.status, PendingStatus.sent.wireName);
      expect(await DriftPendingChangeRepository(db).countPending(), 0);
    },
  );

  test('a rejected order surfaces as a rejected record with the server '
      'reason', () async {
    const reason = 'A customer of the order is not in your folder of that day.';
    server.answer = (r) => {
      'uuid': r['uuid'],
      'status': 'rejected',
      'error': reason,
    };
    await reorder(DateTime.monday, [13, 11, 12]);

    await engine.push();

    final change = (await orderChanges()).single;
    expect(change.status, PendingStatus.rejected.wireName);
    expect(change.rejectionReason, reason);
    expect((await engine.status()).rejectedCount, 1);
    expect(await DriftPendingChangeRepository(db).countPending(), 0);
  });

  test('an unanswered order stays pending and is resent with the same '
      'uuid', () async {
    await reorder(DateTime.monday, [13, 11, 12]);

    // The server answers for another record only: this one stays pending.
    server.answer = (_) => {
      'uuid': 'other',
      'status': 'accepted',
      'server_id': 1,
    };
    await engine.push();
    expect(
      (await orderChanges()).single.status,
      PendingStatus.pending.wireName,
    );
    server.answer = null;
    await engine.push();

    final uuids = [
      for (final b in server.pushBodies)
        for (final o in b['folder_orders'] as List) (o as Map)['uuid'],
    ];
    expect(uuids, hasLength(2));
    expect(uuids.toSet(), hasLength(1));
    expect((await orderChanges()).single.status, PendingStatus.sent.wireName);
  });
}
