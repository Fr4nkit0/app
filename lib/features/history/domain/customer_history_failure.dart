import 'package:app/core/presentation/failure_message.dart';

/// Why the server history of a customer could not be downloaded (S3); each
/// one carries the driver-facing copy.
sealed class CustomerHistoryFailure implements Exception {
  const CustomerHistoryFailure();

  String get message;

  @override
  String toString() => '$runtimeType($message)';
}

/// The server could not be reached: no signal or a timeout.
final class CustomerHistoryOffline extends CustomerHistoryFailure {
  const CustomerHistoryOffline();

  @override
  String get message => offlineHistoryMessage;
}

const offlineHistoryMessage =
    'Sin conexión: se muestra lo guardado en el teléfono';

/// The customer is not the driver's (404).
final class CustomerHistoryNotFound extends CustomerHistoryFailure {
  const CustomerHistoryNotFound();

  @override
  String get message =>
      'Este cliente no está en tus rutas: no se puede descargar su historial.';
}

/// The session may not read it (401, 403).
final class CustomerHistoryForbidden extends CustomerHistoryFailure {
  const CustomerHistoryForbidden();

  @override
  String get message =>
      'No tenés permiso para ver el historial de este '
      'cliente.';
}

/// The server refused the request (422).
final class CustomerHistoryRejected extends CustomerHistoryFailure {
  const CustomerHistoryRejected();

  @override
  String get message => 'El servidor no aceptó el pedido del historial.';
}

/// Any other answer: a server error or a response the app cannot read.
final class CustomerHistoryUnavailable extends CustomerHistoryFailure {
  const CustomerHistoryUnavailable();

  @override
  String get message => unavailableHistoryMessage;
}

const unavailableHistoryMessage = 'No pudimos descargar el historial.';

/// The driver-facing text of a failed history download.
String customerHistoryFailureMessage(Object error) => switch (error) {
  CustomerHistoryFailure(:final message) => message,
  _ => failureMessage(error, fallback: unavailableHistoryMessage),
};
