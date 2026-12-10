import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/domain/transfer_date.dart';

/// How [payment]'s method reads on a record: "Efectivo", "Transferencia",
/// "Crédito"; a transfer made on another day than it was registered adds
/// it, "Transferencia · Transferido el 02/12" (S1, #15).
String paymentDetail(Payment payment) {
  final method = switch (payment.type) {
    PaymentType.cash => 'Efectivo',
    PaymentType.transfer => 'Transferencia',
    PaymentType.credit => 'Fiado',
  };
  final transferredOn = payment.type == PaymentType.transfer
      ? TransferDate.transferredOnLabel(
          payment.transferDate,
          registeredAt: payment.createdAt,
        )
      : null;
  return transferredOn == null ? method : '$method · $transferredOn';
}

/// What a cobro card adds under its method badge: only the day of a
/// transfer made on another day than it was registered, else empty.
String paymentTransferDetail(Payment payment) =>
    payment.type == PaymentType.transfer
    ? (TransferDate.transferredOnLabel(
            payment.transferDate,
            registeredAt: payment.createdAt,
          ) ??
          '')
    : '';
