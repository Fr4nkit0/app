import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/balance_corrections/presentation/correct_balance.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';

/// S3: until every balance is read the correction sheet shows a skeleton,
/// not a spinner.
void main() {
  testWidgets('shows a skeleton while the balances are read', (tester) async {
    final pending = StreamController<int>();
    addTearDown(pending.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          customerBalanceProvider('c-1').overrideWith((ref) => pending.stream),
          customerContainerBalancesProvider('c-1').overrideWith(
            (ref) => Stream.value(const <CustomerContainerBalance>[]),
          ),
          containerTypesProvider.overrideWith(
            (ref) => Stream.value(const <ContainerType>[]),
          ),
          customerUnitsInFavorProvider(
            'c-1',
          ).overrideWith((ref) => Stream.value(const <UnitsInFavor>[])),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => correctBalance(context, customerId: 'c-1'),
                child: const Text('Corregir'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Corregir'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.bySemanticsLabel('Cargando'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
