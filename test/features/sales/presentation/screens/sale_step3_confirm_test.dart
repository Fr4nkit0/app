import 'dart:async';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/theme/marilin_motion.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/inventory/presentation/widgets/container_return_dialog.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sales/presentation/providers/register_sale_usecase_provider.dart';
import 'package:app/features/sales/presentation/providers/sale_draft_provider.dart';
import 'package:app/features/sales/presentation/screens/sale_step3_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../support/container_types.dart';
import '../../../../support/real_fonts.dart';

class _FakeRegisterSale implements RegisterSaleUseCase {
  Completer<void> completer = Completer<void>();
  int calls = 0;
  List<ContainerMovement>? movements;

  @override
  Future<void> execute(
    Sale sale, {
    Payment? payment,
    List<ContainerMovement>? containerMovements,
    int debtAmount = 0,
  }) {
    calls++;
    movements = containerMovements;
    return completer.future;
  }
}

class _PreparedDraft extends SaleDraft {
  _PreparedDraft([this.containerType, this.available]);

  final String? containerType;
  final int? available;

  @override
  SaleDraftState build() => SaleDraftState(
    customer: Customer(
      id: 'c-1',
      name: 'Kiosco Norte',
      addresses: const [],
      preferences: const [],
    ),
    items: [
      SaleItem(
        product: Product(
          id: 'p-1',
          name: 'Agua 20L',
          unitLabel: 'bidón',
          price: 1500,
          containerType: containerType,
          available: available,
        ),
        quantity: 2,
      ),
    ],
    returnedContainers: {?containerType: 2},
    paymentMethod: PaymentMethod.cash,
  );
}

