/// Why a payment link could not be created, read or cancelled (S8).
sealed class PaymentLinkFailure implements Exception {
  const PaymentLinkFailure();

  /// Driver-facing copy.
  String get message;

  @override
  String toString() => '$runtimeType($message)';
}

/// The server could not be reached.
final class PaymentLinkOffline extends PaymentLinkFailure {
  const PaymentLinkOffline();

  @override
  String get message => 'Sin conexión. Anotá la transferencia a mano.';
}

/// Mercado Pago links are turned off on the server.
final class PaymentLinkDisabled extends PaymentLinkFailure {
  const PaymentLinkDisabled();

  @override
  String get message =>
      'El cobro con Mercado Pago no está habilitado. Anotá la transferencia '
      'a mano.';
}

/// The server does not have the sale yet.
final class PaymentLinkSaleNotSynced extends PaymentLinkFailure {
  const PaymentLinkSaleNotSynced();

  @override
  String get message =>
      'La venta todavía no se sincronizó. Reintentá en unos segundos.';
}

/// The server refused the link; [message] is its reason.
final class PaymentLinkRejected extends PaymentLinkFailure {
  const PaymentLinkRejected([String? message])
    : message = message ?? 'El servidor rechazó el link de pago.';

  @override
  final String message;
}

/// The customer (or the sale) is not on the server yet.
final class PaymentLinkNotSynced extends PaymentLinkFailure {
  const PaymentLinkNotSynced();

  @override
  String get message =>
      'El cliente todavía no se sincronizó. Anotá la transferencia a mano.';
}

/// Any other failure: the server answered something unexpected.
final class PaymentLinkUnavailable extends PaymentLinkFailure {
  const PaymentLinkUnavailable();

  @override
  String get message =>
      'No se pudo generar el link de Mercado Pago. Reintentá o anotá la '
      'transferencia a mano.';
}
