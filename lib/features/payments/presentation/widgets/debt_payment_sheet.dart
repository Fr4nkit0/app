import 'package:app/core/utils/money_formatter.dart';
import 'package:flutter/material.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/payments/domain/models/payment_split.dart';
import 'package:app/features/payments/domain/transfer_date.dart';
import 'package:app/features/payments/presentation/widgets/amount_field.dart';
import 'package:app/features/payments/presentation/widgets/transfer_date_field.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/presentation/widgets/payment_method_icon.dart';

/// A [PaymentSplit] whose transfer part is charged with a Mercado Pago QR
/// instead of being recorded by hand (S2): only its [cash] part is
/// registered at once; the [transfer] goes into the payment link. It
/// carries no transfer date: Mercado Pago reports it.
class QrPaymentSplit extends PaymentSplit {
  const QrPaymentSplit({super.cash, required super.transfer});

  @override
  String toString() => 'QrPaymentSplit(cash: $cash, transfer: $transfer)';
}

/// Bottom sheet to pay an existing debt; pops the chosen [PaymentSplit].
///
/// Opened by `registerDebtPayment` with [showModalBottomSheet].
///
/// With [transferDateEnabled] (S1, #15) a transfer or mixed payment also
/// shows "Fecha de la transferencia", set to [today]; the split carries it
/// only when it has a transfer part.
///
/// With [mercadoPagoAvailable] (S2, S3) Transferencia and Mixto also offer
/// "Cobrar con QR de Mercado Pago", which pops a [QrPaymentSplit]: the
/// typed transfer (the whole debt when empty) or, in Mixto, the typed
/// transfer part, which must be above 0 with cash + transfer within the
/// debt. The manual buttons stay as they are.
class DebtPaymentSheet extends StatefulWidget {
  final int totalDebt;
  final bool transferDateEnabled;

  /// Whether a transfer can be charged with a Mercado Pago QR: the flag is
  /// on and the device is online.
  final bool mercadoPagoAvailable;

  /// The day the payment is registered; now when not given.
  final DateTime? today;

  const DebtPaymentSheet({
    super.key,
    required this.totalDebt,
    this.transferDateEnabled = false,
    this.mercadoPagoAvailable = false,
    this.today,
  });

  @override
  State<DebtPaymentSheet> createState() => _DebtPaymentSheetState();
}

class _DebtPaymentSheetState extends State<DebtPaymentSheet> {
  PaymentMethod? _selectedMethod;
  final _cashController = TextEditingController();
  final _transferController = TextEditingController();
  late final DateTime _today = widget.today ?? DateTime.now();
  late DateTime _transferDate = TransferDate.dayOf(_today);

  bool get _asksTransferDate =>
      widget.transferDateEnabled &&
      (_selectedMethod == PaymentMethod.transfer ||
          _selectedMethod == PaymentMethod.mixed);

  /// [split] with the day of its transfer part, when the sheet asks for it
  /// and there is a transfer part.
  PaymentSplit _dated(PaymentSplit split) =>
      _asksTransferDate && split.transfer > 0
      ? PaymentSplit(
          cash: split.cash,
          transfer: split.transfer,
          transferDate: _transferDate,
        )
      : split;

  bool get _canConfirm {
    if (_selectedMethod == null) return false;
    final cash = AmountField.parseAmount(_cashController.text) ?? 0;
    final transfer = AmountField.parseAmount(_transferController.text) ?? 0;
    switch (_selectedMethod) {
      case PaymentMethod.cash:
        return cash > 0 && cash <= widget.totalDebt;
      case PaymentMethod.transfer:
        return transfer > 0 && transfer <= widget.totalDebt;
      case PaymentMethod.mixed:
        return (cash > 0 || transfer > 0) &&
            (cash + transfer) <= widget.totalDebt;
      default:
        return false;
    }
  }

