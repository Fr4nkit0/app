import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/feature_flags_provider.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/rentals/domain/models/rental_delivery.dart';
import 'package:app/features/rentals/domain/models/units_in_favor.dart';
import 'package:app/features/rentals/domain/usecases/register_rental_delivery.usecase.dart';
import 'package:app/features/rentals/presentation/providers/rental_delivery_providers.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';
import 'package:app/features/sales/presentation/providers/register_sale_usecase_provider.dart';
import 'package:app/features/sales/presentation/providers/sale_draft_provider.dart';
import '../../../../support/customer_balances.dart';

class _RecordingRegisterSale implements RegisterSaleUseCase {
  final calls = <({Sale sale, int debtAmount})>[];

  @override
  Future<void> execute(
    Sale sale, {
    Payment? payment,
    List<ContainerMovement>? containerMovements,
    int debtAmount = 0,
  }) async {
    calls.add((sale: sale, debtAmount: debtAmount));
  }
}

class _RecordingRegisterDelivery implements RegisterRentalDeliveryUseCase {
  final deliveries = <RentalDelivery>[];

  @override
  Future<void> execute(
    RentalDelivery delivery, {
    List<ContainerMovement>? containerMovements,
  }) async {
    deliveries.add(delivery);
  }
}

/// The transfer part of a sale charged with a Mercado Pago QR (S2, S4,
/// S10): the sale is saved with that part as debt, never as a transfer
/// payment. A sale of 6500.
void main() {
  const jug = Product(
    id: 'p1',
    name: 'Bidón 20L',
    unitLabel: 'bidón',
    price: 6500,
  );
  Customer customer({int debt = 0}) => Customer(
    id: 'c-1',
    name: 'Kiosco Norte',
    addresses: const [],
    preferences: const [],
    debtAmount: debt,
  );

  late ProviderContainer container;
  late _RecordingRegisterSale useCase;

  void start({int debt = 0, bool transferDates = false}) {
    useCase = _RecordingRegisterSale();
    container = ProviderContainer(
      overrides: [
        unloadedUnitsInFavor,
        registerSaleUseCaseProvider.overrideWithValue(useCase),
        unloadedCustomerBalances,
        transferDateEnabledProvider.overrideWithValue(transferDates),
      ],
    );
    addTearDown(container.dispose);
    container.read(saleDraftProvider.notifier)
      ..selectCustomer(customer(debt: debt))
      ..setQuantity(const SaleItem(product: jug, quantity: 0), 1);
  }

  SaleDraft notifier() => container.read(saleDraftProvider.notifier);
  SaleDraftState state() => container.read(saleDraftProvider);

  group('the choice', () {
    setUp(start);

    test('is off by default', () {
      notifier().setPaymentMethod(PaymentMethod.transfer);

      expect(state().chargeTransferByQr, isFalse);
      expect(state().chargesTransferByQr, isFalse);
      expect(state().qrAmount, 0);
    });

    test('is turned off when the method changes away from Transferencia or '
        'Mixto, and kept between them', () {
      notifier()
        ..setPaymentMethod(PaymentMethod.transfer)
        ..setChargeTransferByQr(true)
        ..setPaymentMethod(PaymentMethod.mixed);
      expect(state().chargeTransferByQr, isTrue);

      notifier().setPaymentMethod(PaymentMethod.transfer);
      expect(state().chargeTransferByQr, isTrue);

      for (final method in [PaymentMethod.cash, PaymentMethod.credit]) {
        notifier()
          ..setPaymentMethod(PaymentMethod.transfer)
          ..setChargeTransferByQr(true)
          ..setPaymentMethod(method);
        expect(state().chargeTransferByQr, isFalse, reason: method.name);
      }
    });

    test('cannot be turned on for cash or Fiado', () {
      for (final method in [PaymentMethod.cash, PaymentMethod.credit]) {
        notifier()
          ..setPaymentMethod(method)
          ..setChargeTransferByQr(true);
        expect(state().chargeTransferByQr, isFalse, reason: method.name);
      }
    });

    test('a transfer charges the whole amount due by QR, whatever was '
        'typed, with nothing collected beyond it', () {
      notifier()
        ..setPaymentMethod(PaymentMethod.transfer)
        ..setCollectedAmount(9000)
        ..setChargeTransferByQr(true);

      expect(state().qrAmount, 6500);
      expect(state().extraReceived, 0);
      expect(state().canConfirm, isTrue);
    });

    test('a mixed payment charges the amount due minus the cash by QR', () {
      notifier()
        ..setPaymentMethod(PaymentMethod.mixed)
        ..setMixedAmounts(cash: 2000, transfer: 9000)
        ..setChargeTransferByQr(true);

      expect(state().qrAmount, 4500);
      expect(state().extraReceived, 0);
      expect(state().canConfirm, isTrue);
    });

    test('a mixed payment with nothing typed charges it all by QR', () {
      notifier()
        ..setPaymentMethod(PaymentMethod.mixed)
        ..setChargeTransferByQr(true);

      expect(state().qrAmount, 6500);
      expect(state().canConfirm, isTrue);
    });

    test('cash covering the whole amount due leaves nothing for the QR and '
        'cannot confirm', () async {
      notifier()
        ..setPaymentMethod(PaymentMethod.mixed)
        ..setMixedAmounts(cash: 6500, transfer: 0)
        ..setChargeTransferByQr(true);

      expect(state().qrAmount, 0);
      expect(state().isValidPayment, isFalse);
      expect(state().canConfirm, isFalse);

      expect(await notifier().commit(), isNull);
      expect(useCase.calls, isEmpty);
    });
  });

  group('commit with the QR', () {
    test(
      'Transferencia: a Fiado sale with no payment; returns its id',
      () async {
        start(transferDates: true);
        notifier()
          ..setPaymentMethod(PaymentMethod.transfer)
          ..setCollectedAmount(6000)
          ..setChargeTransferByQr(true);

        final id = await notifier().commit();

        final call = useCase.calls.single;
        expect(id, call.sale.id);
        expect(call.sale.paymentMethod, PaymentMethod.credit);
        expect(call.sale.cashAmount, isNull);
        expect(call.sale.transferAmount, isNull);
        expect(call.sale.transferDate, isNull);
        expect(call.sale.total, 6500);
        expect(call.debtAmount, 0);
        expect(state().customer, isNull, reason: 'the draft starts over');
      },
    );

    test('Mixto with cash: a partial cash sale with the cash part', () async {
      start(transferDates: true);
      notifier()
        ..setPaymentMethod(PaymentMethod.mixed)
        ..setMixedAmounts(cash: 2000, transfer: 4500)
        ..setChargeTransferByQr(true);

      final id = await notifier().commit();

      final call = useCase.calls.single;
      expect(id, call.sale.id);
      expect(call.sale.paymentMethod, PaymentMethod.cash);
      expect(call.sale.cashAmount, 2000);
      expect(call.sale.transferAmount, isNull);
      expect(call.sale.transferDate, isNull);
      expect(call.sale.settlement.cash, 2000);
      expect(call.sale.settlement.transfer, 0);
      expect(call.debtAmount, 0);
    });

    test('Mixto without cash: a Fiado sale', () async {
      start();
      notifier()
        ..setPaymentMethod(PaymentMethod.mixed)
        ..setMixedAmounts(cash: 0, transfer: 6500)
        ..setChargeTransferByQr(true);

      await notifier().commit();

      final sale = useCase.calls.single.sale;
      expect(sale.paymentMethod, PaymentMethod.credit);
      expect(sale.cashAmount, isNull);
      expect(sale.transferAmount, isNull);
    });

    test('the credit in the customer\'s favor is applied first', () async {
      start(debt: -1000);
      notifier()
        ..setPaymentMethod(PaymentMethod.transfer)
        ..setChargeTransferByQr(true);

      expect(state().qrAmount, 5500);
      await notifier().commit();

      final sale = useCase.calls.single.sale;
      expect(sale.paymentMethod, PaymentMethod.credit);
      expect(sale.creditApplied, 1000);
    });
  });

  group('commit without the QR is as before and returns the sale id', () {
    test('a partial transfer sale', () async {
      start(transferDates: true);
      notifier()
        ..setPaymentMethod(PaymentMethod.transfer)
        ..setCollectedAmount(6000);

      final id = await notifier().commit();

      final call = useCase.calls.single;
      expect(id, call.sale.id);
      expect(call.sale.paymentMethod, PaymentMethod.transfer);
      expect(call.sale.transferAmount, 6000);
      expect(call.sale.cashAmount, isNull);
      expect(call.sale.transferDate, isNotNull);
      expect(call.debtAmount, 0);
    });

    test('a mixed sale', () async {
      start(transferDates: true);
      notifier()
        ..setPaymentMethod(PaymentMethod.mixed)
        ..setMixedAmounts(cash: 2000, transfer: 4500);

      final id = await notifier().commit();

      final call = useCase.calls.single;
      expect(id, call.sale.id);
      expect(call.sale.paymentMethod, PaymentMethod.mixed);
      expect((call.sale.cashAmount, call.sale.transferAmount), (2000, 4500));
      expect(call.sale.transferDate, isNotNull);
      expect(call.debtAmount, 0);
    });

    test(
      'a draft that cannot confirm saves nothing and returns null',
      () async {
        start();
        expect(await notifier().commit(), isNull);
        expect(useCase.calls, isEmpty);
      },
    );
  });

  test('a rental delivery returns no sale id', () async {
    useCase = _RecordingRegisterSale();
    final deliveries = _RecordingRegisterDelivery();
    final units = StreamController<List<UnitsInFavor>>.broadcast();
    addTearDown(units.close);
    container = ProviderContainer(
      overrides: [
        rentalDeliveriesEnabledProvider.overrideWithValue(true),
        registerSaleUseCaseProvider.overrideWithValue(useCase),
        registerRentalDeliveryUseCaseProvider.overrideWithValue(deliveries),
        unloadedCustomerBalances,
        customerUnitsInFavorProvider.overrideWith((ref, id) => units.stream),
      ],
    );
    addTearDown(container.dispose);
    container.listen(saleDraftProvider, (_, _) {});
    notifier()
      ..selectCustomer(customer())
      ..setQuantity(const SaleItem(product: jug, quantity: 0), 1);
    units.add([
      const UnitsInFavor(productId: 'p1', productName: 'Bidón 20L', units: 3),
    ]);
    await pumpEventQueue();

    expect(await notifier().commit(), isNull);
    expect(deliveries.deliveries, hasLength(1));
    expect(useCase.calls, isEmpty);
  });
}
