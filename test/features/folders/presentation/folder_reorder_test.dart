import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/folders/presentation/providers/folders_providers.dart';
import 'package:app/features/folders/presentation/screens/folder_reorder_screen.dart';
import 'package:app/features/folders/presentation/screens/folders_screen.dart';
import 'package:app/features/folders/presentation/widgets/folder_customer_tile.dart';
import 'package:app/features/folders/presentation/widgets/folder_day_selector.dart';
import 'package:app/features/folders/presentation/widgets/folder_header.dart';
import 'package:app/features/folders/presentation/widgets/folder_reorder_tile.dart';
import 'package:app/features/route/presentation/screens/add_stop_screen.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/domain/models/sync_status.dart';
import 'package:app/features/sync/presentation/providers/sync_providers.dart';

import '../../../support/real_fonts.dart';
import '../fake_folders_remote.dart';
import '../folders_fixture.dart';

/// FT7 S5: in Carpetas the driver drags the customers of a weekday folder
/// into their order and saves it; Sumar parada has no such action.
void main() {
  late AppDatabase db;
  late FakeFoldersRemote remote;
  // A Monday: its folder holds Ana Pérez (11), Kiosco Sol (12) and the
  // unplaced Bruno Díaz (13).
  final now = DateTime(2026, 12, 21, 9, 30);

  setUpAll(() async {
    expect(await loadRealFonts(), isTrue);
  });
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    remote = FakeFoldersRemote.answering(foldersBody());
  });
  tearDown(() => db.close());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  Future<void> pump(WidgetTester tester, Widget home) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          foldersRemoteProvider.overrideWithValue(remote),
          syncStatusProvider.overrideWith(
            (ref) => Stream.value(const SyncStatus()),
          ),
          syncRunningProvider.overrideWith((ref) => Stream.value(false)),
        ],
        child: MaterialApp(theme: AppTheme.lightTheme, home: home),
      ),
    );
    await settle(tester);
  }

  List<(int, String)> rows(WidgetTester tester) => [
    for (final tile in tester.widgetList<FolderCustomerTile>(
      find.byType(FolderCustomerTile),
    ))
      (tile.customer.order, tile.customer.name),
  ];

  Future<List<PendingChangeTableData>> folderOrders() => (db.select(
    db.pendingChangeTable,
  )..where((t) => t.entity.equals(PendingEntity.folderOrder.wireName))).get();

  testWidgets('dragging a customer and saving shows the new order in '
      'Carpetas and queues one folder order', (tester) async {
    await pump(tester, const FoldersScreen());
    expect(rows(tester), [
      (1, 'Ana Pérez'),
      (2, 'Kiosco Sol'),
      (3, 'Bruno Díaz'),
    ]);

    await tester.tap(find.byKey(FolderHeader.reorderKey));
    await settle(tester);
    expect(find.byType(FolderReorderScreen), findsOneWidget);
    expect(find.text('Ordenar Lunes'), findsOneWidget);
    // Nothing to save until a customer moves.
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Guardar'))
          .onPressed,
      isNull,
    );

    await tester.drag(
      find.byKey(FolderReorderTile.handleKey(11)),
      const Offset(0, 110),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await settle(tester);

    expect(find.byType(FolderReorderScreen), findsNothing);
    expect(rows(tester), [
      (1, 'Kiosco Sol'),
      (2, 'Ana Pérez'),
      (3, 'Bruno Díaz'),
    ]);
    final orders = await folderOrders();
    expect(orders, hasLength(1));
    final payload = jsonDecode(orders.single.payload!) as Map;
    expect(orders.single.entityId, '1');
    expect(orders.single.status, PendingStatus.pending.wireName);
    expect(payload['customers'], [12, 11, 13]);
    expect(payload['uuid'], isA<String>());

    await unmount(tester);
  });

  testWidgets('going back without saving queues nothing', (tester) async {
    await pump(tester, const FoldersScreen());
    await tester.tap(find.byKey(FolderHeader.reorderKey));
    await settle(tester);
    await tester.drag(
      find.byKey(FolderReorderTile.handleKey(11)),
      const Offset(0, 110),
    );
    await tester.pumpAndSettle();

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Descartar'));
    await settle(tester);

    expect(find.byType(FolderReorderScreen), findsNothing);
    expect(rows(tester).first, (1, 'Ana Pérez'));
    expect(await folderOrders(), isEmpty);

    await unmount(tester);
  });

  testWidgets('a day with fewer than two customers has nothing to order', (
    tester,
  ) async {
    await pump(tester, const FoldersScreen());
    // Friday holds only Diego Luna.
    await tester.tap(find.byKey(FolderDaySelector.dayKey(DateTime.friday)));
    await settle(tester);

    expect(find.byKey(FolderHeader.reorderKey), findsNothing);

    await unmount(tester);
  });

  testWidgets('Sumar parada does not offer to reorder the folder', (
    tester,
  ) async {
    await pump(tester, const AddStopScreen());
    expect(rows(tester), isNotEmpty);

    expect(find.byKey(FolderHeader.reorderKey), findsNothing);
    expect(find.text('Ordenar'), findsNothing);
    expect(find.byType(FolderReorderTile), findsNothing);

    await unmount(tester);
  });
}
