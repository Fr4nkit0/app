import 'dart:io';

import 'package:app/core/services/database.helper.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens a raw database file at a previous development version without the
/// app's migrations.
class _LegacyUser implements QueryExecutorUser {
  @override
  int get schemaVersion => 16;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

/// Writes a v16 development database: route_stops with the legacy `notes`
/// column and without the requested-visit columns, plus a few stored rows.
Future<void> _writeV16Database(File file) async {
  final legacy = NativeDatabase(
    file,
    setup: (raw) {
      raw.execute('''
        CREATE TABLE customers (customer_id TEXT NOT NULL PRIMARY KEY,
          name TEXT NOT NULL);
        CREATE TABLE routes (route_id TEXT NOT NULL PRIMARY KEY,
          route_date INTEGER NOT NULL);
        CREATE TABLE route_stops (route_stop_id TEXT NOT NULL PRIMARY KEY,
          route_id TEXT NOT NULL, customer_id TEXT NOT NULL,
          sequence INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'pending',
          scheduled_at INTEGER NOT NULL, notes TEXT);
        INSERT INTO customers VALUES ('c-1', 'Ana');
        INSERT INTO routes VALUES ('r-1', 0);
        INSERT INTO route_stops (route_stop_id, route_id, customer_id,
          sequence, scheduled_at, notes) VALUES ('s-1', 'r-1', 'c-1', 1, 0, 'x');
        PRAGMA user_version = 16;
      ''');
    },
  );
  await legacy.ensureOpen(_LegacyUser());
  await legacy.close();
}

/// Takes a current database back to version 39: without
/// `rental_prepayments.cash_amount` and `transfer_amount` (field-test-8 S4).
Future<void> _dropV40(AppDatabase db) async {
  for (final c in ['cash_amount', 'transfer_amount']) {
    await db.customStatement('ALTER TABLE rental_prepayments DROP COLUMN $c');
  }
}

/// Takes a current database back to version 38: without
/// `payments.operation_id` (field-test-8 S7).
Future<void> _dropV39(AppDatabase db) async {
  await _dropV40(db);
  await db.customStatement('ALTER TABLE payments DROP COLUMN operation_id');
}

/// Takes a current database back to version 37: without the weekly folders
/// cache (S6).
Future<void> _dropV38(AppDatabase db) async {
  await _dropV39(db);
  await db.customStatement('DROP TABLE folder_entries');
  await db.customStatement('DROP TABLE folder_days');
}

/// Takes a current database back to version 36: without
/// `route_stops.added_by_driver` (S5).
Future<void> _dropV37(AppDatabase db) async {
  await _dropV38(db);
  await db.customStatement(
    'ALTER TABLE route_stops DROP COLUMN added_by_driver',
  );
}

/// Takes a current database back to version 35: without the downloaded
/// history cache (S3).
Future<void> _dropV36(AppDatabase db) async {
  await _dropV37(db);
  await db.customStatement('DROP TABLE customer_history_records');
  await db.customStatement('DROP TABLE customer_history_states');
}

/// Takes a current database back to version 34: without
/// `pending_changes.reference_retries` (S5).
Future<void> _dropV35(AppDatabase db) async {
  await _dropV36(db);
  await db.customStatement(
    'ALTER TABLE pending_changes DROP COLUMN reference_retries',
  );
}

/// Takes a current database back to version 33: without
/// `rental_prepayments` and the rental's prepaid columns (S6, #7).
Future<void> _dropV34(AppDatabase db) async {
  await _dropV35(db);
  await db.customStatement('DROP TABLE rental_prepayments');
  for (final c in ['prepaid_periods', 'paid_until', 'next_due_on']) {
    await db.customStatement('ALTER TABLE customer_rentals DROP COLUMN $c');
  }
}

Future<int> _userVersion(AppDatabase db) async =>
    (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
      'user_version',
    );

Future<Set<String>> _columns(AppDatabase db, String table) async => {
  for (final row in await db.customSelect('PRAGMA table_info($table)').get())
    row.read<String>('name'),
};

/// Every money column, by table: whole pesos since v23.
const _moneyColumns = {
  'products': ['price'],
  'customer_agreements': ['unit_price'],
  'sales': [
    'total_amount',
    'shipping_amount',
    'cash_amount',
    'transfer_amount',
    'credit_applied',
  ],
  'sale_items': ['unit_price', 'subtotal'],
  'payments': ['amount'],
  'customer_account_entries': ['amount'],
  'customer_balances': ['current_balance'],
  'visits': ['amount_collected'],
  'balance_corrections': ['counted', 'seen_balance'],
  'customer_rentals': ['fee', 'unit_fee'],
  'driver_expenses': ['amount'],
  'rental_prepayments': [
    'period_fee',
    'amount',
    'cash_amount',
    'transfer_amount',
  ],
};

Future<Map<String, String>> _columnTypes(
  AppDatabase db,
  String table,
) async => {
  for (final row in await db.customSelect('PRAGMA table_info($table)').get())
    row.read<String>('name'): row.read<String>('type'),
};

Future<void> _expectCurrentSchema(AppDatabase db) async {
  for (final table in db.allTables) {
    expect(await _columns(db, table.actualTableName), {
      for (final c in table.$columns) c.name,
    }, reason: table.actualTableName);
  }
  for (final MapEntry(key: table, value: columns) in _moneyColumns.entries) {
    final types = await _columnTypes(db, table);
    for (final column in columns) {
      expect(types[column], 'INTEGER', reason: '$table.$column');
    }
  }
}

/// Reads the stored schema version and the columns of [tables] without
/// running the app's migrations.
Future<({int? version, Map<String, Set<String>> columns})> _inspect(
  File file,
  List<String> tables,
) async {
  final probe = _ProbeUser();
  final raw = NativeDatabase(file);
  await raw.ensureOpen(probe);
  final columns = <String, Set<String>>{};
  for (final table in tables) {
    columns[table] = {
      for (final row in await raw.runSelect('PRAGMA table_info($table)', []))
        row['name']! as String,
    };
  }
  await raw.close();
  return (version: probe.versionBefore, columns: columns);
}

/// Opens a raw database already at [schemaVersion], migrating nothing.
class _VersionUser implements QueryExecutorUser {
  _VersionUser(this.schemaVersion);

