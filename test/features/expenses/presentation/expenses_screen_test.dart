import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/expenses/data/repositories/driver_expense.repository.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';
import 'package:app/features/expenses/presentation/screens/expenses_screen.dart';
import 'package:app/features/expenses/presentation/widgets/expense_form_sheet.dart';
import 'package:app/features/sync/data/repositories/pending_change.repository.dart';

/// S2 (#16): the day's expenses with their total; add, edit and delete
/// before the push, cancel after it, the office's read-only.
void main() {
  late AppDatabase db;
  late DriftDriverExpenseRepository repo;
  final now = DateTime(2026, 12, 5, 11);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = DriftDriverExpenseRepository(db);
  });

  Future<void> pump(WidgetTester tester) async {
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await db.close();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => now),
          driverExpensesEnabledProvider.overrideWithValue(true),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: const ExpensesScreen(),
        ),
      ),
    );
    await settle(tester);
  }

  Future<void> stored(
    WidgetTester tester,
    DriverExpense expense, {
    int? serverId,
  }) =>
      tester.runAsync(() => repo.storeFromServer(expense, serverId: serverId));

  Future<void> fill(
    WidgetTester tester, {
    String? category,
    String? amount,
    String? note,
  }) async {
    if (category != null) {
      await tester.tap(find.widgetWithText(ChoiceChip, category));
      await tester.pump();
    }
    if (amount != null) {
      await tester.enterText(
        find.byKey(ExpenseFormSheet.amountFieldKey),
        amount,
      );
    }
    if (note != null) {
      await tester.enterText(find.byKey(ExpenseFormSheet.noteFieldKey), note);
    }
    await tester.tap(find.byKey(ExpenseFormSheet.saveButtonKey));
    await settle(tester);
  }

  testWidgets('adds an expense and shows it with the day total', (
    tester,
  ) async {
    await pump(tester);
    expect(find.text('Todavía no cargaste gastos hoy.'), findsOneWidget);

    await tester.tap(find.text('Agregar gasto'));
    await settle(tester);
    await fill(tester, category: 'GNC', amount: '5000', note: 'Carga');

    expect(find.text('GNC'), findsOneWidget);
    expect(find.text('Carga'), findsOneWidget);
    expect(find.text('Sin sincronizar'), findsOneWidget);
    expect(find.text('\$5.000'), findsNWidgets(2));
    expect(find.text('Total del día'), findsOneWidget);
    expect(
      await tester.runAsync(
        () => DriftPendingChangeRepository(db).countPending(),
      ),
      1,
    );
  });

  testWidgets('Otro without a note keeps the sheet open with the reason', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Agregar gasto'));
    await settle(tester);

    await fill(tester, category: 'Otro', amount: '100');

    expect(
      find.text('Para "Otro" escribí una nota (al menos 3 caracteres).'),
      findsOneWidget,
    );
    expect(find.byKey(ExpenseFormSheet.saveButtonKey), findsOneWidget);
    expect(await tester.runAsync(() => repo.watchDay(now).first), isEmpty);
  });

  testWidgets('before the push a tap edits it and it can be deleted', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Agregar gasto'));
    await settle(tester);
    await fill(tester, category: 'Comida', amount: '1500');

    await tester.tap(find.text('Comida'));
    await settle(tester);
    expect(find.text('Editar gasto'), findsOneWidget);
    await fill(tester, amount: '2000');
    expect(find.text('\$2.000'), findsNWidgets(2));

    await tester.tap(find.text('Comida'));
    await settle(tester);
    await tester.tap(find.text('Eliminar gasto'));
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Eliminar'));
    await settle(tester);

    expect(find.text('Todavía no cargaste gastos hoy.'), findsOneWidget);
    expect(await tester.runAsync(() => repo.watchDay(now).first), isEmpty);
  });

  testWidgets('after the push it can only be cancelled, with a reason', (
    tester,
  ) async {
    await stored(
      tester,
      DriverExpense(
        id: 'e-1',
        category: ExpenseCategory.oil,
        amount: 3000,
        spentAt: now,
        origin: ExpenseOrigin.driver,
        status: DriverExpenseStatus.confirmed,
      ),
      serverId: 9,
    );
    await pump(tester);

    await tester.tap(find.text('Aceite'));
    await settle(tester);
    expect(find.text('Anular gasto'), findsWidgets);
    expect(find.byKey(ExpenseFormSheet.amountFieldKey), findsNothing);
    await tester.enterText(
      find.byKey(const Key('cancel-expense-reason')),
      'Cargado dos veces',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Anular gasto'));
    await settle(tester);

    expect(find.text('Anulado'), findsOneWidget);
    expect(find.text('\$0'), findsOneWidget);
    final expense = (await tester.runAsync(
      () => repo.watchDay(now).first,
    ))!.single;
    expect(expense.status, DriverExpenseStatus.cancelled);
    expect(expense.cancellationReason, 'Cargado dos veces');
  });

  testWidgets('an office expense is shown read-only', (tester) async {
    await stored(
      tester,
      DriverExpense(
        id: 'o-1',
        category: ExpenseCategory.food,
        amount: 900,
        spentAt: now,
        origin: ExpenseOrigin.office,
        status: DriverExpenseStatus.confirmed,
      ),
      serverId: 5,
    );
    await pump(tester);

    expect(find.text('Cargado por la oficina'), findsOneWidget);
    await tester.tap(find.text('Comida'));
    await settle(tester);

    expect(find.text('Anular gasto'), findsNothing);
    expect(find.text('Editar gasto'), findsNothing);
  });

  testWidgets('no text is smaller than 12', (tester) async {
    await stored(
      tester,
      DriverExpense(
        id: 'o-1',
        category: ExpenseCategory.food,
        amount: 900,
        note: 'Almuerzo',
        spentAt: now,
        origin: ExpenseOrigin.office,
        status: DriverExpenseStatus.confirmed,
      ),
      serverId: 5,
    );
    await pump(tester);
    await tester.tap(find.text('Agregar gasto'));
    await settle(tester);

    for (final element in find.byType(Text).evaluate()) {
      final text = element.widget as Text;
      final size =
          text.style?.fontSize ?? DefaultTextStyle.of(element).style.fontSize;
      expect(size, greaterThanOrEqualTo(12), reason: text.data);
    }
  });
}

/// Lets the Drift streams and the sheet animations finish; pumpAndSettle
/// alone does not wait for the database isolate-free futures.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 3; i++) {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
  }
}
