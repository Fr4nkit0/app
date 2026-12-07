import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/customers/data/repositories/customer.repository.dart';

class DisableCustomerUseCase {
  final CustomerRepository _customerRepository;
  final TransactionRunner _transaction;

  DisableCustomerUseCase({
    required CustomerRepository customerRepository,
    required TransactionRunner transaction,
  }) : _customerRepository = customerRepository,
       _transaction = transaction;

  /// Throws a [ValidationFailure] when the customer cannot be disabled: a
  /// customer who still owes money stays enabled until the debt is
  /// collected (T6 S5, L8). The balance already counts what was recorded on
  /// the device, so a payment just made lowers it. A zero or credit balance
  /// does not block. Writes nothing; a missing customer is left to
  /// [execute].
  Future<void> ensureCanDisable(String customerId) async {
    final customer = await _customerRepository.getCustomerById(customerId);
    final debt = customer?.debtAmount ?? 0;
    if (debt > 0) {
      throw ValidationFailure(
        'No se puede dar de baja: tiene una deuda pendiente de '
        '${formatMoney(debt)}. Cobrala primero.',
      );
    }
  }

  /// Disables the customer and queues it in one unit of work; the push sends
  /// `enabled: false` with its `modified_at`. Throws [ValidationFailure]
  /// while the customer owes money (see [ensureCanDisable]) and
  /// [NotFoundFailure] when the customer does not exist; either way nothing
  /// is written.
  Future<void> execute(String customerId) => _transaction(() async {
    await ensureCanDisable(customerId);
    await _customerRepository.disableCustomer(customerId);
  });
}
