import 'package:dio/dio.dart';
import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/network/dio_client.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/data/repositories/drift.customer.repository.dart';
import 'package:app/features/customers/data/repositories/drift.customer_address.repository.dart';
import 'package:app/features/customers/data/repositories/drift.customer_preference.repository.dart';
import 'package:app/features/customers/domain/models/address_details.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/domain/models/customer.address.dart';
import 'package:app/features/customers/domain/models/customer.preference.dart';
import 'package:app/features/customers/domain/models/preference_details.dart';
import 'package:app/features/customers/domain/usecases/add_address.usecase.dart';
import 'package:app/features/customers/domain/usecases/add_preference.usecase.dart';
import 'package:app/features/customers/domain/usecases/create.customer.usecase.dart';
import 'package:app/features/folders/data/repositories/drift.folders.repository.dart';
import 'package:app/features/folders/domain/folders_failure.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/folders/domain/usecases/refresh_folders.usecase.dart';
import 'package:app/features/folders/data/remote/folders_remote.dart';
import 'package:app/features/sync/background/background_sync_task.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/domain/models/sync_status.dart';
import 'package:app/features/sync/presentation/providers/sync_providers.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

import '../../support/fake_http_adapter.dart';
import '../folders/fake_folders_remote.dart';
import '../folders/folders_fixture.dart';

typedef Json = Map<String, dynamic>;

