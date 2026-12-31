import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/auth/auth_controller.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/folders/presentation/providers/folders_providers.dart';
import 'package:app/features/folders/presentation/widgets/folder_customer_tile.dart';
import 'package:app/features/folders/presentation/widgets/folder_day_selector.dart';
import 'package:app/features/folders/presentation/widgets/folder_filter_bar.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/route/presentation/screens/add_stop_screen.dart';
import 'package:app/features/route/presentation/screens/route_day_screen.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/domain/models/sync_status.dart';
import 'package:app/features/sync/presentation/providers/sync_providers.dart';
import 'package:app/features/visits/presentation/screens/visit_screen.dart';

import '../../../support/real_fonts.dart';
import '../../folders/fake_folders_remote.dart';

class _SignedIn extends AuthController {
  @override
  AuthState build() =>
      AuthState(isAuthenticated: true, displayName: 'Esteban Benítez');
}

RouteStop _stop(String id) => RouteStop(
  id: id,
  customer: Customer(
    id: 'c-$id',
    name: 'Cliente $id',
    addresses: const [],
    preferences: const [],
  ),
  status: StopStatus.pending,
  scheduledAt: DateTime(2026, 12, 2, 9),
);

/// A folder customer of GET /sync/folders.
Map<String, dynamic> _folderCustomer(int serverId, int order, String name) => {
  'customer_id': serverId,
  'order': order,
  'placed': true,
  'name': name,
  'street': null,
  'neighborhood': null,
  'window_start': null,
  'window_end': null,
};

/// The driver's folders: Wednesday (today) holds Kiosco Norte, Sanatorio
/// Belgrano and a customer not on the phone yet, in that route order;
/// Monday holds only Sanatorio Belgrano.
Map<String, dynamic> _foldersBody() => {
  'data': {
    'days': [
      for (var d = 1; d <= 6; d++)
        {
          'day_of_week': d,
          'last_change': null,
          'customers': switch (d) {
            DateTime.monday => [_folderCustomer(1, 1, 'Sanatorio Belgrano')],
            DateTime.wednesday => [
              _folderCustomer(2, 1, 'Kiosco Norte'),
              _folderCustomer(1, 2, 'Sanatorio Belgrano'),
              _folderCustomer(99, 3, 'Almacén Remoto'),
            ],
            _ => <Object>[],
          },
        },
    ],
  },
  'message': null,
};

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// Lets the toasts expire and drops the tree; Drift schedules a
/// zero-duration timer when a watched query is cancelled.
Future<void> _unmount(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 5));
  await tester.pumpWidget(const SizedBox());
  await tester.pump(Duration.zero);
}

