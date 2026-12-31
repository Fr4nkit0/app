import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/features/folders/data/remote/folders_remote.dart';
import 'package:app/features/folders/data/repositories/drift.folders.repository.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/payments/data/repositories/customer_account.dart';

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

  Future<void> addCustomer(String id, int serverId, {String? phone}) => db
      .into(db.customerTable)
      .insert(
        CustomerTableCompanion.insert(
          customerId: drift.Value(id),
          name: id,
          serverId: drift.Value(serverId),
          phone: drift.Value(phone),
        ),
      );

  Future<void> addAddress(
    String customerId,
    String? reference, {
    bool primary = true,
    bool enabled = true,
  }) => db
      .into(db.customerAddressTable)
      .insert(
        CustomerAddressTableCompanion.insert(
          customerId: drift.Value(customerId),
          street: const drift.Value('Belgrano 1200'),
          visualReference: drift.Value(reference),
          isPrimary: drift.Value(primary),
          enabled: drift.Value(enabled),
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

  test('a linked customer carries the local phone; one not on the device '
      'has none (S10)', () async {
    await addCustomer('local-ana', 11, phone: '387 587-4823');
    await addCustomer('local-carla', 14);
    await repository.replaceSnapshot(
      parseFolders(foldersBody()),
      fetchedAt: fetchedAt,
    );

    final snapshot = (await repository.watchSnapshot().first)!;
    expect(snapshot.customersOf(1).first.phone, '387 587-4823');
    expect(snapshot.customersOf(3).last.phone, '387 587-4823');
    expect(snapshot.customersOf(3).first.phone, isNull);
    expect(snapshot.customersOf(1)[1].phone, isNull);
  });

  test('a linked customer carries what it owes and the reference of its '
      'enabled primary address, like a Ruta stop; one not on the device has '
      'neither (S13)', () async {
    await addCustomer('local-ana', 11);
    await addCustomer('local-kiosco', 12);
    await addCustomer('local-carla', 14);
    final account = CustomerAccount(db);
    await account.post('local-ana', 1500);
    // Credit in favor is not a debt.
    await account.post('local-carla', -200);
    await addAddress('local-ana', 'Portón verde');
    await addAddress('local-ana', 'Otra casa', primary: false);
    await addAddress('local-kiosco', 'Vieja', enabled: false);
    await addAddress('local-carla', null);
    await repository.replaceSnapshot(
      parseFolders(foldersBody()),
      fetchedAt: fetchedAt,
    );

    final snapshot = (await repository.watchSnapshot().first)!;
    final ana = snapshot.customersOf(1).first;
    expect((ana.debtAmount, ana.visualReference), (1500, 'Portón verde'));
    final kiosco = snapshot.customersOf(1)[1];
    expect((kiosco.debtAmount, kiosco.visualReference), (0, null));
    final unknown = snapshot.customersOf(1)[2];
    expect((unknown.debtAmount, unknown.visualReference), (0, null));
    final carla = snapshot.customersOf(3).first;
    expect((carla.debtAmount, carla.visualReference), (0, null));
  });

  test(
    'a sale or payment and a new reference update the folder (S13)',
    () async {
      await addCustomer('local-ana', 11);
      await repository.replaceSnapshot(
        parseFolders(foldersBody()),
        fetchedAt: fetchedAt,
      );
      final snapshots = repository.watchSnapshot();
      final updated = snapshots.firstWhere((s) {
        final ana = s?.customersOf(1).first;
        return ana?.debtAmount == 2500 &&
            ana?.visualReference == 'Rejas negras';
      });

      await CustomerAccount(db).post('local-ana', 3000);
      await CustomerAccount(db).post('local-ana', -500);
      await addAddress('local-ana', 'Rejas negras');

      expect(await updated.timeout(const Duration(seconds: 2)), isNotNull);
    },
  );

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
