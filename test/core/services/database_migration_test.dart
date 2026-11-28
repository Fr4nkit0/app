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

Future<int> _userVersion(AppDatabase db) async =>
    (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
      'user_version',
    );

/// Takes a database built at the current schema back to version 22: no
/// `scheduled_visits` and no `route_stops.rescheduled_from_date`.
Future<void> _dropV23Additions(AppDatabase db) async {
  await db.customStatement('DROP TABLE scheduled_visits');
  await db.customStatement(
    'ALTER TABLE route_stops DROP COLUMN rescheduled_from_date',
  );
}

Future<Set<String>> _columns(AppDatabase db, String table) async => {
  for (final row in await db.customSelect('PRAGMA table_info($table)').get())
    row.read<String>('name'),
};

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('marilin_migration_test_');
    file = File('${dir.path}/app.sqlite');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  test('the schema version is 23', () {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    expect(db.schemaVersion, 23);
  });

  test('a version 22 database gains scheduled_visits and '
      'route_stops.rescheduled_from_date and keeps its stops and unsent '
      'changes', () async {
    final v22 = AppDatabase(NativeDatabase(file));
    await _dropV23Additions(v22);
    await v22.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v22.customStatement(
      "INSERT INTO routes (route_id, route_date) VALUES ('r-1', '2026-11-25')",
    );
    await v22.customStatement(
      'INSERT INTO route_stops (route_stop_id, route_id, customer_id, '
      "sequence, scheduled_at, status) VALUES ('s-1', 'r-1', 'c-1', 2, 0, "
      "'rescheduled')",
    );
    await v22.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action) '
      "VALUES ('route_stop', 's-1', 'insert')",
    );
    await v22.customStatement('PRAGMA user_version = 22');
    await v22.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), 23);
    expect(
      (await db.select(db.routeStopTable).get()).map(
        (s) => (s.routeStopId, s.sequence, s.status, s.rescheduledFromDate),
      ),
      [('s-1', 2, 'rescheduled', null)],
    );
    expect(
      (await db.select(db.pendingChangeTable).get()).map((c) => c.entityId),
      ['s-1'],
    );
    expect(await _columns(db, 'scheduled_visits'), {
      for (final c in db.scheduledVisitTable.$columns) c.name,
    });
    expect(await db.select(db.scheduledVisitTable).get(), isEmpty);
  });

  test('a version 21 database drops the unique phone rule and keeps its '
      'customers, their related rows and unsent changes', () async {
    // A v21 database: the current schema with customers.phone UNIQUE.
    final v21 = AppDatabase(NativeDatabase(file));
    final createSql =
        (await v21
                .customSelect(
                  "SELECT sql FROM sqlite_master WHERE name = 'customers'",
                )
                .getSingle())
            .read<String>('sql');
    final uniqueSql = createSql.replaceFirst(
      '"phone" TEXT NULL',
      '"phone" TEXT NULL UNIQUE',
    );
    expect(uniqueSql, isNot(createSql), reason: 'v21 phone rule not applied');
    await v21.customStatement('DROP TABLE customers');
    await v21.customStatement(uniqueSql);
    await v21.customStatement(
      'INSERT INTO customers (customer_id, name, phone, server_id, is_cover) '
      "VALUES ('c-1', 'Ana', '387555', 11, 1), ('c-2', 'Bea', NULL, NULL, 0)",
    );
    await v21.customStatement(
      'INSERT INTO customer_addresses (address_id, customer_id, street) '
      "VALUES ('a-1', 'c-1', 'Belgrano 100')",
    );
    await v21.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action) '
      "VALUES ('customer', 'c-2', 'insert')",
    );
    await _dropV23Additions(v21);
    await v21.customStatement('PRAGMA user_version = 21');
    await v21.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), 23);
    expect(
      (await db.select(db.customerTable).get()).map(
        (c) => (c.customerId, c.name, c.phone, c.serverId, c.isCover),
      ),
      unorderedEquals([
        ('c-1', 'Ana', '387555', 11, true),
        ('c-2', 'Bea', null, null, false),
      ]),
    );
    expect(
      (await db.select(db.customerAddressTable).get()).map(
        (a) => (a.addressId, a.customerId),
      ),
      [('a-1', 'c-1')],
    );
    expect(
      (await db.select(db.pendingChangeTable).get()).map((c) => c.entityId),
      ['c-2'],
    );
    expect(await _columns(db, 'customers'), {
      for (final c in db.customerTable.$columns) c.name,
    });

    await db.customStatement(
      'INSERT INTO customers (customer_id, name, phone) '
      "VALUES ('c-3', 'Caro', '387555')",
    );
    expect(
      (await (db.select(
        db.customerTable,
      )..where((t) => t.phone.equals('387555'))).get()).map(
        (c) => c.customerId,
      ),
      unorderedEquals(['c-1', 'c-3']),
    );
  });

  for (final from in [18, 19, 20, 21]) {
    for (final foreignKeys in [false, true]) {
      test('a version $from database (foreign_keys=$foreignKeys) drops the '
          'unique phone rule and keeps customers and their dependents', () async {
        final old = AppDatabase(NativeDatabase(file));
        final createSql =
            (await old
                    .customSelect(
                      "SELECT sql FROM sqlite_master WHERE name = 'customers'",
                    )
                    .getSingle())
                .read<String>('sql');
        await old.customStatement('DROP TABLE customers');
        await old.customStatement(
          createSql.replaceFirst(
            '"phone" TEXT NULL',
            '"phone" TEXT NULL UNIQUE',
          ),
        );
        if (from <= 20) {
          await old.customStatement('DROP TABLE route_container_loads');
        }
        if (from <= 19) {
          await old.customStatement(
            'ALTER TABLE route_stops DROP COLUMN position',
          );
        }
        if (from == 18) {
          await old.customStatement('DROP TABLE balance_corrections');
        }
        await old.customStatement(
          'INSERT INTO customers (customer_id, name, phone, server_id, '
          "is_cover) VALUES ('c-1', 'Ana', '387555', 11, 1), "
          "('c-2', 'Bea', NULL, NULL, 0), ('c-3', 'Caro', '', 12, 0)",
        );
        await old.customStatement(
          'INSERT INTO customer_addresses (address_id, customer_id, street) '
          "VALUES ('a-1', 'c-1', 'X')",
        );
        await old.customStatement(
          "INSERT INTO routes (route_id, route_date) VALUES ('r-1', '2026-11-25')",
        );
        await old.customStatement(
          'INSERT INTO route_stops (route_stop_id, route_id, customer_id, '
          "sequence, scheduled_at) VALUES ('s-1', 'r-1', 'c-1', 1, 0)",
        );
        await old.customStatement(
          'INSERT INTO pending_changes (entity, entity_id, action) '
          "VALUES ('customer', 'c-2', 'insert')",
        );
        await _dropV23Additions(old);
        await old.customStatement('PRAGMA user_version = $from');
        Future<List<Map<String, Object?>>> customers(AppDatabase d) async => [
          for (final r
              in await d
                  .customSelect('SELECT * FROM customers ORDER BY customer_id')
                  .get())
            r.data,
        ];
        final before = await customers(old);
        await old.close();

        final db = AppDatabase(
          NativeDatabase(
            file,
            setup: foreignKeys
                ? (raw) => raw.execute('PRAGMA foreign_keys = ON')
                : null,
          ),
        );
        addTearDown(db.close);

        expect(await _userVersion(db), 23);
        expect(await customers(db), before);
        expect(
          (await db
                  .customSelect(
                    "SELECT sql FROM sqlite_master WHERE name = 'customers'",
                  )
                  .getSingle())
              .read<String>('sql'),
          createSql,
        );
        expect(
          await db
              .customSelect(
                "SELECT name FROM sqlite_master "
                "WHERE sql LIKE '%tmp_for_copy%'",
              )
              .get(),
          isEmpty,
        );
        expect(
          await db.customSelect('PRAGMA foreign_key_check').get(),
          isEmpty,
        );
        expect(
          (await db.select(db.customerAddressTable).get()).single.customerId,
          'c-1',
        );
        expect(
          (await db.select(db.routeStopTable).get()).single.routeStopId,
          's-1',
        );
        expect(
          (await db.select(db.pendingChangeTable).get()).single.entityId,
          'c-2',
        );
        await db.customStatement(
          'INSERT INTO customers (customer_id, name, phone) '
          "VALUES ('c-9', 'Zoe', '387555')",
        );
      });
    }
  }

  test('a version 18 database gains balance_corrections and keeps its '
      'data and unsent changes', () async {
    // A v18 database: the current schema without balance_corrections,
    // route_stops.position and route_container_loads.
    final v18 = AppDatabase(NativeDatabase(file));
    await v18.customStatement('DROP TABLE route_container_loads');
    await v18.customStatement('DROP TABLE balance_corrections');
    await v18.customStatement('ALTER TABLE route_stops DROP COLUMN position');
    await v18.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v18.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action) '
      "VALUES ('customer', 'c-1', 'insert')",
    );
    await v18.customStatement(
      "INSERT INTO routes (route_id, route_date) VALUES ('r-1', '2026-11-25')",
    );
    await v18.customStatement(
      'INSERT INTO route_stops (route_stop_id, route_id, customer_id, '
      "sequence, scheduled_at) VALUES ('s-1', 'r-1', 'c-1', 3, 0)",
    );
    await _dropV23Additions(v18);
    await v18.customStatement('PRAGMA user_version = 18');
    await v18.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), 23);
    expect((await db.select(db.customerTable).get()).map((c) => c.customerId), [
      'c-1',
    ]);
    expect(
      (await db.select(db.pendingChangeTable).get()).map((c) => c.entityId),
      ['c-1'],
    );
    expect(await _columns(db, 'balance_corrections'), {
      for (final c in db.balanceCorrectionTable.$columns) c.name,
    });
    expect(
      (await db.select(db.routeStopTable).get()).map(
        (s) => (s.routeStopId, s.sequence, s.position),
      ),
      [('s-1', 3, null)],
    );
    expect(await _columns(db, 'route_stops'), contains('position'));
  });

  test('a version 19 database gains route_stops.position and keeps its '
      'stops and unsent changes', () async {
    // A v19 database: the current schema without route_stops.position and
    // route_container_loads.
    final v19 = AppDatabase(NativeDatabase(file));
    await v19.customStatement('DROP TABLE route_container_loads');
    await v19.customStatement('ALTER TABLE route_stops DROP COLUMN position');
    await v19.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v19.customStatement(
      "INSERT INTO routes (route_id, route_date) VALUES ('r-1', '2026-11-25')",
    );
    await v19.customStatement(
      'INSERT INTO route_stops (route_stop_id, route_id, customer_id, '
      "sequence, scheduled_at) VALUES ('s-1', 'r-1', 'c-1', 3, 0)",
    );
    await v19.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action) '
      "VALUES ('route_stop', 's-1', 'update')",
    );
    await _dropV23Additions(v19);
    await v19.customStatement('PRAGMA user_version = 19');
    await v19.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), 23);
    final stops = await db.select(db.routeStopTable).get();
    expect(stops.map((s) => (s.routeStopId, s.sequence, s.position)), [
      ('s-1', 3, null),
    ]);
    expect(
      (await db.select(db.pendingChangeTable).get()).map((c) => c.entityId),
      ['s-1'],
    );
    expect(await _columns(db, 'route_stops'), {
      for (final c in db.routeStopTable.$columns) c.name,
    });
  });

  test('a version 20 database gains route_container_loads and keeps its '
      'data and unsent changes', () async {
    // A v20 database: the current schema without route_container_loads.
    final v20 = AppDatabase(NativeDatabase(file));
    await v20.customStatement('DROP TABLE route_container_loads');
    await v20.customStatement(
      "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
    );
    await v20.customStatement(
      "INSERT INTO routes (route_id, route_date) VALUES ('r-1', '2026-11-25')",
    );
    await v20.customStatement(
      'INSERT INTO route_stops (route_stop_id, route_id, customer_id, '
      "sequence, scheduled_at, position) VALUES ('s-1', 'r-1', 'c-1', 3, 0, 2)",
    );
    await v20.customStatement(
      'INSERT INTO pending_changes (entity, entity_id, action) '
      "VALUES ('route_stop', 's-1', 'update')",
    );
    await _dropV23Additions(v20);
    await v20.customStatement('PRAGMA user_version = 20');
    await v20.close();

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await _userVersion(db), 23);
    expect(
      (await db.select(db.routeStopTable).get()).map(
        (s) => (s.routeStopId, s.sequence, s.position),
      ),
      [('s-1', 3, 2)],
    );
    expect(
      (await db.select(db.pendingChangeTable).get()).map((c) => c.entityId),
      ['s-1'],
    );
    expect(await _columns(db, 'route_container_loads'), {
      for (final c in db.routeContainerLoadTable.$columns) c.name,
    });
    expect(await db.select(db.routeContainerLoadTable).get(), isEmpty);
  });

  test(
    'a fresh install creates every table with the current columns',
    () async {
      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);

      expect(await _userVersion(db), 23);
      for (final table in db.allTables) {
        expect(await _columns(db, table.actualTableName), {
          for (final c in table.$columns) c.name,
        }, reason: table.actualTableName);
      }
      expect(
        await _columns(db, 'route_stops'),
        allOf(
          containsAll(['is_requested', 'note', 'scheduled_visit_id']),
          isNot(contains('notes')),
        ),
      );
    },
  );

  test('an older development database is rebuilt empty with the current '
      'schema', () async {
    await _writeV16Database(file);

    final db = AppDatabase(NativeDatabase(file));
    addTearDown(db.close);

    expect(await db.select(db.customerTable).get(), isEmpty);
    expect(await db.select(db.routeTable).get(), isEmpty);
    expect(await db.select(db.routeStopTable).get(), isEmpty);
    for (final table in db.allTables) {
      expect(await _columns(db, table.actualTableName), {
        for (final c in table.$columns) c.name,
      }, reason: table.actualTableName);
    }
    expect(await _userVersion(db), 23);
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
    expect(await _userVersion(second), 23);
  });

  for (final foreignKeys in [false, true]) {
    test('a version 22 database (foreign_keys=$foreignKeys) ends with the '
        'fresh-install schema and accepts a scheduled visit', () async {
      final fresh = AppDatabase(NativeDatabase.memory());
      final freshSql =
          (await fresh
                  .customSelect(
                    "SELECT sql FROM sqlite_master WHERE name = 'scheduled_visits'",
                  )
                  .getSingle())
              .read<String>('sql');
      await fresh.close();
      final v22 = AppDatabase(NativeDatabase(file));
      await _dropV23Additions(v22);
      await v22.customStatement(
        "INSERT INTO customers (customer_id, name) VALUES ('c-1', 'Ana')",
      );
      await v22.customStatement(
        "INSERT INTO routes (route_id, route_date) VALUES ('r-1', '2026-11-25')",
      );
      await v22.customStatement(
        'INSERT INTO route_stops (route_stop_id, '
        "route_id, customer_id, sequence, scheduled_at) "
        "VALUES ('s-1', 'r-1', 'c-1', 1, 0)",
      );
      await v22.customStatement('PRAGMA user_version = 22');
      await v22.close();
      final db = AppDatabase(
        NativeDatabase(
          file,
          setup: foreignKeys
              ? (raw) => raw.execute('PRAGMA foreign_keys = ON')
              : null,
        ),
      );
      addTearDown(db.close);
      for (final table in db.allTables) {
        expect(await _columns(db, table.actualTableName), {
          for (final c in table.$columns) c.name,
        }, reason: table.actualTableName);
      }
      expect(
        (await db
                .customSelect(
                  "SELECT sql FROM sqlite_master WHERE name = 'scheduled_visits'",
                )
                .getSingle())
            .read<String>('sql'),
        freshSql,
      );
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
      await db
          .into(db.scheduledVisitTable)
          .insert(
            ScheduledVisitTableCompanion.insert(
              rescheduledFromStopId: 's-1',
              date: DateTime(2026, 11, 27),
            ),
          );
      expect(await db.select(db.scheduledVisitTable).get(), hasLength(1));
    });
  }
}