/// S4: "Sumar parada" in Ruta searches an existing customer and visits it
/// now, as the profile's "Visitar ahora" does (S3).
void main() {
  late AppDatabase db;
  late FakeFoldersRemote remote;
  final now = DateTime(2026, 12, 2, 10, 30);

  setUpAll(() async {
    expect(await loadRealFonts(), isTrue);
  });
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    remote = FakeFoldersRemote.answering(_foldersBody());
    for (final (id, serverId, name, enabled) in [
      ('cust-1', 1, 'Sanatorio Belgrano', true),
      ('cust-2', 2, 'Kiosco Norte', true),
      ('cust-3', 3, 'Kiosco Viejo', false),
    ]) {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: drift.Value(id),
              serverId: drift.Value(serverId),
              name: name,
              enabled: drift.Value(enabled),
            ),
          );
    }
    await db
        .into(db.customerAddressTable)
        .insert(
          CustomerAddressTableCompanion.insert(
            addressId: const drift.Value('a-2'),
            customerId: const drift.Value('cust-2'),
            street: const drift.Value('Mitre 450'),
            isPrimary: const drift.Value(true),
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> addTodayRoute() => db
      .into(db.routeTable)
      .insert(
        RouteTableCompanion.insert(
          routeId: const drift.Value('r-1'),
          route_date: '2026-12-02',
          serverId: const drift.Value(7),
        ),
      );

  Future<void> addStop(String id, String customerId, int sequence) => db
      .into(db.routeStopTable)
      .insert(
        RouteStopTableCompanion.insert(
          routeStopId: drift.Value(id),
          routeId: 'r-1',
          customerId: customerId,
          sequence: sequence,
          position: drift.Value(sequence),
          scheduledAt: DateTime(2026, 12, 2, 8),
          serverId: drift.Value(70 + sequence),
        ),
      );

  Future<List<RouteStopTableData>> stopsOf(String customerId) => (db.select(
    db.routeStopTable,
  )..where((t) => t.customerId.equals(customerId))).get();

  Future<List<PendingChangeTableData>> pendingChanges() =>
      db.select(db.pendingChangeTable).get();

  /// Opens the search from a host page, as Ruta does.
  Future<void> openSearch(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          foldersRemoteProvider.overrideWithValue(remote),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const AddStopScreen(),
                  ),
                ),
                child: const Text('Ruta'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Ruta'));
    await _settle(tester);
  }

  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(find.byKey(FolderFilterBar.searchFieldKey), query);
    await _settle(tester);
  }

  /// The folder card that shows [name].
  Finder tileOf(String name) => find.ancestor(
    of: find.text(name),
    matching: find.byType(FolderCustomerTile),
  );

  List<String> rows(WidgetTester tester) => [
    for (final tile in tester.widgetList<FolderCustomerTile>(
      find.byType(FolderCustomerTile),
    ))
      tile.customer.name,
  ];

  Future<void> pumpRoute(
    WidgetTester tester,
    List<RouteStop> stops, {
    double textScale = 1,
    double width = 360,
  }) async {
    await tester.binding.setSurfaceSize(Size(width, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          authControllerProvider.overrideWith(_SignedIn.new),
          syncStatusProvider.overrideWith(
            (ref) => Stream.value(
              const SyncStatus(lastResult: SyncCycleResult.success),
            ),
          ),
          syncRunningProvider.overrideWith((ref) => Stream.value(false)),
          routeAllStopsProvider.overrideWith((ref) => Stream.value(stops)),
          routeDayProvider.overrideWith((ref) => Stream.value(stops)),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const RouteDayScreen(),
        ),
      ),
    );
    await _settle(tester);
  }

  testWidgets('Ruta offers "Sumar parada", which opens the customer '
      'search', (tester) async {
    await pumpRoute(tester, const []);

    expect(find.text('Sumar parada'), findsOneWidget);
    await tester.tap(find.byKey(RouteDayScreen.addStopKey));
    await _settle(tester);

    expect(find.byType(AddStopScreen), findsOneWidget);
    await _unmount(tester);
  });

  // S8: no Ruta action label is cut with "…" on a narrow phone or a large
  // font; a button moves to the next line instead and stays tappable.
  for (final width in [360.0, 411.0]) {
    for (final textScale in [1.0, 1.3]) {
      for (final pending in [1, 3]) {
        testWidgets('the Ruta action labels stay whole at ${width.toInt()} dp, '
            'text x$textScale and $pending pending stops', (tester) async {
          await pumpRoute(
            tester,
            [for (var i = 1; i <= pending; i++) _stop('$i')],
            textScale: textScale,
            width: width,
          );

          final labels = [
            'Nuevo cliente',
            'Sumar parada',
            if (pending >= 2) 'Ordenar paradas',
          ];
          expect(
            find.text('Ordenar paradas'),
            pending >= 2 ? findsOneWidget : findsNothing,
          );
          for (final label in labels) {
            final text = find.text(label);
            expect(text, findsOneWidget, reason: label);
            final paragraph = tester.renderObject<RenderParagraph>(text);
            expect(paragraph.didExceedMaxLines, isFalse, reason: label);
            expect(paragraph.text.toPlainText(), label);
            final rect = tester.getRect(text);
            expect(rect.left, greaterThanOrEqualTo(0), reason: label);
            expect(rect.right, lessThanOrEqualTo(width), reason: label);
            final button = tester.getRect(
              find.ancestor(of: text, matching: find.byType(TextButton)).first,
            );
            expect(button.height, greaterThanOrEqualTo(48), reason: label);
            expect(button.right, lessThanOrEqualTo(width), reason: label);
          }
          expect(find.byKey(RouteDayScreen.newCustomerKey), findsOneWidget);
          expect(find.byKey(RouteDayScreen.addStopKey), findsOneWidget);
          expect(tester.takeException(), isNull);
          await _unmount(tester);
        });
      }
    }
  }

  testWidgets('selecting a customer without a stop today adds it to '
      'today\'s route once and opens the new stop\'s visit', (tester) async {
    await addTodayRoute();
    await addStop('s-1', 'cust-1', 1);
    await openSearch(tester);

    await search(tester, 'kiosco');

    expect(rows(tester), ['Kiosco Norte']);
    expect(find.text('En la ruta de hoy'), findsNothing);

    // A second tap while the first runs adds nothing more.
    await tester.tap(tileOf('Kiosco Norte'));
    await tester.tap(tileOf('Kiosco Norte'), warnIfMissed: false);
    await _settle(tester);

    final added = (await tester.runAsync(() => stopsOf('cust-2')))!;
    expect(added, hasLength(1));
    expect(added.single.status, 'pending');
    final visit = tester.widget<VisitScreen>(find.byType(VisitScreen));
    expect(visit.stopId, added.single.routeStopId);
    expect(find.byType(AddStopScreen), findsNothing);
    final changes = (await tester.runAsync(pendingChanges))!;
    expect(changes.map((c) => c.entity), [
      PendingEntity.routeStop.wireName,
      PendingEntity.routeStopOrder.wireName,
    ]);
    await _unmount(tester);
  });

  testWidgets('a customer already on today\'s route is marked and opens its '
      'stop without writing', (tester) async {
    await addTodayRoute();
    await addStop('s-1', 'cust-1', 1);
    await addStop('s-2', 'cust-2', 2);
    await openSearch(tester);

    expect(
      find.descendant(
        of: tileOf('Kiosco Norte'),
        matching: find.text('En la ruta de hoy'),
      ),
      findsOneWidget,
    );
    // Only the customers with a stop today are marked.
    expect(find.text('En la ruta de hoy'), findsNWidgets(2));
    expect(
      find.descendant(
        of: tileOf('Almacén Remoto'),
        matching: find.text('En la ruta de hoy'),
      ),
      findsNothing,
    );

    await tester.tap(tileOf('Kiosco Norte'));
    await _settle(tester);

    final visit = tester.widget<VisitScreen>(find.byType(VisitScreen));
    expect(visit.stopId, 's-2');
    expect((await tester.runAsync(() => stopsOf('cust-2')))!, hasLength(1));
    expect((await tester.runAsync(pendingChanges))!, isEmpty);
    await _unmount(tester);
  });

  testWidgets('without a route of today the tap says so and writes '
      'nothing', (tester) async {
    await openSearch(tester);

    await search(tester, 'sanatorio');
    await tester.tap(tileOf('Sanatorio Belgrano'));
    await _settle(tester);

    expect(find.text('No tenés una ruta de hoy para sumarlo.'), findsOneWidget);
    expect(find.byType(VisitScreen), findsNothing);
    expect(find.byType(AddStopScreen), findsOneWidget);
    expect((await tester.runAsync(() => stopsOf('cust-1')))!, isEmpty);
    expect((await tester.runAsync(pendingChanges))!, isEmpty);
    await _unmount(tester);
  });

  testWidgets('Sumar parada shows the Carpetas folders: today\'s day, the '
      'filter bar and the cards in route order', (tester) async {
    await openSearch(tester);

    expect(find.text('Sumar parada'), findsOneWidget);
    expect(
      tester.widget<FolderDaySelector>(find.byType(FolderDaySelector)).selected,
      DateTime.wednesday,
    );
    expect(find.byKey(FolderFilterBar.searchFieldKey), findsOneWidget);
    expect(rows(tester), [
      'Kiosco Norte',
      'Sanatorio Belgrano',
      'Almacén Remoto',
    ]);
    expect(remote.calls, 1);
    await _unmount(tester);
  });

  testWidgets('another day\'s customer is visited too, and never opens the '
      'profile', (tester) async {
    await addTodayRoute();
    await addStop('s-2', 'cust-2', 1);
    await openSearch(tester);

    await tester.tap(find.byKey(FolderDaySelector.dayKey(DateTime.monday)));
    await _settle(tester);
    expect(rows(tester), ['Sanatorio Belgrano']);

    await tester.tap(tileOf('Sanatorio Belgrano'));
    await _settle(tester);

    expect(find.byType(CustomerProfileScreen), findsNothing);
    final added = (await tester.runAsync(() => stopsOf('cust-1')))!;
    expect(added, hasLength(1));
    final visit = tester.widget<VisitScreen>(find.byType(VisitScreen));
    expect(visit.stopId, added.single.routeStopId);
    await _unmount(tester);
  });

  testWidgets('a folder customer not on the phone yet says so and writes '
      'nothing', (tester) async {
    await addTodayRoute();
    await openSearch(tester);

    await tester.tap(tileOf('Almacén Remoto'));
    await _settle(tester);

    expect(
      find.text(
        'Este cliente todavía no está en el teléfono. '
        'Sincronizá y probá de nuevo.',
      ),
      findsOneWidget,
    );
    expect(find.byType(VisitScreen), findsNothing);
    expect(find.byType(AddStopScreen), findsOneWidget);
    expect((await tester.runAsync(pendingChanges))!, isEmpty);
    await _unmount(tester);
  });
}
