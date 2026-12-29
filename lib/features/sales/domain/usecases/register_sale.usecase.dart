import 'package:uuid/uuid.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/usecases/transaction_runner.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/domain/models/sale_debt_allocation.dart';
import 'package:app/features/payments/domain/transfer_date.dart';
import 'package:app/features/sales/data/repositories/sale.repository.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/visits/domain/usecases/reopen_visit_outcome.usecase.dart';

class RegisterSaleUseCase {
  const RegisterSaleUseCase({
    required SaleRepository saleRepo,
    required PaymentRepository paymentRepo,
    required InventoryRepository inventoryRepo,
    required TransactionRunner transaction,
    ReopenVisitOutcome? reopenVisit,
  }) : _saleRepo = saleRepo,
       _paymentRepo = paymentRepo,
       _inventoryRepo = inventoryRepo,
       _transaction = transaction,
       _reopenVisit = reopenVisit;

  final SaleRepository _saleRepo;
  final PaymentRepository _paymentRepo;
  final InventoryRepository _inventoryRepo;
  final TransactionRunner _transaction;

  /// Turns a visit closed today as Ausente or Sin pedido into a delivered
  /// one (S3, #11); null leaves the visit as it is.
  final ReopenVisitOutcome? _reopenVisit;

  /// Records [sale], its settling payments and [containerMovements] (linked
  /// to the sale) in one unit of work. Throws [ValidationFailure] for a sale
  /// without items or whose total does not match its items.
  ///
  /// Without previous debt, a cash or transfer sale is settled by its
  /// [Sale.cashAmount] or [Sale.transferAmount] when it holds one and by its
  /// total otherwise, and a mixed sale by both amounts; together they must be
  /// above 0 and not above the total, and the rest stays on the customer's
  /// account (a partial payment). Throws [ValidationFailure] otherwise.
  ///
  /// A [debtAmount] above 0 means the customer also hands over that much
  /// beyond the sale in the same operation: a cash or transfer sale takes
  /// the total plus [debtAmount] by its method, and the [Sale.cashAmount]
  /// and [Sale.transferAmount] of a mixed sale are what the customer handed
  /// over and must add up to the total plus [debtAmount]; see
  /// [SaleDebtAllocation]. The sale keeps only its own part, the rest is
  /// paid by payments linked to no sale and every payment of a method shares
  /// one transaction uuid. Like the server's running account, [debtAmount]
  /// may go beyond what the customer owes: the rest leaves their balance
  /// negative, credit in their favor (S2). Throws [ValidationFailure] for a
  /// negative [debtAmount], debt with a credit or route sale, a mixed split
  /// that does not cover the sale plus the debt, or a partial cash or
  /// transfer sale.
  ///
  /// [Sale.creditApplied] is the customer's credit in favor the sale
  /// consumes first, whatever its method (S2): every rule above measures the
  /// money against [Sale.amountDue] instead of the total, and a sale whose
  /// credit covers the whole total is saved with no payment. The sale is
  /// still booked for its whole total and the payments for what was
  /// collected, so the account consumes the credit by itself. Throws
  /// [ValidationFailure] for a negative credit applied, one above the total
  /// or one above the customer's credit before the sale.
  ///
  /// [Sale.transferDate] goes to the transfer payments only, those of the
  /// sale and of the debt paid with it (S1, #15); a cash or credit sale
  /// ignores it. Throws [ValidationFailure] when it is after the sale's day
  /// or more than [TransferDate.maxDaysBefore] days before it.
  ///
  /// A sale on a stop whose visit was closed today without a sale (Ausente,
  /// Sin pedido) first turns that visit into a delivered one, in the same
  /// unit of work and queued before the sale ([ReopenVisitOutcome]).
  Future<void> execute(
    Sale sale, {
    Payment? payment,
    List<ContainerMovement>? containerMovements,
    int debtAmount = 0,
  }) async {
    if (sale.items.isEmpty) {
      throw const ValidationFailure('La venta no tiene productos.');
    }
    // The server rejects prepaid units outside 0..quantity (S4).
    if (sale.items.any(
      (i) => i.prepaidQuantity < 0 || i.prepaidQuantity > i.quantity,
    )) {
      throw const ValidationFailure(
        'Las unidades a favor superan la cantidad de la línea.',
      );
    }
    final itemsTotal = sale.items.fold<int>(0, (sum, i) => sum + i.subtotal);
    // The server rejects such a sale; it would stay stuck in the outbox.
    if (sale.total != itemsTotal) {
      throw const ValidationFailure(
        'El total de la venta no coincide con sus productos.',
      );
    }
    if (debtAmount < 0) {
      throw const ValidationFailure('La deuda a cobrar no puede ser negativa.');
    }
    _checkTransferDate(sale);
    await _checkCreditApplied(sale);
    if (debtAmount == 0) _checkCollected(sale);
    final (saved, operationPayments) = debtAmount == 0
        ? (sale, settlingPayments(sale))
        : _withDebt(sale, debtAmount);

    await _transaction(() async {
      // The visit edit goes first, so it is pushed before the sale.
      await _reopenVisit?.call(sale.visitId);
      await _saleRepo.saveSale(saved);

      final payments = [?payment, ...operationPayments];
      if (payments.isNotEmpty) {
        await _paymentRepo.recordPayments(payments);
      }
      if (containerMovements != null) {
        for (final movement in containerMovements) {
          await _inventoryRepo.recordContainerMovement(
            movement.withSale(sale.id),
          );
        }
      }
    });
  }

