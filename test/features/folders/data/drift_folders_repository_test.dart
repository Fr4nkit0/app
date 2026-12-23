import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/folders/data/remote/folders_remote.dart';
import 'package:app/features/folders/data/repositories/drift.folders.repository.dart';
import 'package:app/features/folders/domain/models/folder.dart';

import '../folders_fixture.dart';

/// S6: the device keeps the last folders snapshot; a new one replaces it
/// (its atomicity is the refresh use case's, see
/// refresh_folders_usecase_test.dart), and each folder customer is linked to the local customer with its
/// server id.
void main() {
  late AppDatabase db;
  late DriftFoldersRepository repository;
  final fetchedAt = DateTime(2026, 12, 22, 9, 30);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repository = DriftFoldersRepository(db);
  });
  tearDown(() => db.close());

  Future<void> addCustomer(String id, int serverId) => db
      .into(db.customerTable)
      .insert(
        CustomerTableCompanion.insert(
          customerId: drift.Value(id),
          name: id,
          serverId: drift.Value(serverId),
        ),
      );

  List<(int, int)> orderOf(FolderSnapshot snapshot, int day) => [
    for (final c in snapshot.customersOf(day)) (c.order, c.serverCustomerId),
  ];

  test('without a download there is no snapshot', () async {
    expect(await repository.watchSnapshot().first, isNull);
  });

  test('a stored snapshot keeps when it was fetched, each day in the server '
      'order and its last change', () async {
    await repository.replaceSnapshot(
      parseFolders(foldersBody()),
      fetchedAt: fetchedAt,
    );

    final snapshot = (await repository.watchSnapshot().first)!;
    expect(snapshot.fetchedAt, fetchedAt);
    expect([for (final d in snapshot.days) d.dayOfWeek], [1, 2, 3, 4, 5, 6]);
    expect(orderOf(snapshot, 1), [(1, 11), (2, 12), (3, 13)]);
    expect(orderOf(snapshot, 3), [(1, 14), (2, 11)]);
    expect(orderOf(snapshot, 2), isEmpty);
    final monday = snapshot.days.first;
    expect(
      (
        monday.lastChange!.by,
        monday.lastChange!.source,
        monday.lastChange!.at.toUtc(),
      ),
      ('Marta', 'web', DateTime.parse('2026-12-20T21:30:00Z')),
    );
    expect(snapshot.days[1].lastChange, isNull);
    final kiosco = snapshot.customersOf(1)[1];
    expect(
      (kiosco.name, kiosco.street, kiosco.neighborhood, kiosco.windowStart),
      ('Kiosco Sol', 'Mitre 45', null, '14:00'),
    );
    expect(kiosco.windowEnd, isNull);
    expect(snapshot.customersOf(1)[2].placed, isFalse);
  });

  test('a new snapshot replaces the previous one, never merges', () async {
    await repository.replaceSnapshot(
      parseFolders(foldersBody()),
      fetchedAt: fetchedAt,
    );
    final later = fetchedAt.add(const Duration(hours: 2));
    await repository.replaceSnapshot(
      parseFolders(emptyFoldersBody()),
      fetchedAt: later,
    );

    final snapshot = (await repository.watchSnapshot().first)!;
    expect(snapshot.fetchedAt, later);
    expect(snapshot.days.every((d) => d.customers.isEmpty), isTrue);
    expect(snapshot.days.first.lastChange, isNull);
  });

  test('links each folder customer to the local customer by server id, on '
      'every day it is on', () async {
    await addCustomer('local-ana', 11);
    await repository.replaceSnapshot(
      parseFolders(foldersBody()),
      fetchedAt: fetchedAt,
    );

    final snapshot = (await repository.watchSnapshot().first)!;
    expect(snapshot.customersOf(1).first.localCustomerId, 'local-ana');
    expect(snapshot.customersOf(3).last.localCustomerId, 'local-ana');
    expect(snapshot.customersOf(1)[1].localCustomerId, isNull);
  });

  test('a customer downloaded after the snapshot gets linked', () async {
    await repository.replaceSnapshot(
      parseFolders(foldersBody()),
      fetchedAt: fetchedAt,
    );
    final snapshots = repository.watchSnapshot();
    final linked = snapshots.firstWhere(
      (s) => s?.customersOf(5).single.localCustomerId == 'local-diego',
    );

    await addCustomer('local-diego', 15);

    expect(await linked.timeout(const Duration(seconds: 2)), isNotNull);
  });
}