void main() {
  setUpAll(() async {
    expect(
      await loadRealFonts(),
      isTrue,
      reason: 'Roboto was not found in the Flutter SDK cache',
    );
  });

  late _FakeRegisterSale fake;

  Future<void> pumpScreen(
    WidgetTester tester, {
    String? containerType,
    int? available,
    List<CustomerContainerBalance> custody = const [],
    List<ContainerType> types = catalogContainerTypes,
  }) async {
    fake = _FakeRegisterSale();
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          saleDraftProvider.overrideWith(
            () => _PreparedDraft(containerType, available),
          ),
          registerSaleUseCaseProvider.overrideWithValue(fake),
          customerContainerBalancesProvider.overrideWith(
            (ref, id) => Stream.value(custody),
          ),
          containerTypesProvider.overrideWith((ref) => Stream.value(types)),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const SaleStep3Screen(),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  final confirmButton = find.widgetWithText(FilledButton, 'Confirmar');
  final backButton = find.widgetWithText(OutlinedButton, 'Atrás');

  testWidgets('the confirm button shrinks while pressed (S5)', (tester) async {
    await pumpScreen(tester);
    double scale() => tester
        .widget<AnimatedScale>(
          find.ancestor(
            of: confirmButton,
            matching: find.byType(AnimatedScale),
          ),
        )
        .scale;

    final gesture = await tester.startGesture(tester.getCenter(confirmButton));
    await tester.pump();
    expect(scale(), MarilinMotion.pressedScale);

    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(scale(), 1);
    expect(fake.calls, 0);
  });

  testWidgets('a second tap while pending runs the sale once and locks the '
      'footer', (tester) async {
    await pumpScreen(tester);

    await tester.tap(confirmButton);
    await tester.pump();
    await tester.tap(find.byType(FilledButton), warnIfMissed: false);
    await tester.pump();

    expect(fake.calls, 1);
    expect(
      find.descendant(
        of: find.byType(FilledButton),
        matching: find.byType(CircularProgressIndicator),
      ),
      findsOneWidget,
    );
    expect(find.text('Confirmar'), findsNothing);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(tester.widget<OutlinedButton>(backButton).onPressed, isNull);

    fake.completer.complete();
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('a failed sale keeps the screen, re-enables Confirmar and '
      'shows a friendly toast', (tester) async {
    await pumpScreen(tester);

    await tester.tap(confirmButton);
    await tester.pump();
    fake.completer.completeError(StorageFailure(Exception('db exploded')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(SaleStep3Screen), findsOneWidget);
    expect(tester.widget<FilledButton>(confirmButton).onPressed, isNotNull);
    expect(tester.widget<OutlinedButton>(backButton).onPressed, isNotNull);
    expect(find.text('No se guardó la venta. Reintentá.'), findsOneWidget);
    expect(find.textContaining('db exploded'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('a sale the rules reject shows the rule message', (tester) async {
    await pumpScreen(tester);

    await tester.tap(confirmButton);
    await tester.pump();
    fake.completer.completeError(
      const ValidationFailure('La venta no tiene productos.'),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.byType(SaleStep3Screen), findsOneWidget);
    expect(find.text('La venta no tiene productos.'), findsOneWidget);
    expect(find.text('No se guardó la venta. Reintentá.'), findsNothing);

    await tester.pumpAndSettle(const Duration(seconds: 6));
  });

  testWidgets('a saved sale without a visit goes back to the first route '
      'with the success toast', (tester) async {
    await pumpScreen(tester);

    await tester.tap(confirmButton);
    await tester.pump();
    fake.completer.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 1000));

    expect(find.byType(SaleStep3Screen), findsNothing);
    expect(find.text('Venta registrada con éxito'), findsOneWidget);

    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('a sale over a negative truck stock can still be confirmed', (
    tester,
  ) async {
    await pumpScreen(tester, available: -1);

    expect(tester.widget<FilledButton>(confirmButton).onPressed, isNotNull);
    await tester.tap(confirmButton);
    await tester.pump();
    expect(fake.calls, 1);

    fake.completer.complete();
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  testWidgets('with custody the driver confirms the returns before the sale '
      'is recorded', (tester) async {
    await pumpScreen(
      tester,
      containerType: 'BIDON_20L',
      custody: const [
        CustomerContainerBalance(
          customerId: 'c-1',
          containerType: 'BIDON_20L',
          quantity: 5,
        ),
      ],
    );

    await tester.tap(confirmButton);
    await tester.pumpAndSettle();

    expect(find.text('Retorno de Envases'), findsOneWidget);
    expect(find.text('Bidón 20L'), findsOneWidget);
    expect(find.text('Sifón 1.5L'), findsNothing);
    // S5: the count starts at 0, not at the 2 delivered.
    expect(
      find.descendant(of: find.byType(AlertDialog), matching: find.text('0')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Sumar'));
    await tester.pump();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, 'Confirmar'),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(AlertDialog), findsNothing);
    expect(fake.calls, 1);
    final movement = fake.movements!.single;
    expect(movement.containerType, 'BIDON_20L');
    expect(movement.deliveredQuantity, 2);
    expect(movement.returnedQuantity, 1);

    fake.completer.complete();
    await tester.pumpAndSettle(const Duration(seconds: 4));
  });

  group('returns at sale close (S3-S5)', () {
    const skeleton = ContainerType(
      id: 3,
      code: ContainerType.skeletonCode,
      label: 'Esqueleto',
    );
    const custody = [
      CustomerContainerBalance(
        customerId: 'c-1',
        containerType: 'BIDON_20L',
        quantity: 0,
      ),
      CustomerContainerBalance(
        customerId: 'c-1',
        containerType: 'SIFON_2L',
        quantity: 4,
      ),
      CustomerContainerBalance(
        customerId: 'c-1',
        containerType: ContainerType.skeletonCode,
        quantity: 2,
      ),
    ];
    Finder inDialog(Finder finder) =>
        find.descendant(of: find.byType(AlertDialog), matching: finder);

    testWidgets('asks with custody even when the sale delivers no '
        'containers, listing only the types held, all at 0', (tester) async {
      await pumpScreen(
        tester,
        custody: custody,
        types: [...catalogContainerTypes, skeleton],
      );

      await tester.tap(confirmButton);
      await tester.pumpAndSettle();

      expect(find.text('Retorno de Envases'), findsOneWidget);
      expect(
        inDialog(find.textContaining('Se registran con esta venta.')),
        findsOneWidget,
      );
      expect(inDialog(find.text('Sifón 1.5L')), findsOneWidget);
      // Zero custody is hidden; the skeleton goes in its own section.
      expect(inDialog(find.text('Bidón 20L')), findsNothing);
      expect(inDialog(find.text('Esqueleto')), findsNothing);
      expect(inDialog(find.text('0')), findsOneWidget);
      expect(fake.calls, 0);
    });

    testWidgets('a return of a type not in the order goes with the sale', (
      tester,
    ) async {
      await pumpScreen(tester, containerType: 'BIDON_20L', custody: custody);

      await tester.tap(confirmButton);
      await tester.pumpAndSettle();
      expect(inDialog(find.text('Bidón 20L')), findsNothing);
      await tester.tap(inDialog(find.byTooltip('Sumar')));
      await tester.pump();
      await tester.tap(inDialog(find.byTooltip('Sumar')));
      await tester.pump();
      await tester.tap(
        inDialog(find.widgetWithText(FilledButton, 'Confirmar')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(fake.calls, 1);
      expect(
        {
          for (final m in fake.movements!)
            m.containerType: (m.deliveredQuantity, m.returnedQuantity),
        },
        {'BIDON_20L': (2, 0), 'SIFON_2L': (0, 2)},
      );

      fake.completer.complete();
      await tester.pumpAndSettle(const Duration(seconds: 4));
    });

    testWidgets('without custody the sale is recorded without asking', (
      tester,
    ) async {
      await pumpScreen(tester, containerType: 'BIDON_20L');

      await tester.tap(confirmButton);
      await tester.pump();

      expect(find.byType(ContainerReturnDialog), findsNothing);
      expect(fake.calls, 1);
      final movement = fake.movements!.single;
      expect(movement.deliveredQuantity, 2);
      expect(movement.returnedQuantity, 0);

      fake.completer.complete();
      await tester.pumpAndSettle(const Duration(seconds: 4));
    });
  });

  group('a fast double tap on Confirmar (S10)', () {
    const custody = [
      CustomerContainerBalance(
        customerId: 'c-1',
        containerType: 'BIDON_20L',
        quantity: 5,
      ),
    ];

    testWidgets('opens one returns dialog and records the sale once', (
      tester,
    ) async {
      await pumpScreen(tester, containerType: 'BIDON_20L', custody: custody);

      await tester.tap(confirmButton);
      await tester.tap(confirmButton, warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(find.byType(ContainerReturnDialog), findsOneWidget);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(FilledButton, 'Confirmar'),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(ContainerReturnDialog), findsNothing);
      expect(fake.calls, 1);

      fake.completer.complete();
      await tester.pumpAndSettle(const Duration(seconds: 4));
      expect(fake.calls, 1);
    });

    testWidgets('closing the returns dialog saves nothing and Confirmar '
        'works again', (tester) async {
      await pumpScreen(tester, containerType: 'BIDON_20L', custody: custody);

      await tester.tap(confirmButton);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextButton),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ContainerReturnDialog), findsNothing);
      expect(fake.calls, 0);
      expect(tester.widget<FilledButton>(confirmButton).onPressed, isNotNull);
      expect(tester.widget<OutlinedButton>(backButton).onPressed, isNotNull);

      await tester.tap(confirmButton);
      await tester.pumpAndSettle();
      expect(find.byType(ContainerReturnDialog), findsOneWidget);
    });
  });
}
