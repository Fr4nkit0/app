import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/navigation/root_shell.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/folders/data/remote/folders_remote.dart';
import 'package:app/features/folders/data/repositories/drift.folders.repository.dart';
import 'package:app/features/folders/domain/folders_failure.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/folders/domain/usecases/refresh_folders.usecase.dart';
import 'package:app/features/folders/presentation/providers/folders_providers.dart';
import 'package:app/features/folders/presentation/screens/folders_screen.dart';
import 'package:app/features/folders/presentation/widgets/folder_day_selector.dart';
import 'package:app/features/sync/domain/models/sync_status.dart';
import 'package:app/features/sync/presentation/providers/sync_providers.dart';

import '../../support/fake_http_adapter.dart';
import 'fake_folders_remote.dart';
import 'folders_fixture.dart';

/// Verbatim L9-shaped body as raw JSON text.
const l9 = '''{"data":{"days":[
{"day_of_week":1,"last_change":{"by":"Marta","source":"web","at":"2026-12-20T18:30:00-03:00"},"customers":[
 {"customer_id":7,"order":1,"placed":true,"name":"A","street":null,"neighborhood":null,"window_start":null,"window_end":null},
 {"customer_id":5,"order":2,"placed":false,"name":"B","street":"S","neighborhood":"N","window_start":"08:00","window_end":"09:30"}]},
{"day_of_week":2,"last_change":null,"customers":[]},
{"day_of_week":3,"last_change":null,"customers":[{"customer_id":5,"order":1,"placed":true,"name":"B","street":"S","neighborhood":"N","window_start":null,"window_end":null}]},
{"day_of_week":4,"last_change":null,"customers":[]},
{"day_of_week":5,"last_change":null,"customers":[]},
{"day_of_week":6,"last_change":null,"customers":[]}]},"message":null}''';

Future<String> tableDump(AppDatabase db) async {
  final a = await db.customSelect('SELECT * FROM folder_days ORDER BY 1').get();
  final b = await db
      .customSelect('SELECT * FROM folder_entries ORDER BY 1,2')
      .get();
  return [
    for (final r in [...a, ...b]) r.data.toString(),
  ].join('\n');
}

