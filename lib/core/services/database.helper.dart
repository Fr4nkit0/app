import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/customers/data/database/customer.table.dart';
import '../../features/customers/data/database/customer.address.table.dart';
import '../../features/customers/data/database/customer.preference.table.dart';
import '../../features/customers/data/database/neighborhood.table.dart';
import 'package:app/features/route/data/database/route.stop.table.dart';
import 'package:app/features/route/data/database/route.inventory.table.dart';
import 'package:app/features/route/data/database/route.table.dart';
import 'package:app/features/route/data/database/scheduled_visit.table.dart';
import 'package:app/features/products/data/database/product.table.dart';
import 'package:app/features/visits/data/database/visit.table.dart';
import 'package:app/features/sales/data/database/sales.table.dart';
import 'package:app/features/sales/data/database/sale.item.dart';
import 'package:app/features/payments/data/database/payment.table.dart';
import 'package:app/features/inventory/data/database/container.table.dart';
import 'package:app/features/sync/data/database/pending_change.table.dart';
import 'package:app/features/sync/data/database/sync_state.table.dart';
import 'package:app/features/customers/data/database/customer.agreement.table.dart';
import 'package:app/features/inventory/data/database/container_type.table.dart';
import 'package:app/features/inventory/data/database/route_container_load.table.dart';
import 'package:app/features/payments/data/database/payment_method.table.dart';
import 'package:app/features/visits/data/database/visit_outcome.table.dart';
import 'package:app/features/balance_corrections/data/database/balance_correction.table.dart';
import 'package:app/features/rentals/data/database/customer_product_credit.table.dart';
import 'package:app/features/rentals/data/database/customer_rental.table.dart';
import 'package:app/features/rentals/data/database/customer_rental_quantity_change.table.dart';
import 'package:app/features/rentals/data/database/product_inclusion.table.dart';
import 'package:app/features/rentals/data/database/rental_delivery.table.dart';
import 'package:app/features/expenses/data/database/driver_expense.table.dart';
import 'package:app/features/rentals/data/database/rental_prepayment.table.dart';
import 'package:app/features/history/data/database/customer_history.table.dart';
import 'package:app/features/folders/data/database/folder.table.dart';

import 'database_mixins.dart';

part 'database.helper.g.dart';