/// field-test-8 S1: once a push gets a customer or a customer preference
/// accepted, the folders are downloaded again, best effort, so a new
/// customer shows up in Carpetas without reopening the app.
void main() {
  late AppDatabase db;
  late DriftFoldersRepository folders;
  late FakeFoldersRemote remote;
  late Dio dio;
  late List<String> calls;

  /// Status the fake server answers for each pushed record.
  late String pushStatus;

  final now = DateTime(2026, 12, 2, 10, 30);
  const today = '2026-12-02';
  final cachedAt = DateTime(2026, 12, 1, 18);

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    folders = DriftFoldersRepository(db);
    remote = FakeFoldersRemote.answering(foldersBody());
    calls = [];
    pushStatus = 'accepted';
    var nextId = 900;
    dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..httpClientAdapter = FakeHttpAdapter((options) async {
        calls.add(options.path);
        switch (options.path) {
          case '/sync/push':
            final body = Map<String, dynamic>.from(options.data as Map);
            return FakeHttpAdapter.json(200, {
              'data': {
                for (final MapEntry(key: entity, value: records)
                    in body.entries)
                  entity: [
                    for (final r in records as List)
                      {
                        'uuid': (r as Map)['uuid'],
                        'status': pushStatus,
                        if (pushStatus == 'accepted') 'server_id': ++nextId,
                        if (pushStatus == 'rejected') 'error': 'nope',
                      },
                  ],
              },
              'message': null,
            });
          case '/sync/pull':
            return FakeHttpAdapter.json(200, {
              'data': <String, dynamic>{},
              'meta': {
                'until': '2026-12-02T13:30:00Z',
                'cursor': '2026-12-02T13:30:00Z',
                'is_last_page': true,
              },
            });
          case '/sync/folders':
            return FakeHttpAdapter.json(200, foldersBody());
        }
        return FakeHttpAdapter.json(404, {'message': 'unknown'});
      });

    // A day already downloaded: the cycle pulls instead of bootstrapping.
    await db
        .into(db.syncStateTable)
        .insert(
          SyncStateTableCompanion.insert(
            key: SyncService.pullCursorKey,
            value: '2026-12-02T08:00:00Z',
          ),
        );
    await db
        .into(db.routeTable)
        .insert(
          RouteTableCompanion.insert(
            routeId: const drift.Value('r-1'),
            route_date: today,
            serverId: const drift.Value(7),
          ),
        );
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('c-old'),
            name: 'Kiosco Norte',
            serverId: const drift.Value(10),
          ),
        );
    // The snapshot the driver already has.
    await folders.replaceSnapshot(
      parseFolders(emptyFoldersBody()),
      fetchedAt: cachedAt,
    );
  });
  tearDown(() => db.close());

  Future<void> refreshFolders() => RefreshFoldersUseCase(
    remote: remote,
    repository: folders,
    transaction: driftTransactionRunner(db),
    clock: () => now,
  )();

  SyncEngine engine({Future<void> Function()? onCustomersAccepted}) =>
      SyncEngine(
        dio: dio,
        db: db,
        sync: SyncService(dio, db, today: () => now),
        now: () => now,
        onCustomersAccepted: onCustomersAccepted ?? refreshFolders,
      );

  Future<void> createCustomer({bool withPreference = true}) =>
      CreateCustomerUseCase(
        customerRepository: DriftCustomerRepository(db),
        transaction: driftTransactionRunner(db),
        now: () => now,
      ).execute(
        Customer(
          id: 'c-new',
          name: 'Aylen',
          addresses: [CustomerAddress(id: 'a-new', street: 'Belgrano 1200')],
          preferences: [
            if (withPreference)
              CustomerPreference(
                id: 'p-new',
                dayOfWeek: 3,
                timeWindowStart: PreferenceDetails.noStart,
              ),
          ],
        ),
        preferenceRequired: withPreference,
      );

  Future<FolderSnapshot> snapshot() async =>
      (await folders.watchSnapshot().first)!;

  Future<List<PendingChangeTableData>> queue() =>
      db.select(db.pendingChangeTable).get();

  test('a push that gets a new customer accepted downloads the folders '
      'again and replaces the saved snapshot', () async {
    await createCustomer();

    await engine().push();

    expect(remote.calls, 1);
    final stored = await snapshot();
    expect(stored.fetchedAt, now);
    expect(
      [for (final c in stored.customersOf(1)) c.serverCustomerId],
      [11, 12, 13],
    );
  });

  test('a new customer without preferences also refreshes them', () async {
    await createCustomer(withPreference: false);

    await engine().push();

    expect(remote.calls, 1);
  });

  test('a push that gets only a preference accepted refreshes them', () async {
    await AddPreferenceUseCase(
      preferenceRepo: DriftCustomerPreferenceRepository(db, now: () => now),
      transaction: driftTransactionRunner(db),
    ).execute(
      customerId: 'c-old',
      details: const PreferenceDetails(dayOfWeek: 2, start: '09:00'),
    );

    await engine().push();

    expect(remote.calls, 1);
    expect((await snapshot()).fetchedAt, now);
  });

  test('a push of other records does not download the folders', () async {
    await AddAddressUseCase(
      addressRepo: DriftCustomerAddressRepository(db),
      transaction: driftTransactionRunner(db),
    ).execute(
      customerId: 'c-old',
      details: const AddressDetails(street: 'Mitre 45'),
    );

    await engine().push();

    expect(calls, ['/sync/push']);
    expect(remote.calls, 0);
    expect((await snapshot()).fetchedAt, cachedAt);
  });

  test('nothing to push does not download the folders', () async {
    await engine().push();

    expect(remote.calls, 0);
  });

  test('a rejected customer does not download the folders', () async {
    pushStatus = 'rejected';
    await createCustomer();

    await engine().push();

    expect(remote.calls, 0);
    expect((await snapshot()).fetchedAt, cachedAt);
  });

  test('an outdated preference (nothing applied) does not download the '
      'folders', () async {
    pushStatus = 'outdated';
    await AddPreferenceUseCase(
      preferenceRepo: DriftCustomerPreferenceRepository(db, now: () => now),
      transaction: driftTransactionRunner(db),
    ).execute(
      customerId: 'c-old',
      details: const PreferenceDetails(dayOfWeek: 2, start: '09:00'),
    );

    await engine().push();

    expect(remote.calls, 0);
  });

  for (final (name, failure) in <(String, Object)>[
    ('offline', const FoldersOffline()),
    ('a server error', const FoldersUnavailable()),
    ('an unexpected error', StateError('boom')),
  ]) {
    test('a folders download failing ($name) keeps the saved snapshot and '
        'the cycle succeeds', () async {
      remote = FakeFoldersRemote.failing(failure);
      await createCustomer();

      final status = await engine().runCycle();

      expect(remote.calls, 1);
      expect(status.lastResult, SyncCycleResult.success);
      expect(status.lastError, isNull);
      expect(status.pendingCount, 0);
      expect([
        for (final c in await queue()) c.status,
      ], everyElement(PendingStatus.sent.wireName));
      expect((await snapshot()).fetchedAt, cachedAt);
      expect(calls, ['/sync/push', '/sync/pull']);
    });
  }

  test('an engine without the hook pushes as before', () async {
    await createCustomer();

    final status = await SyncEngine(
      dio: dio,
      db: db,
      sync: SyncService(dio, db, today: () => now),
      now: () => now,
    ).runCycle();

    expect(status.lastResult, SyncCycleResult.success);
    expect(status.pendingCount, 0);
    expect(calls, ['/sync/push', '/sync/pull']);
  });

  group('the app engines refresh the folders through their providers', () {
    ProviderContainer containerWith(List<dynamic> extra) {
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          dioProvider.overrideWithValue(dio),
          clockProvider.overrideWithValue(() => now),
          ...extra.cast(),
        ],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('syncEngineProvider', () async {
      await createCustomer();
      final container = containerWith(const []);

      await container.read(syncEngineProvider).push();

      expect(calls, ['/sync/push', '/sync/folders']);
      expect((await snapshot()).fetchedAt, now);
    });

    test('the leased engine', () async {
      await createCustomer();
      final container = containerWith([
        leasedSyncEngineOverride(owner: foregroundLeaseOwner),
      ]);

      await container.read(syncEngineProvider).push();

      expect(calls, ['/sync/push', '/sync/folders']);
      expect((await snapshot()).fetchedAt, now);
    });
  });
}
