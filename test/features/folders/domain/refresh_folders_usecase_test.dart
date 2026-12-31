import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/folders/data/remote/folders_remote.dart';
import 'package:app/features/folders/data/repositories/drift.folders.repository.dart';
import 'package:app/features/folders/domain/folders_failure.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/folders/domain/usecases/refresh_folders.usecase.dart';

import '../fake_folders_remote.dart';
import '../folders_fixture.dart';

/// S6: refreshing downloads the whole snapshot and stores it with when it
/// was fetched; a failed download keeps the cached one.
void main() {
  late AppDatabase db;
  late DriftFoldersRepository repository;
  final now = DateTime(2026, 12, 22, 9, 30);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repository = DriftFoldersRepository(db);
  });
  tearDown(() => db.close());

  RefreshFoldersUseCase useCase(FakeFoldersRemote remote) =>
      RefreshFoldersUseCase(
        remote: remote,
        repository: repository,
        transaction: driftTransactionRunner(db),
        clock: () => now,
      );

  test('stores the downloaded snapshot with the time it was fetched', () async {
    await useCase(FakeFoldersRemote.answering(foldersBody()))();

    final snapshot = (await repository.watchSnapshot().first)!;
    expect(snapshot.fetchedAt, now);
    expect(
      [for (final c in snapshot.customersOf(1)) c.serverCustomerId],
      [11, 12, 13],
    );
  });

  for (final (name, failure) in <(String, FoldersFailure)>[
    ('401/403', const FoldersForbidden()),
    ('no connection', const FoldersOffline()),
    ('a server error', const FoldersUnavailable()),
  ]) {
    test('$name throws its failure and keeps the cached snapshot', () async {
      await repository.replaceSnapshot(
        parseFolders(foldersBody()),
        fetchedAt: DateTime(2026, 12, 21, 18),
      );

      await expectLater(
        useCase(FakeFoldersRemote.failing(failure))(),
        throwsA(same(failure)),
      );

      final FolderSnapshot snapshot = (await repository.watchSnapshot().first)!;
      expect(snapshot.fetchedAt, DateTime(2026, 12, 21, 18));
      expect(
        [for (final c in snapshot.customersOf(3)) c.serverCustomerId],
        [14, 11],
      );
    });
  }

  test(
    'a snapshot that fails to store leaves the previous one whole',
    () async {
      await repository.replaceSnapshot(
        parseFolders(foldersBody()),
        fetchedAt: DateTime(2026, 12, 21, 18),
      );
      final broken = parseFolders(emptyFoldersBody());
      const ghost = FolderCustomer(
        serverCustomerId: 99,
        order: 1,
        placed: true,
        name: 'Repetido',
      );
      // Two customers with the same order of the same day cannot be stored:
      // the write fails after the previous snapshot was deleted.
      broken[0] = const FolderDay(dayOfWeek: 1, customers: [ghost, ghost]);

      await expectLater(
        useCase(FakeFoldersRemote(() async => broken))(),
        throwsA(anything),
      );

      final snapshot = (await repository.watchSnapshot().first)!;
      expect(snapshot.fetchedAt, DateTime(2026, 12, 21, 18));
      expect(
        [for (final c in snapshot.customersOf(1)) c.serverCustomerId],
        [11, 12, 13],
      );
      expect(
        [for (final c in snapshot.customersOf(3)) c.serverCustomerId],
        [14, 11],
      );
    },
  );
}