@DriftDatabase(
  tables: [
    CustomerTable,
    CustomerAddressTable,
    CustomerPreferenceTable,
    RouteTable,
    RouteStopTable,
    RouteInventoryTable,
    ProductTable,
    VisitTable,
    SaleTable,
    SaleItemTable,
    PaymentTable,
    CustomerAccountEntryTable,
    CustomerBalanceTable,
    ContainerMovementTable,
    CustomerContainerBalanceTable,
    RouteInventoryLoadTable,
    PendingChangeTable,
    ContainerTypeTable,
    PaymentMethodTable,
    VisitOutcomeTable,
    CustomerAgreementTable,
    SyncStateTable,
    NeighborhoodTable,
    BalanceCorrectionTable,
    RouteContainerLoadTable,
    ScheduledVisitTable,
    ProductInclusionTable,
    CustomerProductCreditTable,
    CustomerRentalTable,
    RentalDeliveryTable,
    RentalDeliveryLineTable,
    CustomerRentalQuantityChangeTable,
    DriverExpenseTable,
    RentalPrepaymentTable,
    CustomerHistoryRecordTable,
    CustomerHistoryStateTable,
    FolderDayTable,
    FolderEntryTable,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  /// 23 stores every money column as whole pesos (INTEGER); 24 adds
  /// `sales.credit_applied`; 25 adds `scheduled_visits` and
  /// `route_stops.rescheduled_from_date`; 26 adds `products.is_rental`,
  /// `sale_items.prepaid_quantity` and the rental tables
  /// (`product_inclusions`, `customer_product_credits`, `customer_rentals`);
  /// 27 adds `customer_rentals.fee`, `charge_day` and `last_charges`;
  /// 28 adds `rental_deliveries`, `rental_delivery_lines` and
  /// `container_movements.rental_delivery_id`; 29 adds
  /// `container_movements.rental_start_id` and `rental_ending_id`; 30 adds
  /// `customer_rentals.quantity` (1 for the existing ones) and `unit_fee`,
  /// `customer_rental_quantity_changes` and
  /// `container_movements.rental_quantity_change_id`; 31 adds
  /// `balance_corrections.product_id`; 32 adds `payments.transfer_date`;
  /// 33 adds `driver_expenses`; 34 adds `rental_prepayments` and
  /// `customer_rentals.prepaid_periods`, `paid_until` and `next_due_on`;
  /// 35 adds `pending_changes.reference_retries` (0 for the existing ones);
  /// 36 adds the downloaded history cache (`customer_history_records`,
  /// `customer_history_states`); 37 adds `route_stops.added_by_driver`
  /// (false for the existing ones); 38 adds the weekly folders cache
  /// (`folder_days`, `folder_entries`); 39 adds `payments.operation_id`
  /// (null for the existing ones); 40 adds `rental_prepayments.cash_amount`
  /// and `transfer_amount` (null for the existing ones).
  /// Up to 27 each release was installed after syncing what is pending and
  /// uninstalling the previous one, so no data is carried across those
  /// versions; from 27 on the upgrade only adds, keeping every row.
  @override
  int get schemaVersion => 40;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
    },
    // Any schema older than 27 is rebuilt empty; unsent local data is lost,
    // the same as reinstalling the app.
    //
    // The whole upgrade, including the new user_version, runs in one
    // transaction (SQLite DDL is transactional): a failure midway (a lock
    // held by another isolate, a crash) rolls every step back, leaving the
    // previous version intact so the next launch migrates again instead of
    // failing forever on a half-applied schema (S4).
    onUpgrade: (m, from, to) => transaction(() async {
      await _upgrade(m, from);
      await customStatement('PRAGMA user_version = $to');
    }),
  );

  Future<void> _upgrade(Migrator m, int from) async {
    if (from >= 27) {
      // 27 -> 28: rental deliveries (S1).
      if (from < 28) {
        await m.createTable(rentalDeliveryTable);
        await m.createTable(rentalDeliveryLineTable);
        await m.addColumn(
          containerMovementTable,
          containerMovementTable.rentalDeliveryId,
        );
      }
      // 28 -> 29: the dispenser movement a rental start or ending
      // carries (S13).
      if (from < 29) {
        await m.addColumn(
          containerMovementTable,
          containerMovementTable.rentalStartId,
        );
        await m.addColumn(
          containerMovementTable,
          containerMovementTable.rentalEndingId,
        );
      }
      // 29 -> 30: a rental covers N dispensers (S14, S15); the existing
      // ones cover 1.
      if (from < 30) {
        await m.addColumn(customerRentalTable, customerRentalTable.quantity);
        await m.addColumn(customerRentalTable, customerRentalTable.unitFee);
        await m.createTable(customerRentalQuantityChangeTable);
        await m.addColumn(
          containerMovementTable,
          containerMovementTable.rentalQuantityChangeId,
        );
      }
      // 30 -> 31: a balance correction of a product's units in favor.
      if (from < 31) {
        await m.addColumn(
          balanceCorrectionTable,
          balanceCorrectionTable.productId,
        );
      }
      // 31 -> 32: the day of a transfer payment (S1, #15); existing
      // payments keep it null.
      if (from < 32) {
        await m.addColumn(paymentTable, paymentTable.transferDate);
      }
      // 32 -> 33: the driver's expenses (S2, #16), with their
      // cancellation on the row.
      if (from < 33) {
        await m.createTable(driverExpenseTable);
      }
      // 33 -> 34: rental prepayments (S6, #7) and what the server says
      // of them on the rental; existing rentals keep them null.
      if (from < 34) {
        await m.createTable(rentalPrepaymentTable);
        await m.addColumn(
          customerRentalTable,
          customerRentalTable.prepaidPeriods,
        );
        await m.addColumn(customerRentalTable, customerRentalTable.paidUntil);
        await m.addColumn(customerRentalTable, customerRentalTable.nextDueOn);
      }
      // 34 -> 35: the consecutive reference_not_found answers of a pending
      // change (S5); existing changes start at 0.
      if (from < 35) {
        await m.addColumn(
          pendingChangeTable,
          pendingChangeTable.referenceRetries,
        );
      }
      // 35 -> 36: the customer history downloaded from the server (S3),
      // empty until a profile downloads it.
      if (from < 36) {
        await m.createTable(customerHistoryRecordTable);
        await m.createTable(customerHistoryStateTable);
      }
      // 36 -> 37: the mark of a stop the driver added to today's route
      // (S5); existing stops are not marked.
      if (from < 37) {
        await m.addColumn(routeStopTable, routeStopTable.addedByDriver);
      }
      // 37 -> 38: the weekly folders cache (S6), empty until the Carpetas
      // tab downloads it.
      if (from < 38) {
        await m.createTable(folderDayTable);
        await m.createTable(folderEntryTable);
      }
      // 38 -> 39: the collection a payment is part of (field-test-8 S7);
      // existing payments keep it null and show on their own.
      if (from < 39) {
        await m.addColumn(paymentTable, paymentTable.operationId);
      }
      // 39 -> 40: the cash and transfer parts of a mixed rental prepayment
      // (field-test-8 S4); existing prepayments keep them null. Below 34 the
      // table was just created with them.
      if (from >= 34 && from < 40) {
        await m.addColumn(
          rentalPrepaymentTable,
          rentalPrepaymentTable.cashAmount,
        );
        await m.addColumn(
          rentalPrepaymentTable,
          rentalPrepaymentTable.transferAmount,
        );
      }
      return;
    }
    // Reverse declaration order drops dependents before what they reference.
    for (final entity in allSchemaEntities.toList().reversed) {
      await m.drop(entity);
    }
    await m.createAll();
  }

  /// How long a connection may wait for another connection's lock (the
  /// background sync isolate, for instance) before failing with
  /// "database is locked". SQLite does not wait when a transaction that
  /// already read tries to write, so a migration can still meet that error;
  /// it then rolls back whole (see [migration]) and runs again on next open.
  static const busyTimeoutMs = 5000;

  /// Configures every raw connection when it opens. Static so it can be sent
  /// to the background isolate that opens the connection.
  ///
  /// [database] is sqlite3's `CommonDatabase`, which drift does not
  /// re-export; it is typed dynamically so the app does not depend on
  /// `sqlite3` directly.
  static void configureConnection(dynamic database) {
    // ignore: avoid_dynamic_calls
    database.execute('PRAGMA busy_timeout = $busyTimeoutMs');
  }

  static QueryExecutor _openConnection() {
    return driftDatabase(
      name: 'employee_marilin_db',
      native: const DriftNativeOptions(
        databaseDirectory: getApplicationSupportDirectory,
        setup: configureConnection,
      ),
    );
  }
}

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});