  /// A transfer sale's day of the transfer is within the rules of
  /// [TransferDate.problem]; any other sale carries none to its payments.
  static void _checkTransferDate(Sale sale) {
    final day = sale.settlement.transferDate;
    if (day == null) return;
    final problem = TransferDate.problem(day, paidAt: sale.date);
    if (problem != null) throw ValidationFailure(problem);
  }

  /// The credit applied goes from 0 to the sale total and never beyond the
  /// customer's credit before the sale (their balance below 0). Throws
  /// [ValidationFailure] otherwise.
  Future<void> _checkCreditApplied(Sale sale) async {
    final applied = sale.creditApplied;
    if (applied == 0) return;
    if (applied < 0) {
      throw const ValidationFailure(
        'El saldo a favor aplicado no puede ser negativo.',
      );
    }
    if (applied > sale.total) {
      throw const ValidationFailure(
        'El saldo a favor aplicado supera el total de la venta.',
      );
    }
    final balance = await _paymentRepo
        .watchCustomerBalance(sale.customer.id)
        .first;
    final credit = balance < 0 ? -balance : 0;
    if (applied > credit) {
      throw const ValidationFailure(
        'El cliente no tiene saldo a favor suficiente.',
      );
    }
  }

  /// Without previous debt, a sale paid on the spot collects more than 0 and
  /// at most its [Sale.amountDue]; what it leaves unpaid stays on the
  /// customer's account (a partial payment). A sale whose credit applied
  /// covers its total collects nothing. Throws [ValidationFailure]
  /// otherwise.
  static void _checkCollected(Sale sale) {
    if (!_paidOnTheSpot(sale.paymentMethod)) return;
    final collected = sale.settlement;
    if (collected.cash < 0 || collected.transfer < 0) {
      throw const ValidationFailure('Ingresá montos mayores o iguales a 0.');
    }
    if (collected.total <= 0 && sale.amountDue > 0) {
      throw const ValidationFailure('Ingresá un monto cobrado mayor a \$0.');
    }
    if (collected.total > sale.amountDue) {
      throw const ValidationFailure(
        'Lo cobrado no puede superar el total de la venta.',
      );
    }
  }

  static bool _paidOnTheSpot(PaymentMethod method) => switch (method) {
    PaymentMethod.cash || PaymentMethod.transfer || PaymentMethod.mixed => true,
    PaymentMethod.credit || PaymentMethod.route => false,
  };

