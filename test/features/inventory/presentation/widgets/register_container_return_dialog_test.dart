import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/inventory/domain/models/truck_skeletons.dart';
import 'package:app/features/inventory/domain/usecases/register_container_return.usecase.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/inventory/presentation/providers/register_container_return_usecase_provider.dart';
import 'package:app/features/inventory/presentation/widgets/register_container_return_dialog.dart';

class _FakeRegisterContainerReturn implements RegisterContainerReturnUseCase {
  _FakeRegisterContainerReturn({this.failure});

  final Object? failure;
  final calls =
      <({String customerId, String? visitId, Map<String, int> returns})>[];

  @override
  Future<void> execute({
    required String customerId,
    required Map<String, int> returns,
    String? visitId,
    String? routeId,
  }) async {
    calls.add((customerId: customerId, visitId: visitId, returns: returns));
    if (failure case final failure?) throw failure;
  }
}

Future<void> _openDialog(
  WidgetTester tester,
  _FakeRegisterContainerReturn fake, {
  List<ContainerType> catalog = const [
    ContainerType(id: 1, code: 'JUG', label: 'Bidón 20L'),
    ContainerType(id: 2, code: 'SIPHON', label: 'Sifón 1.5L'),
  ],
  TruckSkeletons? truck,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        registerContainerReturnUseCaseProvider.overrideWithValue(fake),
        containerTypesProvider.overrideWith((_) => Stream.value(catalog)),
        truckSkeletonsProvider.overrideWith((_) => Stream.value(truck)),
        customerContainerBalancesProvider('c-1').overrideWith(
          (_) => Stream.value(const [
            CustomerContainerBalance(
              customerId: 'c-1',
              containerType: 'SIPHON',
              quantity: 1,
            ),
          ]),
        ),
      ],
      child: MaterialApp(
        theme: ThemeData(extensions: [MarilinTokens.light]),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const RegisterContainerReturnDialog(
                  customerId: 'c-1',
                  visitId: 's-1',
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

void main() {
  testWidgets(
    'saves the returns of the types under custody and closes with a toast',
    (tester) async {
      final fake = _FakeRegisterContainerReturn();
      await _openDialog(tester, fake);

      // S4: the jug the customer does not hold is hidden; all start at 0.
      expect(find.text('Bidón 20L'), findsNothing);
      expect(find.text('Sifón 1.5L'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(AlertDialog), matching: find.text('0')),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Sumar').last);
      await tester.pump();
      await tester.tap(find.text('Guardar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(fake.calls.single.customerId, 'c-1');
      expect(fake.calls.single.visitId, 's-1');
      expect(fake.calls.single.returns, {'SIPHON': 1});
      expect(find.byType(RegisterContainerReturnDialog), findsNothing);
      expect(find.text('Retorno de envases registrado'), findsOneWidget);

      await tester.pumpAndSettle(const Duration(seconds: 4));
    },
  );

  testWidgets(
    'a failed return shows a toast and keeps the dialog open to retry',
    (tester) async {
      final fake = _FakeRegisterContainerReturn(
        failure: StorageFailure(Exception('disk full')),
      );
      await _openDialog(tester, fake);

      await tester.tap(find.byTooltip('Sumar').last);
      await tester.pump();
      await tester.tap(find.text('Guardar'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(fake.calls, hasLength(1));
      expect(find.byType(RegisterContainerReturnDialog), findsOneWidget);
      expect(
        find.text('No se registró la devolución. Reintentá.'),
        findsOneWidget,
      );
      expect(find.text('Retorno de envases registrado'), findsNothing);

      await tester.pumpAndSettle(const Duration(seconds: 4));
    },
  );

  testWidgets('the skeleton is only returned: no delivery, no truck', (
    tester,
  ) async {
    final fake = _FakeRegisterContainerReturn();
    await _openDialog(
      tester,
      fake,
      catalog: const [
        ContainerType(id: 1, code: 'JUG', label: 'Bidón 20L'),
        ContainerType(id: 3, code: 'ESQUELETO', label: 'Esqueleto'),
      ],
      truck: const TruckSkeletons(loaded: 6, remaining: 4, hasActivity: true),
    );

    expect(find.text('Entregar al cliente'), findsNothing);
    expect(find.textContaining('En el camión'), findsNothing);

    // The customer holds neither a jug nor a skeleton: nothing to hand back.
    expect(find.text('Esqueleto'), findsNothing);
    expect(find.text('Bidón 20L'), findsNothing);
    expect(
      find.text('El cliente no tiene envases en custodia.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Guardar'));
    await tester.pump();

    expect(fake.calls, isEmpty);
    expect(find.byType(RegisterContainerReturnDialog), findsOneWidget);
  });
}
