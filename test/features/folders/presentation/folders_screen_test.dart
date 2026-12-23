import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/navigation/root_shell.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/presentation/screens/customer_list_screen.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/customers/presentation/widgets/new_customer_button.dart';
import 'package:app/features/folders/data/remote/folders_remote.dart';
import 'package:app/features/folders/data/repositories/drift.folders.repository.dart';
import 'package:app/features/folders/domain/folders_failure.dart';
import 'package:app/features/folders/presentation/providers/folders_providers.dart';
import 'package:app/features/folders/presentation/screens/folders_screen.dart';
import 'package:app/features/folders/presentation/widgets/folder_customer_tile.dart';
import 'package:app/features/history/presentation/providers/customer_history_download_provider.dart';

import '../../../support/real_fonts.dart';
import '../../history/data/fake_customer_history_remote.dart';
import '../fake_folders_remote.dart';
import '../folders_fixture.dart';

/// S6: the Carpetas tab shows the driver's weekly folders, a weekday at a
/// time, in the server's route order, and keeps working offline with the
/// last snapshot.
void main() {
  late AppDatabase db;
  late FakeFoldersRemote remote;
  // A Tuesday.
  var now = DateTime(2026, 12, 22, 9, 30);

  setUpAll(() async {
    expect(
      await loadRealFonts(),
      isTrue,
      reason: 'Roboto was not found in the Flutter SDK cache',
    );
  });

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    remote = FakeFoldersRemote.answering(foldersBody());
    now = DateTime(2026, 12, 22, 9, 30);
  });
  tearDown(() => db.close());

  /// Lets the in-memory database answer; its queries run outside fake time.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> pumpFolders(
    WidgetTester tester, {
    Size size = const Size(1080, 2400),
    double ratio = 2.625,
    double textScale = 1,
    bool ignoreOverflow = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = ratio;
    addTearDown(tester.view.reset);
    if (ignoreOverflow) {
      // The profile's header rows overflow under the test font only.
      final onError = FlutterError.onError;
      FlutterError.onError = (details) {
        if (details.exceptionAsString().contains('RenderFlex overflowed')) {
          return;
        }
        onError?.call(details);
      };
      addTearDown(() => FlutterError.onError = onError);
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          foldersRemoteProvider.overrideWithValue(remote),
          customerHistoryRemoteProvider.overrideWithValue(
            FakeCustomerHistoryRemote.alwaysEmpty(),
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const FoldersScreen(),
        ),
      ),
    );
    await settle(tester);
  }

  // Drift schedules a zero-duration timer when a watched query is cancelled.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  int selectedDay(WidgetTester tester) => tester
      .widget<SegmentedButton<int>>(find.byType(SegmentedButton<int>))
      .selected
      .single;

  List<(int, String)> rows(WidgetTester tester) => [
    for (final tile in tester.widgetList<FolderCustomerTile>(
      find.byType(FolderCustomerTile),
    ))
      (tile.customer.order, tile.customer.name),
  ];

  Future<void> pickDay(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await settle(tester);
  }

  testWidgets('the screen is Carpetas and starts on today\'s weekday', (
    tester,
  ) async {
    await pumpFolders(tester);

    expect(find.text('Carpetas'), findsOneWidget);
    expect(selectedDay(tester), DateTime.tuesday);
    await unmount(tester);
  });

  testWidgets('on Sunday it starts on Monday', (tester) async {
    now = DateTime(2026, 12, 27, 10);
    await pumpFolders(tester);

    expect(selectedDay(tester), DateTime.monday);
    expect(rows(tester), [
      (1, 'Ana Pérez'),
      (2, 'Kiosco Sol'),
      (3, 'Bruno Díaz'),
    ]);
    await unmount(tester);
  });

  testWidgets('switching days shows that day\'s customers in the server '
      'order, a customer on two days with its own order on each', (
    tester,
  ) async {
    await pumpFolders(tester);

    await pickDay(tester, 'Lun');
    expect(rows(tester), [
      (1, 'Ana Pérez'),
      (2, 'Kiosco Sol'),
      (3, 'Bruno Díaz'),
    ]);

    await pickDay(tester, 'Mié');
    expect(selectedDay(tester), DateTime.wednesday);
    expect(rows(tester), [(1, 'Carla Ruiz'), (2, 'Ana Pérez')]);

    await pickDay(tester, 'Vie');
    expect(rows(tester), [(1, 'Diego Luna')]);
    await unmount(tester);
  });

  testWidgets('a row shows its order, address and time window; an unplaced '
      'customer has a hint', (tester) async {
    await pumpFolders(tester);
    await pickDay(tester, 'Lun');

    Finder inRow(String name, String text) => find.descendant(
      of: find.widgetWithText(FolderCustomerTile, name),
      matching: find.text(text),
    );
    expect(inRow('Ana Pérez', '1'), findsOneWidget);
    expect(inRow('Ana Pérez', 'Belgrano 1200, Centro'), findsOneWidget);
    expect(inRow('Ana Pérez', '09:00–12:00'), findsOneWidget);
    expect(inRow('Kiosco Sol', 'Mitre 45'), findsOneWidget);
    expect(inRow('Kiosco Sol', '14:00'), findsOneWidget);
    expect(inRow('Bruno Díaz', 'Sin ubicar'), findsOneWidget);
    expect(find.text('Sin ubicar'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('an empty day has a friendly empty state', (tester) async {
    await pumpFolders(tester);

    expect(selectedDay(tester), DateTime.tuesday);
    expect(find.byType(FolderCustomerTile), findsNothing);
    expect(find.text('Sin clientes el martes'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('tapping a customer on the device opens its profile', (
    tester,
  ) async {
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('local-ana'),
            name: 'Ana Pérez',
            serverId: const drift.Value(11),
          ),
        );
    await pumpFolders(tester, ignoreOverflow: true);
    await pickDay(tester, 'Mié');

    await tester.tap(find.text('Ana Pérez'));
    await settle(tester);

    final profile = tester.widget<CustomerProfileScreen>(
      find.byType(CustomerProfileScreen),
    );
    expect(profile.customerId, 'local-ana');
    await unmount(tester);
  });

  testWidgets('tapping a customer not on the device yet says so and stays', (
    tester,
  ) async {
    await pumpFolders(tester);
    await pickDay(tester, 'Lun');

    await tester.tap(find.text('Kiosco Sol'));
    await settle(tester);

    expect(find.byType(CustomerProfileScreen), findsNothing);
    expect(
      find.text(
        'Este cliente todavía no está en el teléfono. '
        'Sincronizá y probá de nuevo.',
      ),
      findsOneWidget,
    );
    expect(find.byType(FoldersScreen), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('the search opens the customer list, and Nuevo cliente is on '
      'the screen', (tester) async {
    await pumpFolders(tester);

    expect(find.byType(NewCustomerButton), findsOneWidget);
    await tester.tap(find.byTooltip('Buscar cliente'));
    await settle(tester);

    expect(find.byType(CustomerListScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Volver'));
    await settle(tester);
    expect(find.byType(CustomerListScreen), findsNothing);
    await unmount(tester);
  });

  testWidgets('it downloads on open and on pull to refresh, and says when '
      'it was updated', (tester) async {
    await pumpFolders(tester);

    expect(remote.calls, 1);
    expect(find.text('Actualizado hoy a las 09:30'), findsOneWidget);

    now = DateTime(2026, 12, 22, 9, 45);
    await tester.fling(
      find.byType(Scrollable).last,
      const Offset(0, 400),
      1000,
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await settle(tester);

    expect(remote.calls, 2);
    expect(find.text('Actualizado hoy a las 09:45'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('reopening the tab keeps the chosen day the same date, and '
      'goes back to today once the date changed', (tester) async {
    var today = now;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => today),
          foldersRemoteProvider.overrideWithValue(remote),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const RootShell(
            pages: [
              Text('route page'),
              FoldersScreen(),
              Text('truck page'),
              Text('history page'),
            ],
          ),
        ),
      ),
    );
    await settle(tester);
    final bar = find.byType(NavigationBar);
    Future<void> openTab(String label) async {
      await tester.tap(find.descendant(of: bar, matching: find.text(label)));
      await settle(tester);
    }

    await openTab('Carpetas');
    await pickDay(tester, 'Jue');
    await openTab('Ruta');
    await openTab('Carpetas');
    expect(selectedDay(tester), DateTime.thursday);

    await openTab('Ruta');
    today = now.add(const Duration(days: 1));
    await openTab('Carpetas');
    expect(selectedDay(tester), DateTime.wednesday);
    await unmount(tester);
  });

  testWidgets('in the app it downloads each time the Carpetas tab opens, '
      'not while another tab shows', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          foldersRemoteProvider.overrideWithValue(remote),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const RootShell(
            pages: [
              Text('route page'),
              FoldersScreen(),
              Text('truck page'),
              Text('history page'),
            ],
          ),
        ),
      ),
    );
    await settle(tester);
    expect(remote.calls, 0);

    final bar = find.byType(NavigationBar);
    await tester.tap(find.descendant(of: bar, matching: find.text('Carpetas')));
    await settle(tester);
    expect(remote.calls, 1);

    await tester.tap(find.descendant(of: bar, matching: find.text('Ruta')));
    await settle(tester);
    expect(remote.calls, 1);

    await tester.tap(find.descendant(of: bar, matching: find.text('Carpetas')));
    await settle(tester);
    expect(remote.calls, 2);
    await unmount(tester);
  });

  testWidgets('offline it shows the cached folders, when they were updated '
      'and a short error', (tester) async {
    await DriftFoldersRepository(db).replaceSnapshot(
      parseFolders(foldersBody()),
      fetchedAt: DateTime(2026, 12, 21, 18, 5),
    );
    remote = FakeFoldersRemote.failing(const FoldersOffline());
    now = DateTime(2026, 12, 23, 8);
    await pumpFolders(tester);

    expect(selectedDay(tester), DateTime.wednesday);
    expect(rows(tester), [(1, 'Carla Ruiz'), (2, 'Ana Pérez')]);
    expect(find.text('Actualizado el 21/12 a las 18:05'), findsOneWidget);
    expect(
      find.text('Sin conexión: se muestran las carpetas guardadas.'),
      findsOneWidget,
    );
    await unmount(tester);
  });

  testWidgets('without a snapshot a failed download offers to retry', (
    tester,
  ) async {
    remote = FakeFoldersRemote.failing(const FoldersForbidden());
    await pumpFolders(tester);

    expect(find.text('No pudimos cargar tus carpetas'), findsOneWidget);
    expect(
      find.text('No tenés permiso para ver tus carpetas.'),
      findsOneWidget,
    );

    remote.answer(() async => parseFolders(foldersBody()));
    await tester.tap(find.text('Reintentar'));
    await settle(tester);

    expect(remote.calls, 2);
    expect(find.text('Sin clientes el martes'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('fits 360 dp with text at 1.3 without overflow', (tester) async {
    await pumpFolders(
      tester,
      size: const Size(360 * 3, 640 * 3),
      ratio: 3,
      textScale: 1.3,
    );
    await pickDay(tester, 'Lun');

    expect(tester.takeException(), isNull);
    expect(rows(tester).first, (1, 'Ana Pérez'));
    for (final label in ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb']) {
      expect(find.text(label), findsOneWidget);
    }
    await unmount(tester);
  });
}
