import 'package:uuid/uuid.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/balance_corrections/data/repositories/balance_correction.repository.dart';
import 'package:app/features/balance_corrections/domain/models/balance_correction.dart';

String _uuidV4() => const Uuid().v4();

/// The driver counted the real debt, container custody or units in favor
/// of a customer
/// and corrects the balance the device shows to it. Applied at once; the
/// server flags it for the admin's review.
class CorrectBalanceUseCase {
  const CorrectBalanceUseCase({
    required BalanceCorrectionRepository repo,
    required TransactionRunner transaction,
    DateTime Function() now = DateTime.now,
    String Function() newId = _uuidV4,
  }) : _repo = repo,
       _transaction = transaction,
       _now = now,
       _newId = newId;

  static const minReasonLength = 3;
  static const maxReasonLength = 500;

  static const reasonTooShort =
      'Escribí el motivo de la corrección (al menos 3 caracteres).';
  static const reasonTooLong = 'El motivo no puede superar los 500 caracteres.';
  static const invalidContainers =
      'Los envases contados deben ser un número entero mayor o igual a cero.';
  static const missingContainerType = 'Elegí el tipo de envase a corregir.';
  static const missingProduct = 'Elegí el producto.';
  static const maxUnits = 999;
  static const invalidUnits =
      'Los bidones a favor contados deben ser un número entero entre -999 y '
      '999.';

  final BalanceCorrectionRepository _repo;
  final TransactionRunner _transaction;
  final DateTime Function() _now;
  final String Function() _newId;

  /// Records that [customerId]'s [target] really is [counted] (containers:
  /// of [containerType]; units: of [productId]), moves the shown balance
  /// there and queues the correction, in one unit of work. Throws
  /// [ValidationFailure] for a reason outside 3..500 characters, a negative
  /// container count, a unit count outside -999..999, or a container or
  /// units correction without its type or product.
  Future<BalanceCorrection> execute({
    required String customerId,
    required BalanceTarget target,
    required int counted,
    required String reason,
    String? containerType,
    String? productId,
    String? visitId,
  }) async {
    final trimmed = reason.trim();
    if (trimmed.length < minReasonLength) {
      throw const ValidationFailure(reasonTooShort);
    }
    if (trimmed.length > maxReasonLength) {
      throw const ValidationFailure(reasonTooLong);
    }
    if (target == BalanceTarget.containers) {
      if (containerType == null || containerType.isEmpty) {
        throw const ValidationFailure(missingContainerType);
      }
      if (counted < 0) throw const ValidationFailure(invalidContainers);
    }
    if (target == BalanceTarget.units) {
      if (productId == null || productId.isEmpty) {
        throw const ValidationFailure(missingProduct);
      }
      if (counted.abs() > maxUnits) {
        throw const ValidationFailure(invalidUnits);
      }
    }

    return _transaction(() async {
      final seen = await _repo.shownBalance(
        customerId,
        target,
        containerType: containerType,
        productId: productId,
      );
      final correction = BalanceCorrection(
        id: _newId(),
        customerId: customerId,
        target: target,
        containerType: target == BalanceTarget.containers
            ? containerType
            : null,
        productId: target == BalanceTarget.units ? productId : null,
        counted: counted,
        seenBalance: seen,
        reason: trimmed,
        correctedAt: _now(),
        visitId: visitId,
      );
      await _repo.record(correction);
      return correction;
    });
  }
}