  /// What the QR would charge; null when it cannot be offered or the
  /// amounts do not allow it.
  QrPaymentSplit? get _qrSplit {
    if (!widget.mercadoPagoAvailable) return null;
    final cash = AmountField.parseAmount(_cashController.text) ?? 0;
    final transfer = AmountField.parseAmount(_transferController.text) ?? 0;
    switch (_selectedMethod) {
      case PaymentMethod.transfer:
        final amount = transfer > 0 ? transfer : widget.totalDebt;
        return amount > 0 && amount <= widget.totalDebt
            ? QrPaymentSplit(transfer: amount)
            : null;
      case PaymentMethod.mixed:
        return transfer > 0 && cash + transfer <= widget.totalDebt
            ? QrPaymentSplit(cash: cash, transfer: transfer)
            : null;
      default:
        return null;
    }
  }

  bool get _offersQr =>
      widget.mercadoPagoAvailable &&
      (_selectedMethod == PaymentMethod.transfer ||
          _selectedMethod == PaymentMethod.mixed);

  bool get _canPayFull {
    switch (_selectedMethod) {
      case PaymentMethod.cash:
      case PaymentMethod.transfer:
        return true;
      case PaymentMethod.mixed:
        return _remaining == 0;
      default:
        return false;
    }
  }

  int get _remaining {
    final cash = AmountField.parseAmount(_cashController.text) ?? 0;
    final transfer = AmountField.parseAmount(_transferController.text) ?? 0;
    switch (_selectedMethod) {
      case PaymentMethod.cash:
        return widget.totalDebt - cash;
      case PaymentMethod.transfer:
        return widget.totalDebt - transfer;
      case PaymentMethod.mixed:
        return widget.totalDebt - cash - transfer;
      default:
        return widget.totalDebt;
    }
  }

  void _onCashChanged(String value) => setState(() {});
  void _onTransferChanged(String value) => setState(() {});

  void _onMethodSelected(PaymentMethod method) {
    setState(() {
      if (method != _selectedMethod) {
        _cashController.clear();
        _transferController.clear();
        _selectedMethod = method;
      }
    });
  }

