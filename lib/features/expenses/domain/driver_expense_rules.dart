import 'package:app/core/errors/domain_failure.dart';
import 'package:app/features/expenses/domain/models/driver_expense.dart';

/// The rules of a driver expense the server also enforces (S2, #16), with
/// their driver-facing messages.
abstract final class DriverExpenseRules {
  static const minAmount = 1;
  static const maxAmount = 1000000;
  static const minNoteLength = 3;
  static const maxNoteLength = 500;
  static const minReasonLength = 3;
  static const maxReasonLength = 500;

  static const invalidAmount =
      'El monto debe ser entre \$1 y \$1.000.000, sin centavos.';
  static const noteRequired =
      'Para "Otro" escribí una nota (al menos 3 caracteres).';
  static const noteTooLong = 'La nota no puede superar los 500 caracteres.';
  static const reasonTooShort =
      'Escribí el motivo de la anulación (al menos 3 caracteres).';
  static const reasonTooLong = 'El motivo no puede superar los 500 caracteres.';
  static const disabled = 'Los gastos todavía no están habilitados.';
  static const alreadyPushed =
      'Este gasto ya se sincronizó: solo se puede anular.';
  static const notPushedYet =
      'Este gasto todavía no se sincronizó: editalo o eliminalo.';
  static const alreadyCancelled = 'Este gasto ya está anulado.';
  static const officeReadOnly =
      'Este gasto lo cargó la oficina: solo la oficina puede cambiarlo.';

  /// The trimmed note, or null when blank. Throws [ValidationFailure] for an
  /// amount outside 1..1.000.000, a note over 500 characters, or an
  /// [ExpenseCategory.other] without a note of at least 3 characters.
  static String? validate({
    required ExpenseCategory category,
    required int amount,
    String? note,
  }) {
    if (amount < minAmount || amount > maxAmount) {
      throw const ValidationFailure(invalidAmount);
    }
    final trimmed = note?.trim() ?? '';
    if (trimmed.length > maxNoteLength) {
      throw const ValidationFailure(noteTooLong);
    }
    if (category == ExpenseCategory.other && trimmed.length < minNoteLength) {
      throw const ValidationFailure(noteRequired);
    }
    return trimmed.isEmpty ? null : trimmed;
  }

  /// The trimmed cancellation reason; throws [ValidationFailure] outside
  /// 3..500 characters.
  static String validateReason(String reason) {
    final trimmed = reason.trim();
    if (trimmed.length < minReasonLength) {
      throw const ValidationFailure(reasonTooShort);
    }
    if (trimmed.length > maxReasonLength) {
      throw const ValidationFailure(reasonTooLong);
    }
    return trimmed;
  }

  /// Throws unless [expense] is the driver's own and not pushed yet.
  static void ensureEditable(DriverExpense expense) {
    if (expense.origin == ExpenseOrigin.office) {
      throw const ValidationFailure(officeReadOnly);
    }
    if (expense.status != DriverExpenseStatus.pending) {
      throw const ValidationFailure(alreadyPushed);
    }
  }

  /// Throws unless [expense] is the driver's own, pushed and not cancelled.
  static void ensureCancellable(DriverExpense expense) {
    if (expense.origin == ExpenseOrigin.office) {
      throw const ValidationFailure(officeReadOnly);
    }
    switch (expense.status) {
      case DriverExpenseStatus.pending:
        throw const ValidationFailure(notPushedYet);
      case DriverExpenseStatus.cancelled:
        throw const ValidationFailure(alreadyCancelled);
      case DriverExpenseStatus.confirmed:
        return;
    }
  }
}
