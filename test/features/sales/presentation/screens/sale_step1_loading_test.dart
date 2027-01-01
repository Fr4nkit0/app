import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/data/repositories/drift.customer.repository.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/presentation/providers/customer_repository_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/products/presentation/providers/product_list_provider.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/presentation/providers/sale_draft_provider.dart';
import 'package:app/features/sales/presentation/screens/sale_step1_screen.dart';

/// Customers whose first page never arrives.
class _PendingCustomerRepository extends DriftCustomerRepository {
  _PendingCustomerRepository(super.db);

  final page = Completer<List<Customer>>();

  @override
  Future<List<Customer>> getCustomersPage({
    required int page,
    required int pageSize,
  }) => this.page.future;
}

class _CustomerDraft extends SaleDraft {
  @override
  SaleDraftState build() => SaleDraftState(
    customer: Customer(
      id: 'c-1',
      name: 'Kiosco Norte',
      addresses: const [],
      preferences: const [],
    ),
  );
}

/// S3: the customer picker and the product list show skeletons, not
/// spinners, while they load.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, List<Override> overrides) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), ...overrides],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const SaleStep1Screen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> unmount(WidgetTester tester) async {
    // Drift schedules a zero-duration timer when a watched query is cancelled.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(Duration.zero);
  }

  testWidgets('the first page of customers loads behind a skeleton', (
    tester,
  ) async {
    await pump(tester, [
      customerRepositoryProvider.overrideWithValue(
        _PendingCustomerRepository(db),
      ),
    ]);

    expect(find.bySemanticsLabel('Cargando'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await unmount(tester);
  });

  testWidgets('the customer prices load behind a skeleton', (tester) async {
    final pending = StreamController<List<Product>>();
    addTearDown(pending.close);
    await pump(tester, [
      saleDraftProvider.overrideWith(_CustomerDraft.new),
      customerProductListProvider.overrideWith((ref, id) => pending.stream),
    ]);

    expect(find.text('Kiosco Norte'), findsOneWidget);
    expect(find.bySemanticsLabel('Cargando'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await unmount(tester);
  });
}
