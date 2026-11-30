import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sales/presentation/providers/register_sale_usecase_provider.dart';
import 'package:app/features/sales/presentation/providers/sale_draft_provider.dart';

class _RecordingRegisterSale implements RegisterSaleUseCase {
  final sales = <Sale>[];

  @override
  Future<void> execute(
    Sale sale, {
    Payment? payment,
    List<ContainerMovement>? containerMovements,
    int debtAmount = 0,
  }) async {
    sales.add(sale);
  }
}

/// Units in favor taken automatically in the sale (S4, S13).
void main() {
  const water = Product(
    id: 'water',
    name: 'Bidón 20L',
    unitLabel: '',
    price: 6500,
  );
  const soda = Product(id: 'soda', name: 'Sifón', unitLabel: '', price: 1500);

  group('SaleDraftState', () {
    SaleDraftState draft(int units, {bool use = true, int quantity = 3}) =>
        SaleDraftState(
          items: [SaleItem(product: water, quantity: quantity)],
          unitsInFavor: {'water': units},
          useUnitsInFavor: use,
        );

    test('4 units in favor, 3 sold: 3 prepaid and nothing to charge', () {
      final state = draft(4);
      expect(state.lines.single.prepaidQuantity, 3);
      expect(state.prepaidUnits, 3);
      expect(state.total, 0);
      expect(state.amountDue, 0);
    });

    test('2 units in favor, 3 sold: 2 prepaid and one charged', () {
      final state = draft(2);
      expect(state.lines.single.prepaidQuantity, 2);
      expect(state.total, 6500);
      expect(state.lines.single.quantity, 3);
    });

    test('turned off: nothing prepaid and the whole sale charged', () {
      final state = draft(4, use: false);
      expect(state.lines.single.prepaidQuantity, 0);
      expect(state.prepaidUnits, 0);
      expect(state.total, 19500);
    });

    test('no units or negative units take nothing', () {
      expect(draft(0).total, 19500);
      expect(draft(-2).total, 19500);
    });

    test('only the products with units in favor are prepaid', () {
      const state = SaleDraftState(
        items: [
          SaleItem(product: water, quantity: 1),
          SaleItem(product: soda, quantity: 2),
        ],
        unitsInFavor: {'water': 4},
      );
      expect(state.total, 3000);
      expect(state.hasUnitsInFavorToApply, isTrue);
    });

    test('credit in favor applies to the amount after the prepaid units', () {
      final state = SaleDraftState(
        items: const [SaleItem(product: water, quantity: 3)],
        unitsInFavor: const {'water': 2},
        customerBalance: -500,
      );
      expect(state.total, 6500);
      expect(state.creditApplied, 500);
      expect(state.amountDue, 6000);
    });

    test('containers move by the full quantity', () {
      final state = SaleDraftState(
        items: [
          SaleItem(
            product: const Product(
              id: 'water',
              name: 'Bidón 20L',
              unitLabel: '',
              price: 6500,
              containerType: 'BIDON_20L',
            ),
            quantity: 3,
          ),
        ],
        unitsInFavor: const {'water': 4},
      );
      expect(state.containerDeliveries.single.quantity, 3);
    });
  });

  group('SaleDraft', () {
    Customer customer(String id) =>
        Customer(id: id, name: id, addresses: const [], preferences: const []);

    late _RecordingRegisterSale useCase;
    late StreamController<List<UnitsInFavor>> units;

    ProviderContainer containerWith({required bool flag}) {
      final container = ProviderContainer(
        overrides: [
          rentalSubscriptionEnabledProvider.overrideWithValue(flag),
          registerSaleUseCaseProvider.overrideWithValue(useCase),
          customerBalanceProvider.overrideWith((ref, id) => Stream.value(0)),
          customerUnitsInFavorProvider.overrideWith((ref, id) => units.stream),
        ],
      );
      container.listen(saleDraftProvider, (_, _) {});
      addTearDown(container.dispose);
      return container;
    }

    setUp(() {
      useCase = _RecordingRegisterSale();
      units = StreamController<List<UnitsInFavor>>.broadcast();
    });
    tearDown(() => units.close());

    Future<SaleDraft> sell(ProviderContainer container) async {
      final notifier = container.read(saleDraftProvider.notifier)
        ..selectCustomer(customer('c-1'))
        ..setQuantity(const SaleItem(product: water, quantity: 0), 3);
      units.add(const [
        UnitsInFavor(productId: 'water', productName: 'Bidón 20L', units: 2),
      ]);
      await pumpEventQueue();
      return notifier;
    }

    test('with the flag on the units of the customer are applied and the '
        'sale carries the prepaid units', () async {
      final container = containerWith(flag: true);
      final notifier = await sell(container);

      expect(container.read(saleDraftProvider).total, 6500);
      notifier.setPaymentMethod(PaymentMethod.cash);
      await notifier.commit();

      final sale = useCase.sales.single;
      expect(sale.total, 6500);
      expect(sale.items.single.quantity, 3);
      expect(sale.items.single.prepaidQuantity, 2);
    });

    test('the driver can turn them off for the sale', () async {
      final container = containerWith(flag: true);
      final notifier = await sell(container);

      notifier.setUseUnitsInFavor(false);
      expect(container.read(saleDraftProvider).total, 19500);
      notifier.setPaymentMethod(PaymentMethod.cash);
      await notifier.commit();

      expect(useCase.sales.single.total, 19500);
      expect(useCase.sales.single.items.single.prepaidQuantity, 0);
    });

    test('every unit from the units in favor is still a \$0 sale while '
        'rental deliveries are off (S1)', () async {
      final container = containerWith(flag: true);
      final notifier = container.read(saleDraftProvider.notifier)
        ..selectCustomer(customer('c-1'))
        ..setQuantity(const SaleItem(product: water, quantity: 0), 3);
      units.add(const [
        UnitsInFavor(productId: 'water', productName: 'Bidón 20L', units: 4),
      ]);
      await pumpEventQueue();

      notifier.setPaymentMethod(PaymentMethod.cash);
      await notifier.commit();

      final sale = useCase.sales.single;
      expect(sale.total, 0);
      expect(sale.paymentMethod, PaymentMethod.cash);
      expect(sale.items.single.prepaidQuantity, 3);
    });

    test('with the flag off no units are applied', () async {
      final container = containerWith(flag: false);
      final notifier = await sell(container);

      expect(container.read(saleDraftProvider).total, 19500);
      expect(container.read(saleDraftProvider).unitsInFavor, isEmpty);
      notifier.setPaymentMethod(PaymentMethod.cash);
      await notifier.commit();
      expect(useCase.sales.single.items.single.prepaidQuantity, 0);
    });
  });
}