void main() {
  group('parse L9', () {
    test('exact sample', () {
      final days = parseFolders(jsonDecode(l9));
      expect([for (final d in days) d.dayOfWeek], [1, 2, 3, 4, 5, 6]);
      expect(days[0].lastChange!.by, 'Marta');
      expect(days[0].lastChange!.source, 'web');
      expect(days[0].lastChange!.at, DateTime.utc(2026, 12, 20, 21, 30));
      expect(days[1].lastChange, isNull);
      final c = days[0].customers;
      expect(
        [for (final x in c) (x.serverCustomerId, x.order, x.placed)],
        [(7, 1, true), (5, 2, false)],
      );
      expect(
        [c[0].street, c[0].neighborhood, c[0].windowStart, c[0].windowEnd],
        [null, null, null, null],
      );
      expect(
        [c[1].street, c[1].neighborhood, c[1].windowStart, c[1].windowEnd],
        ['S', 'N', '08:00', '09:30'],
      );
    });
    for (final (name, mutate) in <(String, String Function(String))>[
      (
        'position instead of order',
        (s) => s.replaceAll('"order"', '"position"'),
      ),
      ('order as string', (s) => s.replaceFirst('"order":1', '"order":"1"')),
      ('data null', (_) => '{"data":null,"message":null}'),
      ('401 body', (_) => '{"message":"Unauthenticated."}'),
      (
        'bad at',
        (s) => s.replaceFirst('2026-12-20T18:30:00-03:00', 'yesterday'),
      ),
      (
        'customer_id null',
        (s) => s.replaceFirst('"customer_id":7', '"customer_id":null'),
      ),
      ('name null', (s) => s.replaceFirst('"name":"A"', '"name":null')),
      (
        'customers missing',
        (s) => s.replaceFirst(
          '"last_change":null,"customers":[]',
          '"last_change":null',
        ),
      ),
    ]) {
      test('bad shape: $name -> FoldersUnavailable', () {
        expect(
          () => parseFolders(jsonDecode(mutate(l9))),
          throwsA(isA<FoldersUnavailable>()),
        );
      });
    }
  });

  group('refresh over Dio keeps cache byte-identical on failure', () {
    late AppDatabase db;
    setUp(() => db = AppDatabase(NativeDatabase.memory()));
    tearDown(() => db.close());

    RefreshFoldersUseCase uc(FakeHandler h) {
      final dio = Dio(BaseOptions(baseUrl: 'https://x.test/api/v1'))
        ..httpClientAdapter = FakeHttpAdapter(h);
      return RefreshFoldersUseCase(
        remote: DioFoldersRemote(() => dio),
        repository: DriftFoldersRepository(db),
        transaction: driftTransactionRunner(db),
        clock: () => DateTime(2026, 12, 22, 10),
      );
    }

    for (final (name, handler, type)
        in <(String, FakeHandler, TypeMatcher<FoldersFailure>)>[
          (
            '401',
            (_) => FakeHttpAdapter.json(401, {'message': 'Unauthenticated.'}),
            isA<FoldersForbidden>(),
          ),
          (
            '403',
            (_) => FakeHttpAdapter.json(403, {
              'message': 'Authenticated user is not an active driver.',
            }),
            isA<FoldersForbidden>(),
          ),
          (
            '500',
            (_) => FakeHttpAdapter.json(500, {'message': 'x'}),
            isA<FoldersUnavailable>(),
          ),
          (
            'timeout',
            (o) => throw DioException.connectionTimeout(
              timeout: const Duration(seconds: 1),
              requestOptions: o,
            ),
            isA<FoldersOffline>(),
          ),
          (
            'connection',
            (o) => throw DioException.connectionError(
              requestOptions: o,
              reason: 'x',
            ),
            isA<FoldersOffline>(),
          ),
          (
            '200 bad shape',
            (_) => FakeHttpAdapter.json(200, {
              'data': {
                'days': [
                  {'day_of_week': 1},
                ],
              },
            }),
            isA<FoldersUnavailable>(),
          ),
          (
            '200 html',
            (_) => ResponseBody.fromString(
              '<html>',
              200,
              headers: {
                Headers.contentTypeHeader: ['text/html'],
              },
            ),
            isA<FoldersUnavailable>(),
          ),
        ]) {
      test(name, () async {
        await uc((_) => FakeHttpAdapter.json(200, foldersBody()))();
        final before = await tableDump(db);
        expect(before, isNotEmpty);
        await expectLater(uc(handler)(), throwsA(type));
        expect(await tableDump(db), before);
      });
    }

    test(
      'watcher never sees an empty/partial snapshot during replace; mapping by server_id',
      () async {
        await db.customStatement(
          "INSERT INTO customers (customer_id, name, server_id) VALUES ('c-11','Ana',11)",
        );
        final repo = DriftFoldersRepository(db);
        await uc((_) => FakeHttpAdapter.json(200, foldersBody()))();
        final seen = <String>[];
        final sub = repo.watchSnapshot().listen(
          (s) => seen.add(
            s == null
                ? 'null'
                : [
                    for (final d in s.days)
                      '${d.dayOfWeek}:${d.customers.length}',
                  ].join(','),
          ),
        );
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await uc(
          (_) =>
              FakeHttpAdapter.json(200, jsonDecode(l9) as Map<String, dynamic>),
        )();
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await sub.cancel();
        expect(seen.first, '1:3,2:0,3:2,4:0,5:1,6:0');
        expect(seen.last, '1:2,2:0,3:1,4:0,5:0,6:0');
        expect(
          seen.where((s) => s != seen.first && s != seen.last),
          isEmpty,
          reason: '$seen',
        );
        // mapping
        await uc((_) => FakeHttpAdapter.json(200, foldersBody()))();
        final s = (await repo.watchSnapshot().first)!;
        expect(
          [
            for (final c in s.customersOf(3))
              (c.serverCustomerId, c.order, c.localCustomerId),
          ],
          [(14, 1, null), (11, 2, 'c-11')],
        );
        expect(
          [
            for (final c in s.customersOf(1))
              (c.serverCustomerId, c.order, c.localCustomerId),
          ],
          [(11, 1, 'c-11'), (12, 2, null), (13, 3, null)],
        );
      },
    );
  });

  group('UI', () {
    late AppDatabase db;
    late FakeFoldersRemote remote;
    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      remote = FakeFoldersRemote.answering(foldersBody());
    });
    tearDown(() => db.close());

    Future<void> settle(WidgetTester t) async {
      for (var i = 0; i < 5; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump(const Duration(milliseconds: 300));
      }
    }

    Widget app(
      DateTime now, {
      ThemeData? theme,
      double scale = 1,
    }) => ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
        foldersRemoteProvider.overrideWithValue(remote),
        syncStatusProvider.overrideWith(
          (ref) => Stream.value(const SyncStatus()),
        ),
        syncRunningProvider.overrideWith((ref) => Stream.value(false)),
      ],
      child: MaterialApp(
        theme: theme ?? AppTheme.lightTheme,
        builder: (c, child) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: const RootShell(
          pages: [Text('route'), FoldersScreen(), Text('truck'), Text('hist')],
        ),
      ),
    );

    int selected(WidgetTester t) =>
        t.widget<FolderDaySelector>(find.byType(FolderDaySelector)).selected;

    testWidgets(
      'rebuilds while active do not refetch; pending fetch not duplicated',
      (t) async {
        final now = DateTime(2026, 12, 26, 9); // Saturday
        await t.pumpWidget(app(now));
        await settle(t);
        expect(remote.calls, 0);
        final bar = find.byType(NavigationBar);
        await t.tap(find.descendant(of: bar, matching: find.text('Carpetas')));
        await settle(t);
        expect(remote.calls, 1);
        expect(selected(t), DateTime.saturday);
        // rebuild with different theme & text scale & size
        await t.pumpWidget(app(now, theme: AppTheme.darkTheme, scale: 1.3));
        await settle(t);
        t.view.physicalSize = const Size(900, 1800);
        addTearDown(t.view.reset);
        await settle(t);
        for (final d in [
          DateTime.monday,
          DateTime.wednesday,
          DateTime.monday,
          DateTime.friday,
        ]) {
          await t.tap(find.byKey(FolderDaySelector.dayKey(d)));
          await settle(t);
        }
        expect(remote.calls, 1);
        // pending download: leaving/returning does not start a second one
        remote.answer(
          () => Future.delayed(const Duration(days: 1), () => <FolderDay>[]),
        );
        await t.tap(find.descendant(of: bar, matching: find.text('Ruta')));
        await settle(t);
        await t.tap(find.descendant(of: bar, matching: find.text('Carpetas')));
        await settle(t);
        expect(remote.calls, 2);
        await t.tap(find.descendant(of: bar, matching: find.text('Ruta')));
        await settle(t);
        await t.tap(find.descendant(of: bar, matching: find.text('Carpetas')));
        await settle(t);
        expect(remote.calls, 2);
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(days: 2));
      },
    );
  });
}
