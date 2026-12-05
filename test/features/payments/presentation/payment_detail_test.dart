import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/payment_detail.dart';

/// S1 (#15): how a payment's method reads on the visit, with the day of a
/// transfer made on another day.
void main() {
  final registeredAt = DateTime(2026, 12, 4, 11);

  Payment payment(PaymentType type, {DateTime? transferDate}) => Payment(
    id: 'p1',
    customerId: 'c1',
    amount: 100,
    type: type,
    createdAt: registeredAt,
    transferDate: transferDate,
  );

  test('cash and credit read as their method', () {
    expect(paymentDetail(payment(PaymentType.cash)), 'Efectivo');
    expect(paymentDetail(payment(PaymentType.credit)), 'Crédito');
  });

  test('a transfer of the same day, or without a date, reads as before', () {
    expect(paymentDetail(payment(PaymentType.transfer)), 'Transferencia');
    expect(
      paymentDetail(
        payment(PaymentType.transfer, transferDate: DateTime(2026, 12, 4)),
      ),
      'Transferencia',
    );
  });

  test('a transfer of an earlier day says when it was transferred', () {
    expect(
      paymentDetail(
        payment(PaymentType.transfer, transferDate: DateTime(2026, 12, 2)),
      ),
      'Transferencia · Transferido el 02/12',
    );
  });
}
