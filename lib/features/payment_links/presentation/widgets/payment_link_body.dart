import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/payment_links/domain/models/payment_link.dart';
import 'package:app/features/payment_links/domain/payment_link_charge.dart';

/// What the QR screen shows for each [PaymentLinkChargeState] (S6): the
/// link being created, why it failed, the QR waiting for the customer, an
/// expired or cancelled link, or the payment received.
class PaymentLinkBody extends StatelessWidget {
  const PaymentLinkBody({
    super.key,
    required this.state,
    required this.customerName,
    required this.onRetry,
    required this.onCopy,
    required this.onCancel,
    required this.onClose,
  });

  final PaymentLinkChargeState state;
  final String customerName;

  /// Creates the link again after a failure.
  final VoidCallback onRetry;

  /// Copies the checkout link it receives.
  final ValueChanged<String> onCopy;

  /// Asks to cancel the link on the server.
  final VoidCallback onCancel;

  /// Leaves the screen; also "Listo" once paid.
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
    child: switch (state) {
      PaymentLinkCreating() => const _Creating(),
      PaymentLinkCreationFailed(:final failure) => _Message(
        icon: Icons.error_outline_rounded,
        color: MarilinColors.destructive,
        title: 'No se generó el link',
        detail: failure.message,
        actions: [
          FilledButton(
            onPressed: onRetry,
            style: _primaryStyle,
            child: const Text('Reintentar'),
          ),
          TextButton(onPressed: onClose, child: const Text('Cerrar')),
        ],
      ),
      PaymentLinkOpen(:final link)
          when link.status == PaymentLinkStatus.pending =>
        _Pending(
          open: state as PaymentLinkOpen,
          customerName: customerName,
          onCopy: () => onCopy(link.initPoint),
          onCancel: onCancel,
          onClose: onClose,
        ),
      PaymentLinkOpen(:final link) => _Message(
        icon: link.status == PaymentLinkStatus.cancelled
            ? Icons.link_off_rounded
            : Icons.timer_off_outlined,
        color: MarilinColors.textMuted,
        title: link.status == PaymentLinkStatus.cancelled
            ? 'Link anulado'
            : 'El link venció',
        detail: 'Si el cliente igual lo paga, el pago se registra solo.',
        actions: [
          FilledButton(
            onPressed: onClose,
            style: _primaryStyle,
            child: const Text('Cerrar'),
          ),
        ],
      ),
      PaymentLinkPaid(:final payment) => _Message(
        icon: Icons.check_circle_rounded,
        color: MarilinColors.success,
        title: 'Pago recibido',
        amount: payment.amount,
        detail: payment.needsReview
            ? 'La oficina va a revisar este pago'
            : 'Quedó registrado como transferencia.',
        actions: [
          FilledButton(
            onPressed: onClose,
            style: _primaryStyle,
            child: const Text('Listo'),
          ),
        ],
      ),
    },
  );

  static final _primaryStyle = FilledButton.styleFrom(
    minimumSize: const Size.fromHeight(56),
    backgroundColor: MarilinColors.brandBlue,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
  );
}

class _Creating extends StatelessWidget {
  const _Creating();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 120),
    child: Column(
      children: [
        const CircularProgressIndicator(),
        const SizedBox(height: 16),
        Text('Generando link…', style: context.marilin.subtitle),
      ],
    ),
  );
}

/// The QR of a link waiting for the customer.
class _Pending extends StatelessWidget {
  const _Pending({
    required this.open,
    required this.customerName,
    required this.onCopy,
    required this.onCancel,
    required this.onClose,
  });

  final PaymentLinkOpen open;
  final String customerName;
  final VoidCallback onCopy;
  final VoidCallback onCancel;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final problem = open.problem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          customerName,
          textAlign: TextAlign.center,
          style: tokens.subtitle.copyWith(fontSize: 15),
        ),
        const SizedBox(height: 4),
        Text(
          formatMoney(open.link.amount),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.w900,
            color: tokens.ink,
          ),
        ),
        const SizedBox(height: 16),
        Center(
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              // The QR needs a white background to scan, in the dark theme
              // too.
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: tokens.border),
            ),
            child: QrImageView(
              data: open.link.initPoint,
              size: 240,
              backgroundColor: Colors.white,
            ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 10),
            Text(
              'Esperando el pago…',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: tokens.ink,
              ),
            ),
          ],
        ),
        if (problem != null) ...[
          const SizedBox(height: 12),
          Text(
            problem.message,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: tokens.vivid(MarilinColors.destructive),
            ),
          ),
        ],
        const SizedBox(height: 20),
        OutlinedButton.icon(
          onPressed: onCopy,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(52),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          icon: const Icon(Icons.copy_rounded),
          label: const Text('Copiar link'),
        ),
        const SizedBox(height: 10),
        FilledButton(
          onPressed: onClose,
          style: PaymentLinkBody._primaryStyle,
          child: const Text('Cerrar'),
        ),
        const SizedBox(height: 8),
        Text(
          'Si cerrás, el link sigue vigente y el pago aparece cuando el '
          'cliente lo pague.',
          textAlign: TextAlign.center,
          style: tokens.subtitle,
        ),
        const SizedBox(height: 8),
        Center(
          child: TextButton(
            onPressed: open.cancelling ? null : onCancel,
            style: TextButton.styleFrom(
              foregroundColor: tokens.vivid(MarilinColors.destructive),
            ),
            child: const Text('Anular link'),
          ),
        ),
      ],
    );
  }
}

/// An outcome: an icon, a title, an optional amount, a detail and its
/// buttons.
class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.color,
    required this.title,
    required this.detail,
    required this.actions,
    this.amount,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String detail;
  final List<Widget> actions;
  final int? amount;

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final amount = this.amount;
    return Padding(
      padding: const EdgeInsets.only(top: 48),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Icon(icon, size: 72, color: tokens.vivid(color)),
          const SizedBox(height: 16),
          Text(title, textAlign: TextAlign.center, style: tokens.titleLarge),
          if (amount != null) ...[
            const SizedBox(height: 8),
            Text(
              formatMoney(amount),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 34,
                fontWeight: FontWeight.w900,
                color: tokens.ink,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: tokens.subtitle.copyWith(fontSize: 14),
          ),
          const SizedBox(height: 28),
          for (final (index, action) in actions.indexed) ...[
            if (index > 0) const SizedBox(height: 8),
            action,
          ],
        ],
      ),
    );
  }
}
