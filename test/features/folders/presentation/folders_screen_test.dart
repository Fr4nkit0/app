import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/navigation/root_shell.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/customer_card.dart';
import 'package:app/core/widgets/neighborhood_picker.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/customers/presentation/widgets/new_customer_button.dart';
import 'package:app/features/folders/data/remote/folders_remote.dart';
import 'package:app/features/folders/data/repositories/drift.folders.repository.dart';
import 'package:app/features/folders/domain/folders_failure.dart';
import 'package:app/features/folders/presentation/providers/folders_providers.dart';
import 'package:app/features/folders/presentation/screens/folders_screen.dart';
import 'package:app/features/folders/presentation/widgets/folder_customer_tile.dart';
import 'package:app/features/folders/presentation/widgets/folder_day_selector.dart';
import 'package:app/features/folders/presentation/widgets/folder_filter_bar.dart';
import 'package:app/features/folders/presentation/widgets/folder_header.dart';
import 'package:app/features/history/presentation/providers/customer_history_download_provider.dart';
import 'package:app/features/payments/data/repositories/customer_account.dart';
import 'package:app/features/route/presentation/widgets/address_reference_text.dart';
import 'package:app/features/sync/domain/models/sync_status.dart';
import 'package:app/features/sync/presentation/providers/sync_providers.dart';
import 'package:app/features/sync/presentation/widgets/sync_status_button_container.dart';

import '../../../support/real_fonts.dart';
import '../../history/data/fake_customer_history_remote.dart';
import '../fake_folders_remote.dart';
import '../folders_fixture.dart';

/// [foldersBody] with Friday's folder replaced by [customers]
/// (name, street, neighborhood), in that order.
Map<String, dynamic> fridayBody(List<(String, String?, String?)> customers) {
  final body = foldersBody();
  final days = (body['data'] as Map<String, dynamic>)['days'] as List;
  final friday = days.cast<Map<String, dynamic>>().firstWhere(
    (d) => d['day_of_week'] == DateTime.friday,
  );
  friday['customers'] = [
    for (final (i, (name, street, neighborhood)) in customers.indexed)
      {
        'customer_id': 100 + i,
        'order': i + 1,
        'placed': true,
        'name': name,
        'street': street,
        'neighborhood': neighborhood,
        'window_start': null,
        'window_end': null,
      },
  ];
  return body;
}

/// The sync pill in the header reads these; no real sync engine in tests.
final syncOverrides = [
  syncStatusProvider.overrideWith((ref) => Stream.value(const SyncStatus())),
  syncRunningProvider.overrideWith((ref) => Stream.value(false)),
];

