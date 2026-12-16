import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/screen_header.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/payment_links/domain/payment_link_charge.dart';
import 'package:app/features/payment_links/presentation/providers/payment_link_providers.dart';
import 'package:app/features/payment_links/presentation/widgets/payment_link_body.dart';

/// Charges [request] with a Mercado Pago QR (S6): creates the link, shows
/// it while it waits for the customer, follows it until it is paid and
/// stores the transfer (S7). Leaving keeps the link alive on the server;
/// "Anular link" cancels it.
///
/// Opened with [PaymentLinkScreen.open]; the route pops `true` only when
/// the link was paid.
class PaymentLinkScreen extends ConsumerStatefulWidget {
  const PaymentLinkScreen({
    super.key,
    required this.request,
    required this.customerName,
  });

  final PaymentLinkRequest request;

  /// Shown above the QR, so the driver checks who pays.
  final String customerName;

  /// Pushes the screen for [request]; resolves to whether it was paid.
  static Future<bool> open(
    BuildContext context, {
    required PaymentLinkRequest request,
    required String customerName,
  }) async =>
      await Navigator.of(
        context,
      ).push<bool>(route(request: request, customerName: customerName)) ??
      false;

  /// The route of the screen for [request], for a caller that pushes it on
  /// a navigator it kept (its own context may be gone by then); it pops
  /// `true` when the link was paid.
  static Route<bool> route({
    required PaymentLinkRequest request,
    required String customerName,
  }) => MaterialPageRoute<bool>(
    builder: (_) =>
        PaymentLinkScreen(request: request, customerName: customerName),
  );

  @override
  ConsumerState<PaymentLinkScreen> createState() => _PaymentLinkScreenState();
}

class _PaymentLinkScreenState extends ConsumerState<PaymentLinkScreen> {
  late final PaymentLinkCharge _charge = ref.read(
    paymentLinkChargeFactoryProvider,
  )(widget.request);

  @override
  void initState() {
    super.initState();
    _charge.start();
  }

  @override
  void dispose() {
    _charge.dispose();
    super.dispose();
  }

  bool get _paid => _charge.state.value is PaymentLinkPaid;

  void _close() => Navigator.of(context).pop(_paid);

  Future<void> _copy(String link) async {
    await Clipboard.setData(ClipboardData(text: link));
    if (!mounted) return;
    TopToast.show(
      context,
      message: 'Link copiado',
      icon: Icons.check_circle_rounded,
      color: MarilinColors.success,
    );
  }

  Future<void> _cancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Anular el link?'),
        content: const Text(
          'El cliente ya no va a poder pagar con este QR. La transferencia '
          'la podés anotar a mano.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Volver'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: MarilinColors.destructive,
            ),
            child: const Text('Anular'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _charge.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: Scaffold(
        backgroundColor: tokens.scaffoldMuted,
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScreenHeader(
                title: 'Cobro con Mercado Pago',
                onBackPressed: _close,
              ),
              Expanded(
                child: ValueListenableBuilder<PaymentLinkChargeState>(
                  valueListenable: _charge.state,
                  builder: (context, state, _) => PaymentLinkBody(
                    state: state,
                    customerName: widget.customerName,
                    onRetry: _charge.start,
                    onCopy: _copy,
                    onCancel: _cancel,
                    onClose: _close,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
