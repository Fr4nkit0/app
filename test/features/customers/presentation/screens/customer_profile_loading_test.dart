import 'dart:async';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/history/presentation/providers/customer_history_download_provider.dart';
import 'package:app/features/history/presentation/providers/customer_history_provider.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';

import '../../../history/data/fake_customer_history_remote.dart';

/// Lets the in-memory database answer; its queries run outside fake time.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }
}

/// S3: what the profile is still loading shows as a skeleton in its place,
/// never as a spinner.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    await db
        .into(db.customerTable)
        .insert(
          CustomerTableCompanion.insert(
            customerId: const drift.Value('cust-1'),
            name: 'Sanatorio',
            serverId: const drift.Value(10),
          ),
        );
  });
  tearDown(() => db.close());

  Future<void> pumpProfile(
    WidgetTester tester, {
    List<Override> overrides = const [],
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          customerHistoryRemoteProvider.overrideWithValue(
            FakeCustomerHistoryRemote.alwaysEmpty(),
          ),
          ...overrides,
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const CustomerProfileScreen(customerId: 'cust-1'),
        ),
      ),
    );
    await settle(tester);
  }

  // Drift schedules a zero-duration timer when a watched query is cancelled.
  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  testWidgets('while the customer loads the whole profile is a skeleton', (
    tester,
  ) async {
    final never = StreamController<Customer?>();
    addTearDown(never.close);
    await pumpProfile(
      tester,
      overrides: [
        customerByIdProvider('cust-1').overrideWith((ref) => never.stream),
      ],
    );

    expect(find.bySemanticsLabel('Cargando'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Comodatos activos'), findsNothing);
    await unmount(tester);
  });

  testWidgets('while the history loads its place is a skeleton', (
    tester,
  ) async {
    final never = StreamController<List<CustomerRecord>>.broadcast();
    addTearDown(never.close);
    await pumpProfile(
      tester,
      overrides: [
        customerRecordsProvider.overrideWith((ref, query) => never.stream),
      ],
    );

    expect(find.text('Comodatos activos'), findsOneWidget);
    expect(find.bySemanticsLabel('Cargando'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await unmount(tester);
  });

  testWidgets('while the containers in custody load their rows are a '
      'skeleton', (tester) async {
    final never = StreamController<List<CustomerContainerBalance>>();
    addTearDown(never.close);
    await pumpProfile(
      tester,
      overrides: [
        customerContainerBalancesProvider(
          'cust-1',
        ).overrideWith((ref) => never.stream),
      ],
    );

    expect(find.text('Comodatos activos'), findsOneWidget);
    // The card is one tap target: its label merges the skeleton's.
    expect(find.bySemanticsLabel(RegExp(r'\bCargando$')), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await unmount(tester);
  });
}