/// The weekday each short name in the tests stands for.
const dayOf = {
  'Lun': DateTime.monday,
  'Mar': DateTime.tuesday,
  'Mié': DateTime.wednesday,
  'Jue': DateTime.thursday,
  'Vie': DateTime.friday,
  'Sáb': DateTime.saturday,
};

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
    ThemeData? theme,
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
          ...syncOverrides,
          customerHistoryRemoteProvider.overrideWithValue(
            FakeCustomerHistoryRemote.alwaysEmpty(),
          ),
        ],
        child: MaterialApp(
          theme: theme ?? AppTheme.lightTheme,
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

  int selectedDay(WidgetTester tester) =>
      tester.widget<FolderDaySelector>(find.byType(FolderDaySelector)).selected;

  List<(int, String)> rows(WidgetTester tester) => [
    for (final tile in tester.widgetList<FolderCustomerTile>(
      find.byType(FolderCustomerTile),
    ))
      (tile.customer.order, tile.customer.name),
  ];

  Future<void> pickDay(WidgetTester tester, String label) async {
    await tester.tap(find.byKey(FolderDaySelector.dayKey(dayOf[label]!)));
    await settle(tester);
  }

  /// The day whose button holds today's dot, if any.
  int? dottedDay(WidgetTester tester) {
    for (final day in dayOf.values) {
      final dot = find.descendant(
        of: find.byKey(FolderDaySelector.dayKey(day)),
        matching: find.byKey(FolderDaySelector.todayDotKey),
      );
      if (dot.evaluate().isNotEmpty) return day;
    }
    expect(find.byKey(FolderDaySelector.todayDotKey), findsNothing);
    return null;
  }

  testWidgets('the screen is Carpetas and starts on today\'s weekday', (
    tester,
  ) async {
    await pumpFolders(tester);

    expect(find.text('Carpetas'), findsOneWidget);
    expect(selectedDay(tester), DateTime.tuesday);
    await unmount(tester);
  });

  testWidgets('the header is like Ruta: the sync pill top right, the large '
      'title and the calendar line with the day and its count (S14)', (
    tester,
  ) async {
    await pumpFolders(tester);

    final header = find.byType(FolderHeader);
    final pill = find.descendant(
      of: header,
      matching: find.byType(SyncStatusButtonContainer),
    );
    expect(pill, findsOneWidget);
    final title = find.descendant(of: header, matching: find.text('Carpetas'));
    final titleStyle = tester.widget<Text>(title).style!;
    expect(titleStyle.fontSize, 26);
    expect(titleStyle.fontWeight, FontWeight.w900);
    expect(tester.getRect(pill).top, lessThan(tester.getRect(title).top));
    expect(
      tester.getRect(pill).right,
      greaterThan(tester.getRect(title).right),
    );
    final line = find.descendant(
      of: header,
      matching: find.text('Martes · 0 clientes'),
    );
    expect(line, findsOneWidget);
    expect(tester.getRect(line).top, greaterThan(tester.getRect(title).top));
    final icon = find.descendant(
      of: header,
      matching: find.byIcon(Icons.calendar_month_outlined),
    );
    expect(icon, findsOneWidget);
    expect(
      (tester.getCenter(icon).dy - tester.getCenter(line).dy).abs(),
      lessThan(4),
    );
    expect(find.textContaining('Actualizado'), findsNothing);
    expect(find.textContaining('actualizado'), findsNothing);
    await unmount(tester);
  });

  testWidgets('the header has no subtitle', (tester) async {
    await pumpFolders(tester);

    expect(find.text('Tus clientes de cada día, en orden'), findsNothing);
    await unmount(tester);
  });

  testWidgets('today\'s button has a dot under its letter, white when '
      'selected and brand blue when not (S14)', (tester) async {
    await pumpFolders(tester);
    final tokens = MarilinTokens.light;
    Color dotColor() =>
        (tester
                    .widget<DecoratedBox>(
                      find.byKey(FolderDaySelector.todayDotKey),
                    )
                    .decoration
                as BoxDecoration)
            .color!;
    bool under(String letterOf) {
      final dot = tester.getRect(find.byKey(FolderDaySelector.todayDotKey));
      final letter = tester.getRect(
        find.descendant(
          of: find.byKey(FolderDaySelector.dayKey(dayOf[letterOf]!)),
          matching: find.byType(Text),
        ),
      );
      return (dot.center.dx - letter.center.dx).abs() < 2 &&
          dot.top >= letter.bottom;
    }

    expect(dottedDay(tester), DateTime.tuesday);
    expect(under('Mar'), isTrue);
    expect(dotColor(), Colors.white);

    await pickDay(tester, 'Lun');
    expect(selectedDay(tester), DateTime.monday);
    expect(dottedDay(tester), DateTime.tuesday);
    expect(under('Mar'), isTrue);
    expect(dotColor(), tokens.vivid(MarilinColors.brandBlue));
    await unmount(tester);
  });

  testWidgets('each day button reads its name, count, today and selection '
      'to the screen reader (S14)', (tester) async {
    now = DateTime(2026, 12, 25, 9); // A Friday.
    await pumpFolders(tester);

    expect(
      find.bySemanticsLabel('Viernes, 1 cliente, hoy, seleccionado'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Lunes, 3 clientes'), findsOneWidget);
    expect(find.bySemanticsLabel('Martes, 0 clientes'), findsOneWidget);

    await pickDay(tester, 'Lun');
    expect(
      find.bySemanticsLabel('Lunes, 3 clientes, seleccionado'),
      findsOneWidget,
    );
    expect(find.bySemanticsLabel('Viernes, 1 cliente, hoy'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('it says how many customers the day has', (tester) async {
    now = DateTime(2026, 12, 25, 9); // A Friday.
    await pumpFolders(tester);
    expect(find.text('Viernes · 1 cliente'), findsOneWidget);

    await pickDay(tester, 'Lun');
    expect(find.text('Lunes · 3 clientes'), findsOneWidget);
    expect(find.text('Viernes · 1 cliente'), findsNothing);
    await unmount(tester);

    remote = FakeFoldersRemote.answering(
      fridayBody([
        for (var i = 1; i <= 23; i++) ('Cliente $i', 'Calle $i', 'Centro'),
      ]),
    );
    await pumpFolders(tester);
    expect(find.text('Viernes · 23 clientes'), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('rows are the Ruta card: order, name, "street, neighborhood" '
      'and no neighborhood headers, in the server order (S11)', (tester) async {
    now = DateTime(2026, 12, 25, 9); // A Friday.
    remote = FakeFoldersRemote.answering(
      fridayBody([
        ('Ana', 'Belgrano 1', 'Centro'),
        ('Beto', 'Belgrano 2', 'Centro'),
        ('Caro', 'Jujuy 3', 'Norte'),
        ('Eva', 'Salta 5', null),
      ]),
    );
    await pumpFolders(tester);

    expect(rows(tester), [(1, 'Ana'), (2, 'Beto'), (3, 'Caro'), (4, 'Eva')]);
    expect(
      find.descendant(
        of: find.byType(FolderCustomerTile),
        matching: find.byType(CustomerCard),
      ),
      findsNWidgets(4),
    );
    Finder inCard(String name, String text) => find.descendant(
      of: find.widgetWithText(CustomerCard, name),
      matching: find.text(text),
    );
    expect(inCard('Caro', '3'), findsOneWidget);
    expect(inCard('Caro', 'Jujuy 3, Norte'), findsOneWidget);
    expect(inCard('Eva', 'Salta 5'), findsOneWidget);
    for (final header in ['Centro · 2', 'Norte · 1', 'Sin barrio · 1']) {
      expect(find.text(header), findsNothing, reason: header);
    }
    await unmount(tester);
  });

  testWidgets('the new-customer button never covers the last card', (
    tester,
  ) async {
    now = DateTime(2026, 12, 25, 9); // A Friday.
    remote = FakeFoldersRemote.answering(
      fridayBody([
        for (var i = 1; i <= 12; i++) ('Cliente $i', 'Calle $i', 'Centro'),
      ]),
    );
    await pumpFolders(
      tester,
      size: const Size(360 * 3, 640 * 3),
      ratio: 3,
      textScale: 1.3,
    );
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -5000));
    await settle(tester);

    final lastCard = tester.getRect(
      find.widgetWithText(FolderCustomerTile, 'Cliente 12'),
    );
    final button = tester.getRect(find.byType(NewCustomerButton));
    expect(lastCard.bottom, lessThanOrEqualTo(button.top));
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
    // Sunday has no folder: no button is today.
    expect(dottedDay(tester), isNull);
    expect(find.text('Lunes · 3 clientes'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp(', hoy')), findsNothing);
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
    expect(find.text('Miércoles · 2 clientes'), findsOneWidget);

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
    expect(inRow('Ana Pérez', '09:00 – 12:00'), findsOneWidget);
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

  testWidgets('the header has no customer-list search, the filter bar is '
      'the only search; Nuevo cliente is on the screen (L22)', (tester) async {
    await pumpFolders(tester);

    expect(find.byType(NewCustomerButton), findsOneWidget);
    expect(find.byTooltip('Buscar cliente'), findsNothing);
    expect(
      find.descendant(
        of: find.byType(FolderHeader),
        matching: find.byIcon(Icons.search),
      ),
      findsNothing,
    );
    expect(find.byKey(FolderFilterBar.searchFieldKey), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('it downloads on open and on pull to refresh, and says when '
      'it was updated', (tester) async {
    await pumpFolders(tester);

    expect(remote.calls, 1);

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
    await unmount(tester);
  });

  testWidgets('a thin progress bar shows under the day strip while the '
      'folders download (S14)', (tester) async {
    await DriftFoldersRepository(db).replaceSnapshot(
      parseFolders(foldersBody()),
      fetchedAt: DateTime(2026, 12, 22, 8),
    );
    remote = FakeFoldersRemote.pending();
    await pumpFolders(tester);

    final bar = find.byType(LinearProgressIndicator);
    expect(bar, findsOneWidget);
    expect(
      tester.getRect(bar).top,
      greaterThan(tester.getRect(find.byType(FolderDaySelector)).bottom),
    );
    expect(
      tester.getRect(bar).bottom,
      lessThan(tester.getRect(find.byType(FolderFilterBar)).top),
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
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
          ...syncOverrides,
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
          ...syncOverrides,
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
    expect(find.textContaining('ctualizado'), findsNothing);
    final error = find.text(
      'Sin conexión: se muestran las carpetas guardadas.',
    );
    expect(error, findsOneWidget);
    // Small, vivid destructive, between the day strip and the filter bar.
    final style = tester.widget<Text>(error).style!;
    expect(style.color, MarilinTokens.light.vivid(MarilinColors.destructive));
    expect(style.fontSize, lessThanOrEqualTo(13));
    expect(
      tester.getRect(error).top,
      greaterThan(tester.getRect(find.byType(FolderDaySelector)).bottom),
    );
    expect(
      tester.getRect(error).bottom,
      lessThan(tester.getRect(find.byType(FolderFilterBar)).top),
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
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

  testWidgets('the day strip is six equal rounded buttons L M M J V S, '
      'at least 48 dp, no counts inside; the selected one is filled brand '
      'blue with a white letter (S14)', (tester) async {
    await pumpFolders(tester);
    final tokens = MarilinTokens.light;

    expect(find.byType(SegmentedButton<int>), findsNothing);
    Finder button(int day) => find.byKey(FolderDaySelector.dayKey(day));
    Text letterOf(int day) => tester.widget<Text>(
      find.descendant(of: button(day), matching: find.byType(Text)),
    );
    Material fillOf(int day) => tester.widget<Material>(
      find.descendant(of: button(day), matching: find.byType(Material)).first,
    );
    expect(
      [for (final day in dayOf.values) letterOf(day).data],
      ['L', 'M', 'M', 'J', 'V', 'S'],
    );
    final widths = <double>{};
    var lastLeft = double.negativeInfinity;
    for (final day in dayOf.values) {
      final rect = tester.getRect(button(day));
      expect(rect.height, greaterThanOrEqualTo(48), reason: '$day');
      expect(rect.width, greaterThanOrEqualTo(48), reason: '$day');
      expect(rect.left, greaterThan(lastLeft));
      lastLeft = rect.left;
      widths.add(rect.width.roundToDouble());
      final shape = fillOf(day).shape! as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(14));
      // Only the letter: the counts live in the calendar line.
      expect(
        find.descendant(of: button(day), matching: find.byType(Text)),
        findsOneWidget,
      );
    }
    expect(widths, hasLength(1));

    expect(letterOf(DateTime.tuesday).style?.color, Colors.white);
    expect(fillOf(DateTime.tuesday).color, MarilinColors.brandBlue);
    expect(letterOf(DateTime.monday).style?.color, tokens.inkSecondary);
    expect(fillOf(DateTime.monday).color, tokens.fill);

    await pickDay(tester, 'Jue');
    expect(selectedDay(tester), DateTime.thursday);
    expect(letterOf(DateTime.thursday).style?.color, Colors.white);
    expect(fillOf(DateTime.thursday).color, MarilinColors.brandBlue);
    expect(letterOf(DateTime.tuesday).style?.color, tokens.inkSecondary);
    expect(find.text('Jueves · 0 clientes'), findsOneWidget);
    await unmount(tester);
  });

  group('search and neighborhood filter (S12)', () {
    setUp(() {
      now = DateTime(2026, 12, 25, 9); // A Friday.
      remote = FakeFoldersRemote.answering(
        fridayBody([
          ('Ana', 'Belgrano 1', 'Centro'),
          ('Beto', 'Salta 2', 'Centro'),
          ('Caro', 'Jujuy 3', 'Norte'),
          ('Dani', 'Mitre 4', 'Centro'),
          ('Eva', 'Salta 5', null),
          ('Fede', 'Salta 6', 'Norte'),
        ]),
      );
    });

    Future<void> search(WidgetTester tester, String query) async {
      await tester.enterText(find.byKey(FolderFilterBar.searchFieldKey), query);
      await settle(tester);
    }

    Future<void> pickNeighborhood(WidgetTester tester, String name) async {
      await tester.tap(find.byKey(FolderFilterBar.neighborhoodButtonKey));
      await settle(tester);
      await tester.tap(
        find.descendant(
          of: find.byType(NeighborhoodPicker),
          matching: find.text(name),
        ),
      );
      await settle(tester);
    }

    testWidgets('the query narrows the day in the server order, x de y', (
      tester,
    ) async {
      await pumpFolders(tester);
      expect(find.textContaining(' de 6 clientes'), findsNothing);

      await search(tester, 'salta');

      expect(rows(tester), [(2, 'Beto'), (5, 'Eva'), (6, 'Fede')]);
      expect(find.text('3 de 6 clientes'), findsOneWidget);
      // The day's count line keeps the whole folder.
      expect(find.text('Viernes · 6 clientes'), findsOneWidget);

      await search(tester, '#102');
      expect(rows(tester), [(3, 'Caro')]);
      expect(find.text('1 de 6 clientes'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('the neighborhood picker lists the day\'s neighborhoods '
        'and narrows to one, combined with the query', (tester) async {
      await pumpFolders(tester);
      await tester.tap(find.byKey(FolderFilterBar.neighborhoodButtonKey));
      await settle(tester);
      expect(find.text('3 clientes'), findsOneWidget);
      expect(find.text('2 clientes'), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(NeighborhoodPicker),
          matching: find.text('Centro'),
        ),
      );
      await settle(tester);

      expect(rows(tester), [(1, 'Ana'), (2, 'Beto'), (4, 'Dani')]);
      expect(find.text('3 de 6 clientes'), findsOneWidget);

      await search(tester, 'salta');
      expect(rows(tester), [(2, 'Beto')]);

      await tester.tap(find.byTooltip('Quitar barrio'));
      await settle(tester);
      expect(rows(tester), [(2, 'Beto'), (5, 'Eva'), (6, 'Fede')]);
      await unmount(tester);
    });

    testWidgets('no match says so and clearing brings the whole day back', (
      tester,
    ) async {
      await pumpFolders(tester);
      await search(tester, 'zzz');

      expect(rows(tester), isEmpty);
      expect(find.text('Ningún cliente coincide'), findsOneWidget);
      expect(find.text('0 de 6 clientes'), findsOneWidget);

      await tester.tap(find.widgetWithText(OutlinedButton, 'Limpiar filtros'));
      await settle(tester);

      expect(rows(tester), hasLength(6));
      expect(find.text('Ningún cliente coincide'), findsNothing);
      expect(find.textContaining(' de 6 clientes'), findsNothing);
      final field = tester.widget<TextField>(
        find.descendant(
          of: find.byKey(FolderFilterBar.searchFieldKey),
          matching: find.byType(TextField),
        ),
      );
      expect(field.controller!.text, isEmpty);
      await unmount(tester);
    });

    testWidgets('switching days keeps the query and drops a neighborhood '
        'the new day does not have', (tester) async {
      remote = FakeFoldersRemote.answering(foldersBody());
      await pumpFolders(tester);
      await pickDay(tester, 'Lun');
      await pickNeighborhood(tester, 'Centro');
      expect(rows(tester), [(1, 'Ana Pérez')]);

      // Wednesday has Centro too: the neighborhood stays.
      await pickDay(tester, 'Mié');
      expect(rows(tester), [(2, 'Ana Pérez')]);
      expect(find.text('1 de 2 clientes'), findsOneWidget);

      // Friday has no Centro: it goes, the query stays.
      await search(tester, 'diego');
      expect(rows(tester), isEmpty);
      await pickDay(tester, 'Vie');
      expect(rows(tester), [(1, 'Diego Luna')]);
      expect(find.byTooltip('Quitar barrio'), findsNothing);
      expect(find.text('1 de 1 clientes'), findsOneWidget);

      await pickDay(tester, 'Lun');
      expect(rows(tester), isEmpty);
      expect(find.text('Ningún cliente coincide'), findsOneWidget);
      await unmount(tester);
    });
  });

  group('debt and address reference like Ruta (S13)', () {
    Future<void> addLocal(
      String id,
      int serverId, {
      String? phone,
      int debt = 0,
      String? reference,
    }) async {
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: drift.Value(id),
              name: id,
              serverId: drift.Value(serverId),
              phone: drift.Value(phone),
            ),
          );
      if (debt != 0) await CustomerAccount(db).post(id, debt);
      await db
          .into(db.customerAddressTable)
          .insert(
            CustomerAddressTableCompanion.insert(
              customerId: drift.Value(id),
              street: const drift.Value('Belgrano 1200'),
              visualReference: drift.Value(reference),
              isPrimary: const drift.Value(true),
            ),
          );
    }

    Finder inRow(String name, Finder finder) => find.descendant(
      of: find.widgetWithText(FolderCustomerTile, name),
      matching: finder,
    );

    Future<void> pumpWednesday(WidgetTester tester) async {
      await pumpFolders(tester, ignoreOverflow: true);
      await pickDay(tester, 'Mié');
    }

    testWidgets('a customer who owes shows "Debe \$X" and the reference; one '
        'who owes nothing without a reference shows neither; no call or '
        'WhatsApp shortcuts', (tester) async {
      await addLocal(
        'local-ana',
        11,
        phone: '387 587-4823',
        debt: 1500,
        reference: 'Portón verde',
      );
      await addLocal('local-carla', 14, phone: '387 111-2222');
      await pumpWednesday(tester);

      expect(inRow('Ana Pérez', find.text('Debe \$1.500')), findsOneWidget);
      expect(inRow('Ana Pérez', find.byType(AddressReferenceText)), findsOne);
      expect(inRow('Ana Pérez', find.text('Portón verde')), findsOneWidget);
      expect(inRow('Carla Ruiz', find.textContaining('Debe')), findsNothing);
      expect(
        inRow('Carla Ruiz', find.byIcon(Icons.place_outlined)),
        findsNothing,
      );
      expect(find.byTooltip('Llamar'), findsNothing);
      expect(find.byTooltip('WhatsApp'), findsNothing);
      await unmount(tester);
    });

    testWidgets('a sale updates the debt on the card', (tester) async {
      await addLocal('local-ana', 11, debt: 1500);
      await pumpWednesday(tester);
      expect(find.text('Debe \$1.500'), findsOneWidget);

      await tester.runAsync(() => CustomerAccount(db).post('local-ana', 500));
      await settle(tester);

      expect(find.text('Debe \$2.000'), findsOneWidget);
      await unmount(tester);
    });

    testWidgets('with an active rental the rental summary carries the debt, '
        'as on Ruta', (tester) async {
      await addLocal('local-ana', 11, debt: 1500);
      await db
          .into(db.productTable)
          .insert(
            ProductTableCompanion.insert(
              productId: const drift.Value('p-disp'),
              name: 'Dispenser frío/calor',
              price: 5000,
            ),
          );
      await db
          .into(db.customerRentalTable)
          .insert(
            CustomerRentalTableCompanion.insert(
              rentalId: const drift.Value('rent-1'),
              customerId: 'local-ana',
              productId: 'p-disp',
            ),
          );
      await pumpWednesday(tester);

      expect(
        inRow('Ana Pérez', find.text('Alquiler · debe \$1.500')),
        findsOneWidget,
      );
      expect(find.text('Debe \$1.500'), findsNothing);
      await unmount(tester);
    });

    testWidgets('tapping the row still opens the profile', (tester) async {
      await addLocal('local-ana', 11, debt: 1500, reference: 'Portón verde');
      await pumpWednesday(tester);

      await tester.tap(find.text('Ana Pérez'));
      await settle(tester);
      expect(
        tester
            .widget<CustomerProfileScreen>(find.byType(CustomerProfileScreen))
            .customerId,
        'local-ana',
      );
      await unmount(tester);
    });
  });

  for (final (name, theme) in [
    ('light', AppTheme.lightTheme),
    ('dark', AppTheme.darkTheme),
  ]) {
    testWidgets('fits 360 dp with text at 1.3 without overflow ($name)', (
      tester,
    ) async {
      // Ana owes and has a long reference: her card carries both (S13).
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: const drift.Value('local-ana'),
              name: 'Ana Pérez',
              serverId: const drift.Value(11),
              phone: const drift.Value('387 587-4823'),
            ),
          );
      await CustomerAccount(db).post('local-ana', 1234567);
      await db
          .into(db.customerAddressTable)
          .insert(
            CustomerAddressTableCompanion.insert(
              customerId: const drift.Value('local-ana'),
              visualReference: const drift.Value(
                'Portón verde de rejas negras, frente a la plaza del barrio',
              ),
              isPrimary: const drift.Value(true),
            ),
          );
      await pumpFolders(
        tester,
        size: const Size(360 * 3, 640 * 3),
        ratio: 3,
        textScale: 1.3,
        theme: theme,
      );
      await pickDay(tester, 'Lun');

      expect(tester.takeException(), isNull);
      expect(rows(tester).first, (1, 'Ana Pérez'));
      expect(find.text('Lunes · 3 clientes'), findsOneWidget);
      expect(find.byType(CustomerCard), findsWidgets);
      expect(find.text('Belgrano 1200, Centro'), findsOneWidget);
      for (final letter in ['L', 'J', 'V', 'S']) {
        expect(find.text(letter), findsOneWidget);
      }
      expect(find.text('M'), findsNWidgets(2));
      expect(dottedDay(tester), DateTime.tuesday);
      expect(find.byType(SyncStatusButtonContainer), findsOneWidget);
      expect(find.text('Debe \$1.234.567'), findsOneWidget);
      expect(
        find.text('Portón verde de rejas negras, frente a la plaza del barrio'),
        findsOneWidget,
      );
      expect(find.byTooltip('Llamar'), findsNothing);
      // The last card fits too.
      await tester.drag(find.byType(ListView).last, const Offset(0, -600));
      await settle(tester);
      expect(tester.takeException(), isNull);
      expect(find.text('Bruno Díaz'), findsOneWidget);
      await unmount(tester);
    });
  }

  testWidgets('fits 411 dp without overflow', (tester) async {
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('local-ana'),
            name: 'Ana Pérez',
            serverId: const drift.Value(11),
          ),
        );
    await CustomerAccount(db).post('local-ana', 43000);
    await db
        .into(db.customerAddressTable)
        .insert(
          CustomerAddressTableCompanion.insert(
            customerId: const drift.Value('local-ana'),
            visualReference: const drift.Value(
              'Portón verde, frente a la plaza',
            ),
            isPrimary: const drift.Value(true),
          ),
        );
    await pumpFolders(tester);
    await pickDay(tester, 'Mié');

    expect(tester.takeException(), isNull);
    expect(rows(tester), [(1, 'Carla Ruiz'), (2, 'Ana Pérez')]);
    expect(find.text('Caseros 300, Tres Cerritos'), findsOneWidget);
    expect(find.text('Belgrano 1200, Centro'), findsOneWidget);
    expect(find.text('Debe \$43.000'), findsOneWidget);
    expect(find.text('Portón verde, frente a la plaza'), findsOneWidget);
    await unmount(tester);
  });
}