  /// [sale] with only its own part of the money, and the payments of the
  /// sale and of [debtAmount] of previous debt. Previous debt is only
  /// collected with a sale paid in full: a partial cash or transfer sale
  /// throws [ValidationFailure].
  static (Sale, List<Payment>) _withDebt(Sale sale, int debtAmount) {
    final isPartial =
        (sale.paymentMethod == PaymentMethod.cash ||
            sale.paymentMethod == PaymentMethod.transfer) &&
        sale.settlement.total < sale.amountDue;
    if (isPartial) {
      throw const ValidationFailure(
        'Para cobrar deuda anterior, cobrá la venta completa.',
      );
    }
    final operationTotal = sale.amountDue + debtAmount;
    final received = switch (sale.paymentMethod) {
      PaymentMethod.cash => PaymentSplit(cash: operationTotal),
      PaymentMethod.transfer => PaymentSplit(
        transfer: operationTotal,
        transferDate: sale.transferDate,
      ),
      PaymentMethod.mixed => sale.settlement,
      PaymentMethod.credit ||
      PaymentMethod.route => throw const ValidationFailure(
        'Solo se puede cobrar deuda en una venta pagada en el momento.',
      ),
    };
    final allocation = SaleDebtAllocation.of(
      received,
      saleTotal: sale.amountDue,
      debtAmount: debtAmount,
    );
    final payments = allocation.toPayments(
      customerId: sale.customer.id,
      at: sale.date,
      saleId: sale.id,
      saleIdFor: (i) => _salePaymentId(sale.id, i),
      debtIdFor: (i) =>
          _uuid.v5(Namespace.url.value, 'sale-debt-payment/${sale.id}/$i'),
      transactionUuidFor: (type) => _uuid.v5(
        Namespace.url.value,
        'sale-transaction/${sale.id}/${type.dbValue}',
      ),
      visitId: sale.visitId,
    );
    final saved = sale.paymentMethod == PaymentMethod.mixed
        ? Sale(
            id: sale.id,
            customer: sale.customer,
            items: sale.items,
            total: sale.total,
            paymentMethod: sale.paymentMethod,
            date: sale.date,
            cashAmount: allocation.sale.cash,
            transferAmount: allocation.sale.transfer,
            visitId: sale.visitId,
            creditApplied: sale.creditApplied,
            isCancelled: sale.isCancelled,
            transferDate: sale.transferDate,
          )
        : sale;
    // One collection: the sale and debt parts, of every method, share one
    // operation id so the records list them as one cobro (field-test-8 S7).
    final operationId = _saleOperationId(sale.id);
    return (
      saved,
      [
        for (final payment in [...payments.sale, ...payments.debt])
          payment.withOperationId(operationId),
      ],
    );
  }

  /// The payments that settle [sale] on the spot, linked to it: the server
  /// books every sale on the customer's account, so a sale not sold on
  /// credit needs its payments to leave the balance where it was.
  static List<Payment> settlingPayments(Sale sale) =>
      sale.settlement.toPayments(
        customerId: sale.customer.id,
        at: sale.date,
        idFor: (i) => _salePaymentId(sale.id, i),
        visitId: sale.visitId,
        saleId: sale.id,
      );

  static const _uuid = Uuid();

  /// Deterministic ids (uuid v5 in the URL namespace) keep a retried
  /// operation idempotent: `sale-payment/<saleId>/<i>` for the payments
  /// that settle a sale, `sale-debt-payment/<saleId>/<i>` for the debt paid
  /// with it and `sale-transaction/<saleId>/<method>` for the transaction
  /// uuid each payment method of that operation shares;
  /// `sale-operation/<saleId>` for the operation id every payment of a sale
  /// paid with debt shares, stored on the device only (field-test-8 S7).
  static String _salePaymentId(String saleId, int index) =>
      _uuid.v5(Namespace.url.value, 'sale-payment/$saleId/$index');

  static String _saleOperationId(String saleId) =>
      _uuid.v5(Namespace.url.value, 'sale-operation/$saleId');
}