  Widget _buildRemainingIndicator() {
    final isCovered = _remaining == 0;
    final isOverpaid = _remaining < 0;
    final primary = MarilinColors.brandBlue;

    if (isOverpaid) {
      return Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 8),
        child: Row(
          children: [
            const Icon(
              Icons.warning_amber_rounded,
              size: 16,
              color: MarilinColors.destructive,
            ),
            const SizedBox(width: 6),
            const Text(
              'Excede la deuda',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: MarilinColors.destructive,
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Row(
        children: [
          Icon(
            isCovered ? Icons.check_circle_outline : Icons.info_outline,
            size: 16,
            color: isCovered
                ? primary
                : context.marilin.vivid(MarilinColors.warning),
          ),
          const SizedBox(width: 6),
          Text(
            isCovered ? 'Cubierto' : 'Restante: ${formatMoney(_remaining)}',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 13,
              color: isCovered
                  ? primary
                  : context.marilin.vivid(MarilinColors.warning),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _cashController.dispose();
    _transferController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final primary = MarilinColors.brandBlue;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: context.marilin.border,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Deuda',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: context.marilin.textMuted,
              ),
            ),
            Text(
              formatMoney(widget.totalDebt),
              style: const TextStyle(
                fontSize: 32,
                fontWeight: FontWeight.w900,
                color: MarilinColors.destructive,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'Forma de pago',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w800,
                color: context.marilin.ink,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _buildPaymentOption(PaymentMethod.cash)),
                const SizedBox(width: 10),
                Expanded(child: _buildPaymentOption(PaymentMethod.transfer)),
                const SizedBox(width: 10),
                Expanded(child: _buildPaymentOption(PaymentMethod.mixed)),
              ],
            ),
            if (_selectedMethod != null) ...[
              const SizedBox(height: 16),
              if (_selectedMethod == PaymentMethod.cash)
                AmountField(
                  label: 'Efectivo',
                  controller: _cashController,
                  onChanged: _onCashChanged,
                ),
              if (_selectedMethod == PaymentMethod.transfer)
                AmountField(
                  label: 'Transferencia',
                  controller: _transferController,
                  onChanged: _onTransferChanged,
                ),
              if (_selectedMethod == PaymentMethod.mixed) ...[
                AmountField(
                  label: 'Efectivo',
                  controller: _cashController,
                  onChanged: _onCashChanged,
                ),
                const SizedBox(height: 10),
                AmountField(
                  label: 'Transferencia',
                  controller: _transferController,
                  onChanged: _onTransferChanged,
                ),
              ],
              const SizedBox(height: 4),
              _buildRemainingIndicator(),
              if (_asksTransferDate) ...[
                const SizedBox(height: 4),
                TransferDateField(
                  value: _transferDate,
                  today: _today,
                  onChanged: (day) => setState(() => _transferDate = day),
                ),
              ],
            ],
            if (_offersQr) ...[const SizedBox(height: 20), _buildQrButton()],
            const SizedBox(height: 20),
            SizedBox(
              height: 56,
              child: FilledButton(
                onPressed: _canPayFull ? _payFull : null,
                style: FilledButton.styleFrom(
                  backgroundColor: primary,
                  disabledBackgroundColor: context.marilin.border,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  'Pagar deuda completa',
                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              height: 52,
              child: OutlinedButton(
                onPressed: _canConfirm ? _confirm : null,
                style: OutlinedButton.styleFrom(
                  foregroundColor: primary,
                  side: BorderSide(
                    color: _canConfirm ? primary : context.marilin.border,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  'Registrar monto ingresado',
                  style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Center(
              child: TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(
                  'Cancelar',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    color: context.marilin.textMuted,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQrButton() {
    final split = _qrSplit;
    final primary = MarilinColors.brandBlue;
    return SizedBox(
      height: 56,
      child: OutlinedButton(
        onPressed: split == null
            ? null
            : () => Navigator.of(context).pop(split),
        style: OutlinedButton.styleFrom(
          foregroundColor: primary,
          side: BorderSide(
            color: split == null ? context.marilin.border : primary,
            width: 2,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        child: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.qr_code_2_rounded),
            SizedBox(width: 8),
            Flexible(
              child: Text(
                'Cobrar con QR de Mercado Pago',
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentOption(PaymentMethod method) {
    final label = method.label;
    final isSelected = _selectedMethod == method;
    final primary = MarilinColors.brandBlue;
    final foreground = isSelected ? Colors.white : primary;
    final radius = BorderRadius.circular(14);

    return Material(
      key: ValueKey('method-card-$label'),
      color: isSelected ? primary : context.marilin.fill,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: isSelected ? primary : context.marilin.border,
          width: isSelected ? 2 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: radius,
        onTap: () => _onMethodSelected(method),
        child: SizedBox(
          height: 64,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(paymentMethodIcon(method), size: 22, color: foreground),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _payFull() {
    final split = switch (_selectedMethod) {
      PaymentMethod.cash => PaymentSplit(cash: widget.totalDebt),
      PaymentMethod.transfer => PaymentSplit(transfer: widget.totalDebt),
      _ => null,
    };
    if (split == null) return _confirm();
    Navigator.of(context).pop(_dated(split));
  }

  void _confirm() {
    final cash = AmountField.parseAmount(_cashController.text) ?? 0;
    final transfer = AmountField.parseAmount(_transferController.text) ?? 0;

    Navigator.of(context).pop(
      _dated(switch (_selectedMethod) {
        PaymentMethod.cash => PaymentSplit(cash: cash),
        PaymentMethod.transfer => PaymentSplit(transfer: transfer),
        _ => PaymentSplit(cash: cash, transfer: transfer),
      }),
    );
  }
}