  @override
  final int schemaVersion;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {}
}

/// Records the stored schema version when opening, migrating nothing.
class _ProbeUser implements QueryExecutorUser {
  int? versionBefore;

  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {
    versionBefore = details.versionBefore;
  }
}

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('marilin_migration_test_');
    file = File('${dir.path}/app.sqlite');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('the schema version is 40', () {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(db.schemaVersion, 40);
  });

  test('a fresh install creates every table with the current columns and '
      'integer money columns', () async {
    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    expect(
      await _columns(db, 'route_stops'),
      allOf(
        containsAll(['is_requested', 'note', 'scheduled_visit_id']),
        isNot(contains('notes')),
      ),
    );
  });

  test('a version 22 database with REAL money columns is rebuilt empty with '
      'integer money columns', () async {
    // A v22 database: the current schema with its money columns as REAL.
    final v22 = AppDatabase(NativeDatabase(file));
    for (final MapEntry(key: table, value: columns) in _moneyColumns.entries) {
      var sql =
          (await v22
                  .customSelect(
                    'SELECT sql FROM sqlite_master WHERE name = ?',
                    variables: [Variable.withString(table)],
                  )
                  .getSingle())
              .read<String>('sql');
      for (final column in columns) {
        sql = sql.replaceFirst('"$column" INTEGER', '"$column" REAL');
      }
      await v22.customStatement('DROP TABLE $table');
      await v22.customStatement(sql);
      final types = await _columnTypes(v22, table);
      for (final column in columns) {
        expect(types[column], 'REAL', reason: '$table.$column');
      }
    }
    await v22.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v22.customStatement(
      "INSERT INTO products (product_id, name, price) "
      "VALUES ('p-1', 'Agua', 19500.07)",
    );
    await v22.customStatement(
      'INSERT INTO payments (payment_id, customer_id, amount, payment_method) '
      "VALUES ('pay-1', 'c-1', 3999.99, 'EFECTIVO')",
    );
    await v22.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action) '
      "VALUES ('payment', 'pay-1', 'insert')",
    );
    await v22.customStatement('PRAGMA user_version = 22');
    await v22.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    expect(await db.select(db.customerTable).get(), isEmpty);
    expect(await db.select(db.productTable).get(), isEmpty);
    expect(await db.select(db.paymentTable).get(), isEmpty);
    expect(await db.select(db.pendingChangeTable).get(), isEmpty);
    await _expectCurrentSchema(db);
  });

  test('a version 23 database without sales.credit_applied is rebuilt '
      'empty with it', () async {
    final v23 = AppDatabase(NativeDatabase(file));
    await v23.customStatement('ALTER TABLE sales DROP COLUMN credit_applied');
    expect(await _columns(v23, 'sales'), isNot(contains('credit_applied')));
    await v23.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v23.customStatement('PRAGMA user_version = 23');
    await v23.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    expect(await db.select(db.customerTable).get(), isEmpty);
    expect(await _columns(db, 'sales'), contains('credit_applied'));
    await _expectCurrentSchema(db);
  });

  test('a version 24 database without scheduled_visits is rebuilt empty '
      'with it and route_stops.rescheduled_from_date', () async {
    final v24 = AppDatabase(NativeDatabase(file));
    await v24.customStatement('DROP TABLE scheduled_visits');
    await v24.customStatement(
      'ALTER TABLE route_stops DROP COLUMN rescheduled_from_date',
    );
    await v24.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v24.customStatement('PRAGMA user_version = 24');
    await v24.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    expect(await db.select(db.customerTable).get(), isEmpty);
    expect(
      await _columns(db, 'route_stops'),
      contains('rescheduled_from_date'),
    );
    expect(await _columns(db, 'scheduled_visits'), {
      for (final c in db.scheduledVisitTable.$columns) c.name,
    });
    await _expectCurrentSchema(db);
  });

  test('a version 25 database without the rental tables is rebuilt empty '
      'with them', () async {
    final v25 = AppDatabase(NativeDatabase(file));
    for (final table in [
      'product_inclusions',
      'customer_product_credits',
      'customer_rentals',
    ]) {
      await v25.customStatement('DROP TABLE $table');
    }
    await v25.customStatement('ALTER TABLE products DROP COLUMN is_rental');
    await v25.customStatement(
      'ALTER TABLE sale_items DROP COLUMN prepaid_quantity',
    );
    await v25.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v25.customStatement('PRAGMA user_version = 25');
    await v25.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    expect(await db.select(db.customerTable).get(), isEmpty);
    expect(await _columns(db, 'products'), contains('is_rental'));
    expect(await _columns(db, 'sale_items'), contains('prepaid_quantity'));
    expect(await db.select(db.customerRentalTable).get(), isEmpty);
    await _expectCurrentSchema(db);
  });

  test('a version 27 database keeps its rows and gains the rental delivery '
      'tables and container_movements.rental_delivery_id', () async {
    final v27 = AppDatabase(NativeDatabase(file));
    await _dropV34(v27);
    for (final table in [
      'rental_delivery_lines',
      'rental_deliveries',
      'customer_rental_quantity_changes',
    ]) {
      await v27.customStatement('DROP TABLE $table');
    }
    for (final column in ['quantity', 'unit_fee']) {
      await v27.customStatement(
        'ALTER TABLE customer_rentals DROP COLUMN $column',
      );
    }
    for (final column in [
      'rental_delivery_id',
      'rental_start_id',
      'rental_ending_id',
      'rental_quantity_change_id',
    ]) {
      await v27.customStatement(
        'ALTER TABLE container_movements DROP COLUMN $column',
      );
    }
    await v27.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v27.customStatement(
      'INSERT INTO container_movements (container_movement_id, customer_id, '
      'container_type, delivered_quantity, returned_quantity, sale_id) '
      "VALUES ('mov-1', 'c-1', 'BIDON_20L', 3, 1, 'sale-1')",
    );
    await v27.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action) '
      "VALUES ('container_movement', 'mov-1', 'insert')",
    );
    await v27.customStatement(
      'ALTER TABLE balance_corrections DROP COLUMN product_id',
    );
    await v27.customStatement('ALTER TABLE payments DROP COLUMN transfer_date');
    await v27.customStatement('PRAGMA user_version = 27');
    await v27.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    final customer = await db.select(db.customerTable).getSingle();
    expect(customer.name, 'Ana');
    final movement = await db.select(db.containerMovementTable).getSingle();
    expect(movement.containerMovementId, 'mov-1');
    expect(movement.saleId, 'sale-1');
    expect(movement.deliveredQuantity, 3);
    expect(movement.rentalDeliveryId, null);
    expect(await db.select(db.pendingChangeTable).get(), hasLength(1));
    expect(await db.select(db.rentalDeliveryTable).get(), isEmpty);
    expect(await db.select(db.rentalDeliveryLineTable).get(), isEmpty);
  });

  test('a version 28 database keeps its rows and gains '
      'container_movements.rental_start_id and rental_ending_id', () async {
    final v28 = AppDatabase(NativeDatabase(file));
    await _dropV34(v28);
    await v28.customStatement('DROP TABLE customer_rental_quantity_changes');
    for (final column in ['quantity', 'unit_fee']) {
      await v28.customStatement(
        'ALTER TABLE customer_rentals DROP COLUMN $column',
      );
    }
    for (final column in [
      'rental_start_id',
      'rental_ending_id',
      'rental_quantity_change_id',
    ]) {
      await v28.customStatement(
        'ALTER TABLE container_movements DROP COLUMN $column',
      );
    }
    await v28.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v28.customStatement(
      'INSERT INTO container_movements (container_movement_id, customer_id, '
      'container_type, delivered_quantity, returned_quantity, '
      "rental_delivery_id) VALUES ('mov-1', 'c-1', 'BIDON_20L', 3, 1, 'rd-1')",
    );
    await v28.customStatement(
      'INSERT INTO rental_deliveries (rental_delivery_id, customer_id, '
      "delivery_date) VALUES ('rd-1', 'c-1', 0)",
    );
    await v28.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action) '
      "VALUES ('container_movement', 'mov-1', 'insert')",
    );
    await v28.customStatement(
      'ALTER TABLE balance_corrections DROP COLUMN product_id',
    );
    await v28.customStatement('ALTER TABLE payments DROP COLUMN transfer_date');
    await v28.customStatement('PRAGMA user_version = 28');
    await v28.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    final movement = await db.select(db.containerMovementTable).getSingle();
    expect(movement.containerMovementId, 'mov-1');
    expect(movement.rentalDeliveryId, 'rd-1');
    expect(movement.deliveredQuantity, 3);
    expect(movement.rentalStartId, null);
    expect(movement.rentalEndingId, null);
    expect(await db.select(db.rentalDeliveryTable).get(), hasLength(1));
    expect(await db.select(db.pendingChangeTable).get(), hasLength(1));
  });

  test('a version 29 database keeps its rows, its rentals get quantity 1, '
      'and it gains customer_rentals.unit_fee, '
      'container_movements.rental_quantity_change_id and '
      'customer_rental_quantity_changes', () async {
    final v29 = AppDatabase(NativeDatabase(file));
    await _dropV34(v29);
    await v29.customStatement('DROP TABLE customer_rental_quantity_changes');
    for (final column in ['quantity', 'unit_fee']) {
      await v29.customStatement(
        'ALTER TABLE customer_rentals DROP COLUMN $column',
      );
    }
    await v29.customStatement(
      'ALTER TABLE container_movements DROP COLUMN rental_quantity_change_id',
    );
    expect(
      await _columns(v29, 'customer_rentals'),
      isNot(contains('quantity')),
    );
    await v29.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v29.customStatement(
      'INSERT INTO customer_rentals (rental_id, customer_id, product_id, fee, '
      "server_id) VALUES ('rent-1', 'c-1', 'rental', 43000, 80)",
    );
    await v29.customStatement(
      'INSERT INTO container_movements (container_movement_id, customer_id, '
      'container_type, delivered_quantity, returned_quantity, '
      "rental_start_id) VALUES ('mov-1', 'c-1', 'FRIO_Y_CALOR', 1, 0, "
      "'rent-1')",
    );
    await v29.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action) '
      "VALUES ('customer_rental_start', 'rent-1', 'insert')",
    );
    await v29.customStatement(
      'ALTER TABLE balance_corrections DROP COLUMN product_id',
    );
    await v29.customStatement('ALTER TABLE payments DROP COLUMN transfer_date');
    await v29.customStatement('PRAGMA user_version = 29');
    await v29.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    final rental = await db.select(db.customerRentalTable).getSingle();
    expect(rental.rentalId, 'rent-1');
    expect(rental.fee, 43000);
    expect(rental.serverId, 80);
    expect(rental.quantity, 1);
    expect(rental.unitFee, null);
    final movement = await db.select(db.containerMovementTable).getSingle();
    expect(movement.rentalStartId, 'rent-1');
    expect(movement.rentalQuantityChangeId, null);
    expect(await db.select(db.pendingChangeTable).get(), hasLength(1));
    expect(
      await db.select(db.customerRentalQuantityChangeTable).get(),
      isEmpty,
    );
  });

  test('a version 30 database keeps its balance corrections and gains '
      'balance_corrections.product_id', () async {
    final v30 = AppDatabase(NativeDatabase(file));
    await _dropV34(v30);
    await v30.customStatement(
      'ALTER TABLE balance_corrections DROP COLUMN product_id',
    );
    await v30.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v30.customStatement(
      'INSERT INTO balance_corrections (correction_id, customer_id, target, '
      'container_type, counted, seen_balance, reason, corrected_at) '
      "VALUES ('corr-1', 'c-1', 'containers', 'JUG', 3, 5, 'Conteo', 0)",
    );
    await v30.customStatement('ALTER TABLE payments DROP COLUMN transfer_date');
    await v30.customStatement('PRAGMA user_version = 30');
    await v30.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    final row = await db.select(db.balanceCorrectionTable).getSingle();
    expect(row.correctionId, 'corr-1');
    expect(row.containerType, 'JUG');
    expect(row.productId, null);
  });

  test('a version 31 database keeps its payments and gains '
      'payments.transfer_date', () async {
    final v31 = AppDatabase(NativeDatabase(file));
    await _dropV34(v31);
    await v31.customStatement('ALTER TABLE payments DROP COLUMN transfer_date');
    expect(await _columns(v31, 'payments'), isNot(contains('transfer_date')));
    await v31.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v31.customStatement(
      'INSERT INTO payments (payment_id, customer_id, amount, payment_method) '
      "VALUES ('pay-1', 'c-1', 4000, 'TRANSFERENCIA')",
    );
    await v31.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action) '
      "VALUES ('payment', 'pay-1', 'insert')",
    );
    await v31.customStatement('PRAGMA user_version = 31');
    await v31.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    expect(await _columns(db, 'payments'), contains('transfer_date'));
    final payment = await db.select(db.paymentTable).getSingle();
    expect(payment.paymentId, 'pay-1');
    expect(payment.amount, 4000);
    expect(payment.paymentMethod, 'TRANSFERENCIA');
    expect(payment.transferDate, null);
    expect(await db.select(db.pendingChangeTable).get(), hasLength(1));
  });

  test(
    'a version 32 database keeps its rows and gains driver_expenses',
    () async {
      final v32 = AppDatabase(NativeDatabase(file));
      await _dropV34(v32);
      await v32.customStatement('DROP TABLE driver_expenses');
      expect(
        await v32
            .customSelect(
              "SELECT name FROM sqlite_master WHERE name = 'driver_expenses'",
            )
            .get(),
        isEmpty,
      );
      await v32.customStatement(
        "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
      );
      await v32.customStatement(
        'INSERT INTO payments (payment_id, customer_id, amount, payment_method, '
        "transfer_date) VALUES ('pay-1', 'c-1', 4000, 'TRANSFERENCIA', 0)",
      );
      await v32.customStatement(
        'INSERT INTO pending_changes (entity, entity_id, action) '
        "VALUES ('payment', 'pay-1', 'insert')",
      );
      await v32.customStatement('PRAGMA user_version = 32');
      await v32.close();

      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);

      expect(await _userVersion(db), db.schemaVersion);
      await _expectCurrentSchema(db);
      final payment = await db.select(db.paymentTable).getSingle();
      expect(payment.paymentId, 'pay-1');
      expect(payment.amount, 4000);
      expect(payment.transferDate, DateTime.fromMillisecondsSinceEpoch(0));
      expect(await db.select(db.pendingChangeTable).get(), hasLength(1));
      expect(await db.select(db.driverExpenseTable).get(), isEmpty);
      expect(await _columnTypes(db, 'driver_expenses'), {
        'expense_id': 'TEXT',
        'category': 'TEXT',
        'amount': 'INTEGER',
        'note': 'TEXT',
        'spent_at': 'INTEGER',
        'origin': 'TEXT',
        'route_server_id': 'INTEGER',
        'cancelled_at': 'INTEGER',
        'cancellation_reason': 'TEXT',
        'created_at': 'INTEGER',
        'last_modified_date': 'INTEGER',
        'enabled': 'INTEGER',
        'server_id': 'INTEGER',
      });
    },
  );

  test('a version 33 database keeps its rows and gains rental_prepayments '
      'and the rental\'s prepaid columns', () async {
    final v33 = AppDatabase(NativeDatabase(file));
    await _dropV34(v33);
    expect(
      await _columns(v33, 'customer_rentals'),
      isNot(contains('paid_until')),
    );
    await v33.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v33.customStatement(
      'INSERT INTO customer_rentals (rental_id, customer_id, product_id, '
      'next_charge_on, fee, quantity, server_id) '
      "VALUES ('r-1', 'c-1', 'p-1', '2026-12-15', 43000, 2, 80)",
    );
    await v33.customStatement(
      'INSERT INTO driver_expenses (expense_id, category, amount, spent_at) '
      "VALUES ('e-1', 'CNG', 5000, 0)",
    );
    await v33.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action) '
      "VALUES ('driver_expense', 'e-1', 'insert')",
    );
    await v33.customStatement('PRAGMA user_version = 33');
    await v33.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    final rental = await db.select(db.customerRentalTable).getSingle();
    expect(
      [rental.rentalId, rental.fee, rental.quantity, rental.serverId],
      ['r-1', 43000, 2, 80],
    );
    expect(rental.nextChargeOn, '2026-12-15');
    expect(
      [rental.prepaidPeriods, rental.paidUntil, rental.nextDueOn],
      [null, null, null],
    );
    expect((await db.select(db.driverExpenseTable).getSingle()).amount, 5000);
    expect(await db.select(db.pendingChangeTable).get(), hasLength(1));
    expect(await db.select(db.rentalPrepaymentTable).get(), isEmpty);
    expect(await _columnTypes(db, 'rental_prepayments'), {
      'prepayment_id': 'TEXT',
      'rental_id': 'TEXT',
      'customer_id': 'TEXT',
      'periods': 'INTEGER',
      'period_fee': 'INTEGER',
      'amount': 'INTEGER',
      'payment_method': 'TEXT',
      // Created at the current version: with the mixed parts of v40.
      'cash_amount': 'INTEGER',
      'transfer_amount': 'INTEGER',
      'transfer_date': 'TEXT',
      'visit_id': 'TEXT',
      'recorded_at': 'INTEGER',
      'consumed_periods': 'INTEGER',
      'cancelled_at': 'INTEGER',
      'cancellation_reason': 'TEXT',
      'created_at': 'INTEGER',
      'last_modified_date': 'INTEGER',
      'enabled': 'INTEGER',
      'server_id': 'INTEGER',
    });
  });

  test('a version 34 database keeps its pending changes, which gain '
      'reference_retries at 0 (S5)', () async {
    final v34 = AppDatabase(NativeDatabase(file));
    await _dropV35(v34);
    expect(
      await _columns(v34, 'pending_changes'),
      isNot(contains('reference_retries')),
    );
    await v34.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action, payload, '
      "status, rejection_reason) VALUES ('payment', 'pay-1', 'insert', "
      "'{\"transaction_uuid\":\"t-1\"}', 'pending', NULL), "
      "('sale', 'sale-1', 'insert', NULL, 'rejected', 'Venta inválida.')",
    );
    await v34.customStatement('PRAGMA user_version = 34');
    await v34.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    final changes = await (db.select(
      db.pendingChangeTable,
    )..orderBy([(t) => OrderingTerm.asc(t.pendingChangeId)])).get();
    expect(
      [
        for (final c in changes)
          (
            c.entity,
            c.entityId,
            c.payload,
            c.status,
            c.rejectionReason,
            c.referenceRetries,
          ),
      ],
      [
        ('payment', 'pay-1', '{"transaction_uuid":"t-1"}', 'pending', null, 0),
        ('sale', 'sale-1', null, 'rejected', 'Venta inválida.', 0),
      ],
    );
  });

  test('a version 35 database keeps its rows and gains the empty '
      'downloaded history cache (S3)', () async {
    final v35 = AppDatabase(NativeDatabase(file));
    await _dropV36(v35);
    await v35.customStatement(
      "INSERT INTO customers (customer_id, name, server_id) "
      "VALUES ('c-1', 'Ana', 10)",
    );
    await v35.customStatement(
      'INSERT INTO payments (payment_id, customer_id, amount, payment_method) '
      "VALUES ('pay-1', 'c-1', 4000, 'EFECTIVO')",
    );
    await v35.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action) '
      "VALUES ('payment', 'pay-1', 'insert')",
    );
    await v35.customStatement('PRAGMA user_version = 35');
    await v35.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    expect((await db.select(db.customerTable).getSingle()).serverId, 10);
    expect((await db.select(db.paymentTable).getSingle()).amount, 4000);
    expect(await db.select(db.pendingChangeTable).get(), hasLength(1));
    expect(await db.select(db.customerHistoryRecordTable).get(), isEmpty);
    expect(await db.select(db.customerHistoryStateTable).get(), isEmpty);
    expect(await _columnTypes(db, 'customer_history_records'), {
      'kind': 'TEXT',
      'server_id': 'INTEGER',
      'client_uuid': 'TEXT',
      'customer_id': 'TEXT',
      'occurred_at': 'INTEGER',
      'payload': 'TEXT',
      'server_visit_id': 'INTEGER',
      'server_sale_id': 'INTEGER',
      'reverses_server_id': 'INTEGER',
      'listed': 'INTEGER',
    });
    expect(await _columnTypes(db, 'customer_history_states'), {
      'customer_id': 'TEXT',
      'next_before': 'TEXT',
      'fully_downloaded': 'INTEGER',
      'last_fetched_at': 'INTEGER',
    });
  });

  test('a version 36 database keeps its route stops, which gain '
      'added_by_driver false (S5)', () async {
    final v36 = AppDatabase(NativeDatabase(file));
    await _dropV37(v36);
    expect(
      await _columns(v36, 'route_stops'),
      isNot(contains('added_by_driver')),
    );
    await v36.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v36.customStatement(
      "INSERT INTO routes (route_id, route_date) VALUES ('r-1', '2026-12-22')",
    );
    await v36.customStatement(
      'INSERT INTO route_stops (route_stop_id, route_id, customer_id, '
      'sequence, scheduled_at, server_id) VALUES '
      "('s-1', 'r-1', 'c-1', 1, 0, 71), ('s-2', 'r-1', 'c-1', 2, 0, NULL)",
    );
    await v36.customStatement('PRAGMA user_version = 36');
    await v36.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    final stops = await (db.select(
      db.routeStopTable,
    )..orderBy([(t) => OrderingTerm.asc(t.sequence)])).get();
    expect(
      [for (final s in stops) (s.routeStopId, s.serverId, s.addedByDriver)],
      [('s-1', 71, false), ('s-2', null, false)],
    );
    expect(
      (await _columnTypes(db, 'route_stops'))['added_by_driver'],
      'INTEGER',
    );
  });

  test('a version 37 database keeps its rows and gains the empty weekly '
      'folders cache (S6)', () async {
    final v37 = AppDatabase(NativeDatabase(file));
    await _dropV38(v37);
    await v37.customStatement(
      "INSERT INTO customers (customer_id, name, server_id) "
      "VALUES ('c-1', 'Ana', 11)",
    );
    expect(await _columns(v37, 'folder_days'), isEmpty);
    expect(await _columns(v37, 'folder_entries'), isEmpty);
    await v37.customStatement('PRAGMA user_version = 37');
    await v37.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    expect(
      [for (final c in await db.select(db.customerTable).get()) c.serverId],
      [11],
    );
    expect(await db.select(db.folderDayTable).get(), isEmpty);
    expect(await db.select(db.folderEntryTable).get(), isEmpty);
    expect(await _columnTypes(db, 'folder_entries'), {
      'day_of_week': 'INTEGER',
      'folder_order': 'INTEGER',
      'server_customer_id': 'INTEGER',
      'placed': 'INTEGER',
      'name': 'TEXT',
      'street': 'TEXT',
      'neighborhood': 'TEXT',
      'window_start': 'TEXT',
      'window_end': 'TEXT',
    });
    expect(await _columnTypes(db, 'folder_days'), {
      'day_of_week': 'INTEGER',
      'last_change_by': 'TEXT',
      'last_change_source': 'TEXT',
      'last_change_at': 'INTEGER',
      'fetched_at': 'INTEGER',
    });
  });

  test('a version 38 database keeps its payments, which gain an empty '
      'payments.operation_id (field-test-8 S7)', () async {
    final v38 = AppDatabase(NativeDatabase(file));
    await _dropV39(v38);
    expect(await _columns(v38, 'payments'), isNot(contains('operation_id')));
    await v38.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v38.customStatement(
      'INSERT INTO payments (payment_id, customer_id, amount, payment_method, '
      "sale_id) VALUES ('pay-1', 'c-1', 6500, 'EFECTIVO', NULL), "
      "('pay-2', 'c-1', 4000, 'TRANSFERENCIA', NULL)",
    );
    await v38.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action) '
      "VALUES ('payment', 'pay-1', 'insert')",
    );
    await v38.customStatement('PRAGMA user_version = 38');
    await v38.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    expect(
      await _columnTypes(db, 'payments'),
      containsPair('operation_id', 'TEXT'),
    );
    final stored = await (db.select(
      db.paymentTable,
    )..orderBy([(t) => OrderingTerm.asc(t.paymentId)])).get();
    expect(
      [
        for (final p in stored)
          (p.paymentId, p.amount, p.paymentMethod, p.operationId),
      ],
      [
        ('pay-1', 6500, 'EFECTIVO', null),
        ('pay-2', 4000, 'TRANSFERENCIA', null),
      ],
    );
    expect(await db.select(db.pendingChangeTable).get(), hasLength(1));
  });

  test('a version 39 database keeps its rental prepayments, which gain empty '
      'cash_amount and transfer_amount (field-test-8 S4)', () async {
    final v39 = AppDatabase(NativeDatabase(file));
    await _dropV40(v39);
    expect(
      await _columns(v39, 'rental_prepayments'),
      isNot(contains('cash_amount')),
    );
    await v39.customStatement(
      'INSERT INTO rental_prepayments (prepayment_id, rental_id, customer_id, '
      'periods, period_fee, amount, payment_method, recorded_at) VALUES '
      "('p-1', 'r-1', 'c-1', 2, 43000, 86000, 'CASH', 0), "
      "('p-2', 'r-1', 'c-1', 1, 43000, 43000, 'TRANSFER', 0)",
    );
    await v39.customStatement('PRAGMA user_version = 39');
    await v39.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    final types = await _columnTypes(db, 'rental_prepayments');
    expect(types['cash_amount'], 'INTEGER');
    expect(types['transfer_amount'], 'INTEGER');
    final stored = await (db.select(
      db.rentalPrepaymentTable,
    )..orderBy([(t) => OrderingTerm.asc(t.prepaymentId)])).get();
    expect(
      [
        for (final p in stored)
          (
            p.prepaymentId,
            p.amount,
            p.paymentMethod,
            p.cashAmount,
            p.transferAmount,
          ),
      ],
      [
        ('p-1', 86000, 'CASH', null, null),
        ('p-2', 43000, 'TRANSFER', null, null),
      ],
    );
  });

  test('an older development database is rebuilt empty with the current '
      'schema', () async {
    await _writeV16Database(file);

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await db.select(db.customerTable).get(), isEmpty);
    expect(await db.select(db.routeTable).get(), isEmpty);
    expect(await db.select(db.routeStopTable).get(), isEmpty);
    await _expectCurrentSchema(db);
    expect(await _userVersion(db), db.schemaVersion);
  });

  test('reopening a rebuilt database keeps the data written after the '
      'rebuild', () async {
    await _writeV16Database(file);

    final first = AppDatabase(NativeDatabase(file));
    await first.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-2', 'Bea')",
    );
    await first.close();

    final second = AppDatabase(NativeDatabase(file));
    addTearDown(second.close);

    final customers = await second.select(second.customerTable).get();
    expect(customers.map((c) => c.customerId), ['c-2']);
    expect(await _userVersion(second), second.schemaVersion);
  });
  test('a version 27 database keeps its payments and their pending changes '
      'and gains payments.transfer_date', () async {
    final v27 = AppDatabase(NativeDatabase(file));
    await _dropV34(v27);
    for (final t in [
      'rental_delivery_lines',
      'rental_deliveries',
      'customer_rental_quantity_changes',
      'driver_expenses',
    ]) {
      await v27.customStatement('DROP TABLE $t');
    }
    for (final c in ['quantity', 'unit_fee']) {
      await v27.customStatement('ALTER TABLE customer_rentals DROP COLUMN $c');
    }
    for (final c in [
      'rental_delivery_id',
      'rental_start_id',
      'rental_ending_id',
      'rental_quantity_change_id',
    ]) {
      await v27.customStatement(
        'ALTER TABLE container_movements DROP COLUMN $c',
      );
    }
    await v27.customStatement(
      'ALTER TABLE balance_corrections DROP COLUMN product_id',
    );
    await v27.customStatement('ALTER TABLE payments DROP COLUMN transfer_date');
    await v27.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v27.customStatement(
      'INSERT INTO payments (payment_id, customer_id, amount, payment_method, '
      "status, server_id) VALUES ('pay-1', 'c-1', 4000, 'TRANSFERENCIA', "
      "'cancelled', 7)",
    );
    await v27.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action, payload) '
      "VALUES ('payment', 'pay-1', 'insert', '{\"transaction_uuid\":\"t-1\"}')",
    );
    await v27.customStatement('PRAGMA user_version = 27');
    await v27.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    final p = await db.select(db.paymentTable).getSingle();
    expect(
      [p.paymentId, p.amount, p.status, p.serverId, p.transferDate],
      ['pay-1', 4000, 'cancelled', 7, null],
    );
    final change = await db.select(db.pendingChangeTable).getSingle();
    expect(change.payload, '{"transaction_uuid":"t-1"}');
  });

  test('an upgrade that fails midway leaves the database at its previous '
      'version with none of its changes, and the next launch migrates it '
      '(S4)', () async {
    // A version 31 database whose customer_rentals already has next_due_on,
    // so the 33 -> 34 step fails after the 31 -> 32 and 32 -> 33 steps ran.
    final v31 = AppDatabase(NativeDatabase(file));
    await _dropV35(v31);
    await v31.customStatement('DROP TABLE rental_prepayments');
    for (final c in ['prepaid_periods', 'paid_until']) {
      await v31.customStatement('ALTER TABLE customer_rentals DROP COLUMN $c');
    }
    await v31.customStatement('DROP TABLE driver_expenses');
    await v31.customStatement('ALTER TABLE payments DROP COLUMN transfer_date');
    await v31.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v31.customStatement(
      'INSERT INTO payments (payment_id, customer_id, amount, payment_method) '
      "VALUES ('pay-1', 'c-1', 4000, 'TRANSFERENCIA')",
    );
    await v31.customStatement('PRAGMA user_version = 31');
    await v31.close();

    final failing = AppDatabase(NativeDatabase(file));
    await expectLater(
      failing.customSelect('SELECT 1').get(),
      throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('duplicate column name: next_due_on'),
        ),
      ),
    );
    await failing.close().catchError((_) {});

    final after = await _inspect(file, [
      'payments',
      'customer_rentals',
      'driver_expenses',
      'rental_prepayments',
    ]);
    expect(after.version, 31);
    expect(after.columns['payments'], isNot(contains('transfer_date')));
    expect(after.columns['driver_expenses'], isEmpty);
    expect(after.columns['rental_prepayments'], isEmpty);
    expect(
      after.columns['customer_rentals'],
      isNot(anyOf(contains('prepaid_periods'), contains('paid_until'))),
    );

    // The cause goes away (as a lock released by another writer would).
    final cleanup = NativeDatabase(file);
    await cleanup.ensureOpen(_ProbeUser());
    await cleanup.runCustom(
      'ALTER TABLE customer_rentals DROP COLUMN next_due_on',
    );
    await cleanup.runCustom('PRAGMA user_version = 31');
    await cleanup.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);
    expect(await _userVersion(db), db.schemaVersion);
    await _expectCurrentSchema(db);
    final payment = await db.select(db.paymentTable).getSingle();
    expect([payment.paymentId, payment.transferDate], ['pay-1', null]);
  });

  test('a pre-27 rebuild that fails midway drops nothing (S4)', () async {
    final legacy = NativeDatabase(
      file,
      setup: (raw) {
        raw.execute('''
          CREATE TABLE sales (sale_id TEXT PRIMARY KEY, total REAL);
          INSERT INTO sales VALUES ('s-1', 1.5);
          CREATE TABLE foo (a TEXT);
          CREATE INDEX customers ON foo (a);
          PRAGMA user_version = 22;
        ''');
      },
    );
    await legacy.ensureOpen(_VersionUser(22));
    await legacy.close();

    final failing = AppDatabase(NativeDatabase(file));
    await expectLater(
      failing.customSelect('SELECT 1').get(),
      throwsA(
        isA<Exception>().having(
          (e) => '$e',
          'message',
          contains('already an index named customers'),
        ),
      ),
    );
    await failing.close().catchError((_) {});

    final after = await _inspect(file, ['sales']);
    expect(after.version, 22);
    expect(after.columns['sales'], {'sale_id', 'total'});
  });

  test('every connection is opened with a 5 second busy timeout', () async {
    final db = AppDatabase(
      NativeDatabase(file, setup: AppDatabase.configureConnection),
    );
    addTearDown(db.close);

    final row = await db.customSelect('PRAGMA busy_timeout').getSingle();
    expect(row.data.values.single, 5000);
  });
}
