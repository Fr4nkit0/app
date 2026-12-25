/// Why the weekly folders could not be downloaded (S6); each one carries
/// the driver-facing copy. The cached snapshot is kept in every case.
sealed class FoldersFailure implements Exception {
  const FoldersFailure();

  String get message;

  @override
  String toString() => '$runtimeType($message)';
}

/// The server could not be reached: no signal or a timeout.
final class FoldersOffline extends FoldersFailure {
  const FoldersOffline();

  @override
  String get message => 'Sin conexión: se muestran las carpetas guardadas.';
}

/// The session may not read them (401 after the API client's refresh, or
/// 403 for a user that is not an active driver).
final class FoldersForbidden extends FoldersFailure {
  const FoldersForbidden();

  @override
  String get message => 'No tenés permiso para ver tus carpetas.';
}

/// Any other answer: a server error or a response the app cannot read.
final class FoldersUnavailable extends FoldersFailure {
  const FoldersUnavailable();

  @override
  String get message => unavailableFoldersMessage;
}

const unavailableFoldersMessage = 'No pudimos actualizar las carpetas.';

/// The driver-facing text of a failed folders download.
String foldersFailureMessage(Object error) => switch (error) {
  FoldersFailure(:final message) => message,
  _ => unavailableFoldersMessage,
};
