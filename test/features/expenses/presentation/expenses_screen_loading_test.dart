import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/widgets/motion/appear.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/expenses/presentation/providers/driver_expense_providers.dart';
import 'package:app/features/expenses/presentation/screens/expenses_screen.dart';

DriverExpense _expense(String id, ExpenseCategory category) => DriverExpense(
  id: id,
  category: category,
  amount: 5000,
  spentAt: DateTime(2026, 12, 5, 9),
  origin: ExpenseOrigin.driver,
  status: DriverExpenseStatus.pending,
);

/// S3: while the day's expenses load the list shows a skeleton, not a
/// spinner. S4: rows enter once, staggered; a stream update does not replay
/// the ones already shown.
void main() {
  Future<StreamController<List<DriverExpense>>> pumpScreen(
    WidgetTester tester,
  ) async {
    final expenses = StreamController<List<DriverExpense>>();
    addTearDown(expenses.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          driverExpensesEnabledProvider.overrideWithValue(true),
          todayDriverExpensesProvider.overrideWith((ref) => expenses.stream),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ExpensesScreen(),
        ),
      ),
    );
    await tester.pump();
    return expenses;
  }

  double opacityOf(WidgetTester tester, String text) => tester
      .widget<FadeTransition>(
        find
            .descendant(
              of: find.ancestor(
                of: find.text(text),
                matching: find.byType(Appear),
              ),
              matching: find.byType(FadeTransition),
            )
            .first,
      )
      .opacity
      .value;

  testWidgets('rows enter once; a new row enters on its own', (tester) async {
    final expenses = await pumpScreen(tester);

    expenses.add([_expense('e-1', ExpenseCategory.cng)]);
    await tester.pump();
    await tester.pump();
    expect(opacityOf(tester, 'GNC'), lessThan(1));

    await tester.pumpAndSettle();
    expect(opacityOf(tester, 'GNC'), 1);

    expenses.add([
      _expense('e-1', ExpenseCategory.cng),
      _expense('e-2', ExpenseCategory.food),
    ]);
    await tester.pump();
    await tester.pump();
    expect(opacityOf(tester, 'GNC'), 1);
    expect(opacityOf(tester, 'Comida'), lessThan(1));

    await tester.pumpAndSettle();
    expect(opacityOf(tester, 'Comida'), 1);
  });

  testWidgets('shows a skeleton while the expenses load', (tester) async {
    await pumpScreen(tester);

    expect(find.bySemanticsLabel('Cargando'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Agregar gasto'), findsOneWidget);
  });
}
