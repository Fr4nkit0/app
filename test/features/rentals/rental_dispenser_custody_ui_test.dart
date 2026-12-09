import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/domain/return_locks.dart';
import 'package:app/features/inventory/domain/usecases/register_container_return.usecase.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/inventory/presentation/providers/register_container_return_usecase_provider.dart';
import 'package:app/features/inventory/presentation/widgets/container_return_dialog.dart';
import 'package:app/features/inventory/presentation/widgets/register_container_return_dialog.dart';
import 'package:app/features/rentals/domain/models/rental_end_reason.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/widgets/end_rental_sheet.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';
import 'package:app/features/inventory/domain/models/truck_containers.dart';

class _RecordingReturn implements RegisterContainerReturnUseCase {
  final calls = <Map<String, int>>[];

  @override
  Future<void> execute({
    required String customerId,
    required Map<String, int> returns,
    String? visitId,
    String? routeId,
  }) async {
    calls.add(returns);
  }
}

/// What the driver sees of the dispenser rules (S12): the start sheet says
/// whether a dispenser goes, the return dialogs lock the rental's
/// dispenser, and the ending assumes it came back.
void main() {
  const offer = RentalOffer(
    productId: 'rental',
    productName: 'Alquiler',
    containerType: 'FRIO_Y_CALOR',
    includedProductId: 'water',
    includedProductName: 'Bidón 20L',
    includedContainerType: 'BIDON_20L',
    includedQuantity: 4,
  );
  const types = [
    ContainerType(id: 1, code: 'BIDON_20L', label: 'Bidón 20L'),
    ContainerType(id: 5, code: 'FRIO_Y_CALOR', label: 'Dispenser'),
  ];

  void tallView(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2600);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
  }

  group('start sheet (S12 a)', () {
    Future<StartRentalChoice? Function()> openSheet(
      WidgetTester tester, {
      required Map<String, int> custody,
    }) async {
      tallView(tester);
      StartRentalChoice? choice;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: [MarilinTokens.light]),
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () async => choice = await showStartRentalSheet(
                  context,
                  offers: const [offer],
                  containerTypes: types,
                  custody: custody,
                  fees: const {},
                  // Dispensers loaded on today's truck (S12, L8).
                  truck: const {
                    'FRIO_Y_CALOR': TruckContainers(
                      loaded: 20,
                      remaining: 20,
                      hasActivity: true,
                    ),
                  },
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return () => choice;
    }

    Future<void> confirm(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(StartRentalSheet.confirmKey));
      await tester.tap(find.byKey(StartRentalSheet.confirmKey));
      await tester.pumpAndSettle();
    }

    testWidgets('without a dispenser in custody it always delivers one: a '
        'fixed line, no switch', (tester) async {
      final result = await openSheet(tester, custody: const {});

      expect(find.text('Se entrega el Dispenser Frío y Calor'), findsOneWidget);
      expect(find.byType(Switch), findsNothing);
      expect(find.text('Entregó el dispenser'), findsNothing);
      expect(find.text('Ya tiene el dispenser en comodato'), findsNothing);

      await confirm(tester);
      expect(result()!.dispensersDelivered, 1);
    });

    testWidgets('holding one already, none is delivered and the sheet says '
        'so', (tester) async {
      final result = await openSheet(
        tester,
        custody: const {'FRIO_Y_CALOR': 1},
      );

      expect(find.text('Ya tiene el dispenser en comodato'), findsOneWidget);
      expect(find.text('Se entrega el Dispenser Frío y Calor'), findsNothing);
      expect(find.byType(Switch), findsNothing);

      await confirm(tester);
      expect(result()!.dispensersDelivered, 0);
    });
  });

  group('return dialogs lock the rental dispenser (S12 b)', () {
    testWidgets('a locked type shows the hint, cannot go up and confirms '
        'as 0 even when it started above', (tester) async {
      Map<String, int>? confirmed;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: [MarilinTokens.light]),
          home: Scaffold(
            body: ContainerReturnDialog(
              containerTypes: types,
              custody: const {'BIDON_20L': 2, 'FRIO_Y_CALOR': 1},
              lockedTypes: const {'FRIO_Y_CALOR'},
              initialReturns: const {'FRIO_Y_CALOR': 1},
              onConfirm: (returns) => confirmed = returns,
            ),
          ),
        ),
      );

      expect(find.text(lockedReturnHint), findsOneWidget);
      final plus = find.widgetWithIcon(IconButton, Icons.add_circle_outline);
      // Bidón first, dispenser second, in catalog order.
      expect(tester.widget<IconButton>(plus.at(0)).onPressed, isNotNull);
      expect(tester.widget<IconButton>(plus.at(1)).onPressed, isNull);

      await tester.tap(plus.at(0));
      await tester.pump();
      await tester.tap(find.text('Guardar'));
      await tester.pump();

      expect(confirmed, {'BIDON_20L': 1, 'FRIO_Y_CALOR': 0});
    });

    testWidgets('"Registrar Retorno de Envases" locks the types of the '
        "customer's active rental", (tester) async {
      final recording = _RecordingReturn();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            registerContainerReturnUseCaseProvider.overrideWithValue(recording),
            containerTypesProvider.overrideWith((_) => Stream.value(types)),
            customerContainerBalancesProvider('c-1').overrideWith(
              (_) => Stream.value(const [
                CustomerContainerBalance(
                  customerId: 'c-1',
                  containerType: 'FRIO_Y_CALOR',
                  quantity: 1,
                ),
              ]),
            ),
            customerLentContainerTypesProvider(
              'c-1',
            ).overrideWith((_) => Stream.value(const {'FRIO_Y_CALOR'})),
          ],
          child: MaterialApp(
            theme: ThemeData(extensions: [MarilinTokens.light]),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) =>
                        const RegisterContainerReturnDialog(customerId: 'c-1'),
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

      expect(find.text(lockedReturnHint), findsOneWidget);
      // The jug the customer does not hold is hidden (S4).
      expect(find.text('Bidón 20L'), findsNothing);
      final plus = find.widgetWithIcon(IconButton, Icons.add_circle_outline);
      expect(plus, findsOneWidget);
      expect(tester.widget<IconButton>(plus).onPressed, isNull);
      await tester.tap(find.text('Guardar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(recording.calls.single, {'FRIO_Y_CALOR': 0});
      await tester.pumpAndSettle(const Duration(seconds: 4));
    });
  });

  group('end sheet (S12 c)', () {
    Future<EndRentalChoice? Function()> openSheet(WidgetTester tester) async {
      tallView(tester);
      EndRentalChoice? choice;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () async => choice = await showEndRentalSheet(
                  context,
                  productName: 'Alquiler',
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return () => choice;
    }

    bool selected(WidgetTester tester, Key key) =>
        tester.widget<ChoiceChip>(find.byKey(key)).selected;

    testWidgets('"¿Devolvió el dispenser?" starts on Sí: a reason is '
        'enough to confirm', (tester) async {
      final result = await openSheet(tester);

      expect(selected(tester, EndRentalSheet.returnedYesKey), isTrue);
      expect(selected(tester, EndRentalSheet.returnedNoKey), isFalse);
      await tester.tap(find.text('Se mudó'));
      await tester.pump();
      await tester.tap(find.byKey(EndRentalSheet.confirmKey));
      await tester.pumpAndSettle();

      expect(result()!.dispensersReturned, 1);
      expect(result()!.reason, RentalEndReason.moved);
    });

    testWidgets('choosing No asks first; backing out keeps Sí', (tester) async {
      await openSheet(tester);

      await tester.tap(find.byKey(EndRentalSheet.returnedNoKey));
      await tester.pumpAndSettle();
      expect(
        find.text('El dispenser queda en comodato sin alquiler. ¿Confirmás?'),
        findsOneWidget,
      );
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();

      expect(selected(tester, EndRentalSheet.returnedYesKey), isTrue);
      expect(selected(tester, EndRentalSheet.returnedNoKey), isFalse);
    });

    testWidgets('confirming No ends without the dispenser', (tester) async {
      final result = await openSheet(tester);

      await tester.tap(find.text('Se mudó'));
      await tester.tap(find.byKey(EndRentalSheet.returnedNoKey));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirmar'));
      await tester.pumpAndSettle();
      expect(selected(tester, EndRentalSheet.returnedNoKey), isTrue);

      await tester.tap(find.byKey(EndRentalSheet.confirmKey));
      await tester.pumpAndSettle();
      expect(result()!.dispensersReturned, 0);
    });
  });
}
