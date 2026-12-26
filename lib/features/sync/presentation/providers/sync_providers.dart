import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/network/dio_client.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/features/folders/presentation/providers/folders_providers.dart';
import 'package:app/features/sync/domain/models/sync_status.dart';
import 'package:app/features/sync/sync_engine.dart';
import 'package:app/features/sync/sync_service.dart';

/// Downloads the folders again after a push got a customer or a customer
/// preference accepted (field-test-8 S1), so a new customer shows up in
/// Carpetas without reopening the app. Shared by every engine.
Future<void> Function() refreshFoldersAfterPush(Ref ref) =>
    () => ref.read(refreshFoldersUseCaseProvider)();

final syncEngineProvider = Provider<SyncEngine>((ref) {
  final engine = SyncEngine(
    dio: ref.watch(dioProvider),
    db: ref.watch(databaseProvider),
    sync: ref.watch(syncServiceProvider),
    rentalDeliveries: ref.watch(rentalDeliveriesEnabledProvider),
    transferDate: ref.watch(transferDateEnabledProvider),
    driverExpenses: ref.watch(driverExpensesEnabledProvider),
    rentalPrepayments: ref.watch(rentalPrepaymentsEnabledProvider),
    onCustomersAccepted: refreshFoldersAfterPush(ref),
  );
  ref.onDispose(engine.dispose);
  return engine;
});

/// Last cycle and queue counts, updated as the queue changes.
final syncStatusProvider = StreamProvider<SyncStatus>(
  (ref) => ref.watch(syncEngineProvider).watchStatus(),
);

final syncRunningProvider = StreamProvider<bool>(
  (ref) => ref.watch(syncEngineProvider).watchRunning(),
);
