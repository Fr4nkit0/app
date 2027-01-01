import 'package:app/core/utils/whatsapp_link.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/core/presentation/failure_message.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:app/core/utils/address_formatter.dart';
import 'package:app/core/theme/marilin_motion.dart';
import 'package:app/core/widgets/error_state.dart';
import 'package:app/core/widgets/motion/loading_skeleton.dart';
import 'package:app/core/widgets/suggestion_chips.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/route/presentation/widgets/stop_cover_label.dart';
import 'package:app/features/route/presentation/widgets/stop_requested_label.dart';
import 'package:app/features/sales/presentation/providers/sale_draft_provider.dart';
import 'package:app/features/sales/presentation/screens/sale_step1_screen.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/presentation/providers/sale_repository_provider.dart';
import 'package:app/features/sales/presentation/providers/cancel_sale_usecase_provider.dart';
import 'package:app/features/sales/presentation/widgets/cancel_record_dialog.dart';
import 'package:app/features/visits/domain/models/visit_outcome.dart';
import 'package:app/features/visits/presentation/providers/visit_repository_provider.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/payments/presentation/payment_detail.dart';
import 'package:app/features/payments/domain/payment_operation.dart';
import 'package:app/features/payments/presentation/widgets/payment_operation_tile.dart';
import 'package:app/features/payments/presentation/register_debt_payment.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/presentation/widgets/sync_badge_container.dart';
import 'package:app/features/visits/presentation/widgets/visit_section_header.dart';
import 'package:app/features/visits/presentation/visit_outcome_display.dart';
import 'package:app/features/visits/presentation/reschedule_day_format.dart';
import 'package:app/features/visits/presentation/widgets/visit_sticky_footer.dart';
import 'package:app/features/visits/presentation/widgets/visit_mode_selector.dart';
import 'package:app/features/visits/presentation/widgets/visit_customer_card.dart';
import 'package:app/features/visits/presentation/widgets/visit_credit_banner.dart';
import 'package:app/features/visits/presentation/widgets/visit_debt_banner.dart';
import 'package:app/features/visits/presentation/widgets/visit_custody_banner.dart';
import 'package:app/features/visits/presentation/widgets/visit_outcome_banner.dart';
import 'package:app/features/visits/presentation/widgets/visit_record_tile.dart';
import 'package:app/features/visits/presentation/widgets/visit_reschedule_day_picker.dart';
import 'package:app/features/visits/presentation/widgets/visit_reschedule_time_field.dart';
import 'package:app/features/visits/presentation/providers/visit_session.dart';
import 'package:app/features/visits/presentation/providers/edit_visit_usecase_provider.dart';
import 'package:app/features/visits/presentation/widgets/visit_edit_sheet.dart';
import 'package:app/features/visits/presentation/widgets/visit_reopen_panel.dart';
import 'package:app/features/visits/domain/usecases/reopen_visit_outcome.usecase.dart';
import 'package:app/features/inventory/presentation/widgets/register_container_return_dialog.dart';
import 'package:app/features/visits/domain/models/visit_summary.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/customers/presentation/screens/edit_customer_screen.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/presentation/providers/customer_usecase_providers.dart';
import 'package:app/features/customers/presentation/widgets/disable_customer_dialog.dart';
import 'package:app/features/history/presentation/providers/previous_visit_provider.dart';
import 'package:app/features/visits/presentation/widgets/previous_visit_panel.dart';
import 'package:app/features/balance_corrections/presentation/correct_balance.dart';
import 'package:app/features/rentals/domain/models/rental_delivery.dart';
import 'package:app/features/rentals/presentation/providers/rental_delivery_providers.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/rentals/presentation/providers/rental_prepayment_providers.dart';
import 'package:app/features/visits/presentation/widgets/rental_prepayment_record_tile.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/rentals/presentation/widgets/visit_rental_section.dart';

class VisitScreen extends ConsumerStatefulWidget {
  const VisitScreen({super.key, required this.stopId});

  final String stopId;

  @override
  ConsumerState<VisitScreen> createState() => _VisitScreenState();
}

class _VisitScreenState extends ConsumerState<VisitScreen> {
  final TextEditingController _noteController = TextEditingController();

  /// The outcome a closed visit had when the driver reopened it (S3, #11);
  /// null until then. It outlives the outcome, which the first operation
  /// clears, so the operations stay available and the note keeps saying
  /// how the visit was.
  String? _reopenedFrom;

  VisitSession get _session =>
      ref.read(visitSessionProvider(widget.stopId).notifier);

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stop = ref.watch(routeStopByIdProvider(widget.stopId));

    if (stop == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Visita')),
        body: const Center(child: Text('Parada no encontrada')),
      );
    }

    // The debt comes only from the customer account: 0 until it loads and
    // for a customer without one.
    final balance =
        ref.watch(customerBalanceProvider(stop.customer.id)).value ?? 0;
    // The stop carries only part of the customer; the edit needs all of it,
    // so the edit button waits until it loads.
    final editableCustomer = ref
        .watch(customerByIdProvider(stop.customer.id))
        .value;

    final isDone = stop.status != StopStatus.pending;
    final salesAsync = ref.watch(stopSalesProvider(widget.stopId));
    final session = ref.watch(visitSessionProvider(widget.stopId));
    // Every payment of the visit, those that settled a sale too, so the
    // REGISTRO matches Historial (L14); a sale's payment is cancelled with
    // the sale, not on its own.
    final payments =
        ref.watch(visitPaymentsProvider(widget.stopId)).value ??
        const <Payment>[];
    final returns = [
      for (final movement
          in ref.watch(visitMovementsProvider(widget.stopId)).value ??
              const <ContainerMovement>[])
        if (movement.returnedQuantity > 0) movement,
    ];
    final rentalDeliveries =
        ref.watch(visitRentalDeliveriesProvider(widget.stopId)).value ??
        const <RentalDeliveryRecord>[];
    // Rental prepayments recorded on this visit (field-test-8 S3).
    final rentalPrepayments =
        ref.watch(visitRentalPrepaymentsProvider(widget.stopId)).value ??
        const <RentalPrepayment>[];
    final now = ref.watch(clockProvider)();
    // Read from the first frame, with the rest of the visit, so VISITA
    // ANTERIOR does not show up a frame after the screen (S6).
    ref.watch(
      previousVisitProvider((
        customerId: stop.customer.id,
        currentStopId: stop.id,
      )),
    );
    final canEditVisit =
        stop.status != StopStatus.rescheduled &&
        (stop.visit?.isEditableOn(now) ?? false);
    // A stop closed today as Ausente or Sin pedido can turn into an
    // operation (S3, #11); a reschedule cannot.
    final reopenFrom =
        _reopenedFrom ??
        (stop.status != StopStatus.rescheduled &&
                ReopenVisitOutcome.canReopen(stop.visit, now)
            ? stop.visit!.outcome!.name
            : null);
    // A delivered stop whose sales were all cancelled can take a new sale.
    final canSellAgain =
        stop.status != StopStatus.rescheduled &&
        (stop.visit?.canSellAgainOn(now) ?? false);
    // A reschedule adds a stop, so it is not an outcome an edit can pick.
    final editOutcomes = canEditVisit
        ? [
            for (final outcome
                in ref.watch(visitOutcomesProvider).value ??
                    const <VisitOutcome>[])
              if (!outcome.triggersReschedule) outcome,
          ]
        : const <VisitOutcome>[];
    final containerLabels = <String, String>{
      for (final type
          in ref.watch(containerTypesProvider).value ?? const <ContainerType>[])
        type.code: type.label,
    };

    return salesAsync.when(
      data: (sales) {
        // A cancelled sale or rental delivery takes back the containers
        // returned with it.
        final cancelledSaleIds = {
          for (final sale in sales)
            if (sale.isCancelled) sale.id,
        };
        final cancelledDeliveryIds = {
          for (final delivery in rentalDeliveries)
            if (delivery.isCancelled) delivery.id,
        };
        bool isCancelledReturn(ContainerMovement movement) =>
            cancelledSaleIds.contains(movement.saleId) ||
            cancelledDeliveryIds.contains(movement.rentalDeliveryId);
        final validReturns = [
          for (final movement in returns)
            if (!isCancelledReturn(movement)) movement,
        ];
        final cancelledReturns = [
          for (final movement in returns)
            if (isCancelledReturn(movement)) movement,
        ];
        final records = [
          for (final sale in sales) _buildRegisteredSaleCard(sale, now),
          for (final delivery in rentalDeliveries)
            _buildRentalDeliveryRecord(delivery, now),
          // One card per collection; a payment of its own keeps its row
          // (field-test-8 S7).
          for (final operation in groupPaymentOperations(payments))
            operation.isGrouped
                ? _buildPaymentOperationRecord(operation, now)
                : _buildPaymentRecord(operation.payments.single, now),
          for (final prepayment in rentalPrepayments)
            RentalPrepaymentRecordTile(
              prepayment: prepayment,
              syncStatus: SyncBadgeContainer(
                entity: PendingEntity.rentalPrepayment,
                entityId: prepayment.id,
              ),
            ),
          if (validReturns.isNotEmpty)
            _buildReturnRecord(validReturns, containerLabels),
          if (cancelledReturns.isNotEmpty)
            _buildReturnRecord(
              cancelledReturns,
              containerLabels,
              isCancelled: true,
            ),
        ];
        const recordsHeader = VisitSectionHeader(
          title: 'Registro',
          subtitle: 'Ventas, cobros y devoluciones de esta parada',
        );
        return Scaffold(
          backgroundColor: context.marilin.scaffoldMuted,
          appBar: AppBar(
            centerTitle: true,
            leading: IconButton(
              tooltip: 'Volver',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => Navigator.of(context).pop(),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                const Text(
                  'Visita',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w900,
                    color: MarilinColors.brandBlue,
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: isDone ? Colors.green : MarilinColors.brandBlue,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      isDone ? 'COMPLETADA' : 'EN CURSO',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 0.5,
                        color: isDone ? Colors.green : MarilinColors.brandBlue,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            actions: [
              if (!isDone)
                PopupMenuButton<_VisitMenuAction>(
                  tooltip: 'Más opciones',
                  icon: const Icon(Icons.more_vert),
                  onSelected: (action) => switch (action) {
                    _VisitMenuAction.disableCustomer => _disableFromVisit(stop),
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: _VisitMenuAction.disableCustomer,
                      child: ListTile(
                        leading: Icon(Icons.person_off_outlined),
                        title: Text('Dar de baja'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                  ],
                )
              else
                // Keeps the title centered against the back button.
                const SizedBox(width: 48),
            ],
            backgroundColor: context.marilin.surface,
            elevation: 0,
            scrolledUnderElevation: 0,
          ),
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const VisitSectionHeader(
                          title: 'Parada',
                          subtitle: 'Cliente y ubicación de entrega',
                        ),
                        VisitCustomerCard(
                          customerName: stop.customer.name,
                          customerNumber: stop.customer.number,
                          onOpenProfile: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => CustomerProfileScreen(
                                customerId: stop.customer.id,
                              ),
                            ),
                          ),
                          formattedAddress: _formatStopAddress(stop),
                          phone: stop.customer.phone,
                          onEdit: switch (editableCustomer) {
                            final customer? => () => _editCustomer(customer),
                            null => null,
                          },
                          onWhatsAppTap: stop.customer.phone != null
                              ? () => _openWhatsApp(stop.customer.phone!)
                              : null,
                        ),
                        if (StopCoverLabel.textFor(stop) != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: StopCoverLabel(stop: stop, fontSize: 14),
                          ),
                        if (stop.isRequested)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: StopRequestedLabel(stop: stop, fontSize: 14),
                          ),
                        // The visit before this stop (S6), with the data
                        // strategy of Historial (S10).
                        const SizedBox(height: 24),
                        PreviousVisitPanel(
                          customerId: stop.customer.id,
                          currentStopId: stop.id,
                          now: now,
                          containerLabels: containerLabels,
                        ),
                        const SizedBox(height: 24),
                        const VisitSectionHeader(
                          title: 'Cuenta y envases',
                          subtitle: 'Deuda y bidones en poder del cliente',
                        ),
                        VisitRentalSection(
                          customer: stop.customer,
                          debt: balance,
                          visitId: stop.id,
                          isDone: isDone,
                        ),
                        if (balance > 0) ...[
                          VisitDebtBanner(
                            debtAmount: balance,
                            onTap: isDone
                                ? null
                                : () => registerDebtPayment(
                                    context,
                                    ref,
                                    customer: stop.customer,
                                    debt: balance,
                                    visitId: stop.id,
                                  ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        // Credit in favor (S9). An account in balance shows
                        // nothing: the balance reads 0 while it loads, so
                        // an "Al día" would flash before a debt or credit.
                        if (balance < 0) ...[
                          VisitCreditBanner(creditAmount: -balance),
                          const SizedBox(height: 12),
                        ],
                        VisitCustodyBanner(stop: stop),
                        // The profile's correction, linked to this visit, so
                        // a wrong debt or custody is fixed without leaving.
                        if (!isDone)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: () => correctBalance(
                                context,
                                customerId: stop.customer.id,
                                visitId: stop.id,
                              ),
                              icon: const Icon(Icons.tune, size: 18),
                              label: const Text('Corregir saldo'),
                            ),
                          ),
                        const SizedBox(height: 24),
                        if (!isDone) ...[
                          if (session.hasDeliveries) ...[
                            recordsHeader,
                            ...records,
                            const SizedBox(height: 16),
                            _buildAddAnotherSaleButton(stop),
                            const SizedBox(height: 20),
                            _buildInfoBanner(),
                          ] else ...[
                            if (records.isNotEmpty) ...[
                              recordsHeader,
                              ...records,
                              const SizedBox(height: 12),
                            ],
                            const VisitSectionHeader(
                              title: 'Acción',
                              subtitle: 'Venta o visita sin entrega',
                            ),
                            VisitModeSelector(
                              isSaleSelected: session.isSaleSelected,
                              onSelectSale: _session.selectSaleMode,
                              onSelectVisit: _session.selectVisitMode,
                            ),
                            const SizedBox(height: 20),
                            AnimatedSize(
                              duration: MarilinMotion.resolve(
                                context,
                                MarilinMotion.medium,
                              ),
                              curve: MarilinMotion.standard,
                              child: !session.isSaleSelected
                                  ? _buildSoloVisitSubSection(session)
                                  : const SizedBox.shrink(),
                            ),
                          ],
                        ] else ...[
                          const VisitSectionHeader(title: 'Estado'),
                          VisitOutcomeBanner(stop: stop),
                          if (canEditVisit)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                label: const Text('Editar resultado'),
                                onPressed: () =>
                                    _editVisit(stop.visit!, editOutcomes),
                              ),
                            ),
                          if (canSellAgain) ...[
                            const SizedBox(height: 12),
                            _buildSellAgainButton(stop),
                          ],
                          if (reopenFrom != null) ...[
                            const SizedBox(height: 12),
                            VisitReopenPanel(
                              previousOutcome: reopenFrom,
                              isReopened: _reopenedFrom != null,
                              onReopen: () =>
                                  setState(() => _reopenedFrom = reopenFrom),
                              onSell: () => _sellOnReopened(stop),
                              onCollect: balance > 0
                                  ? () => registerDebtPayment(
                                      context,
                                      ref,
                                      customer: stop.customer,
                                      debt: balance,
                                      visitId: stop.id,
                                    )
                                  : null,
                              onReturn: () => showDialog<void>(
                                context: context,
                                barrierDismissible: false,
                                builder: (_) => RegisterContainerReturnDialog(
                                  customerId: stop.customer.id,
                                  visitId: stop.id,
                                ),
                              ),
                            ),
                          ],
                          if (records.isNotEmpty) ...[
                            const SizedBox(height: 24),
                            recordsHeader,
                            ...records,
                          ],
                        ],
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
                // Unified Sticky Footer
                VisitStickyFooter(
                  isDone: isDone,
                  hasSales: session.hasDeliveries,
                  isSaleSelected: session.isSaleSelected,
                  hasSoloResult: session.canClose,
                  isBusy: session.isClosing,
                  onBackToRoute: () => Navigator.of(context).pop(),
                  onPrimaryPressed: () => _onVisitFooterPrimary(stop),
                ),
              ],
            ),
          ),
        );
      },
      loading: () => Scaffold(
        backgroundColor: context.marilin.scaffoldMuted,
        appBar: AppBar(
          centerTitle: true,
          leading: IconButton(
            tooltip: 'Volver',
            icon: const Icon(Icons.arrow_back),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: const Text(
            'Visita',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w900,
              color: MarilinColors.brandBlue,
            ),
          ),
          backgroundColor: context.marilin.surface,
          elevation: 0,
          scrolledUnderElevation: 0,
        ),
        body: _VisitLoadingSkeleton(
          customerName: stop.customer.name,
          formattedAddress: _formatStopAddress(stop),
        ),
      ),
      error: (e, _) => Scaffold(
        backgroundColor: context.marilin.surface,
        body: ErrorState(
          title: 'No pudimos cargar la visita',
          message:
              'Revisá la conexión y reintentá. '
              'Lo que ya cargaste sigue guardado en el teléfono.',
          onRetry: () {
            ref.invalidate(stopSalesProvider(widget.stopId));
            ref.invalidate(customerBalanceProvider(stop.customer.id));
            ref.invalidate(visitPaymentsProvider(widget.stopId));
            ref.invalidate(visitMovementsProvider(widget.stopId));
            ref.invalidate(visitRentalDeliveriesProvider(widget.stopId));
          },
        ),
      ),
    );
  }

  String _formatStopAddress(RouteStop stop) {
    if (stop.customer.addresses.isEmpty) {
      return 'Sin dirección cargada';
    }
    final addr = stop.customer.addresses.first;
    return AddressFormatter.format(
      street: addr.street,
      neighborhood: addr.neighborhood,
      floor: addr.floor,
      apartment: addr.apartment,
      visualReference: addr.visualReference,
    );
  }

  /// Opens the edit of the stop's customer; saving pops back here and the
  /// stop stream shows the new data.
  void _editCustomer(Customer customer) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => EditCustomerScreen(customer: customer)),
    );
  }

  Future<void> _openWhatsApp(String phone) async {
    final uri = whatsAppUri(phone);
    var opened = false;
    if (uri != null) {
      try {
        opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      } catch (_) {
        opened = false;
      }
    }
    if (!opened && context.mounted) {
      TopToast.showError(context, 'No se pudo abrir WhatsApp');
    }
  }

  Future<void> _onVisitFooterPrimary(RouteStop stop) async {
    if (ref.read(visitSessionProvider(widget.stopId)).startsSale) {
      ref
          .read(saleDraftProvider.notifier)
          .selectCustomer(stop.customer, visitId: stop.id);
      if (!mounted) return;
      await Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => const SaleStep1Screen()));
      return;
    }

    final customerName = stop.customer.name;
    final result = await _session.close(observations: _noteController.text);
    if (!mounted) return;

    final String toastMessage;
    final IconData toastIcon;
    final Color toastColor;
    switch (result) {
      case VisitCloseRejected():
        return;
      case VisitCloseFailed(:final error):
        TopToast.show(
          context,
          message: failureMessage(
            error,
            fallback: 'No se guardó la visita. Reintentá.',
          ),
          icon: Icons.error_outline,
          color: MarilinColors.destructive,
        );
        return;
      case VisitClosedWithSales():
        toastMessage = 'Venta registrada · $customerName';
        toastIcon = Icons.check_circle_rounded;
        toastColor = MarilinColors.success;
      case VisitRescheduled(:final at):
        if (at == null) {
          // Rescheduled for today without a time (field-test-6 S4).
          toastMessage = 'Reprogramada para hoy · $customerName';
        } else {
          final time =
              '${at.hour.toString().padLeft(2, '0')}:'
              '${at.minute.toString().padLeft(2, '0')}';
          toastMessage = 'Reprogramada $time · $customerName';
        }
        toastIcon = Icons.calendar_today_outlined;
        toastColor = MarilinColors.brandBlue;
      case VisitRescheduledToDay(:final to):
        final time = formatDayRescheduleTime(to);
        final when = time == null
            ? formatWeekdayDate(to.day)
            : '${formatWeekdayDate(to.day)} $time';
        toastMessage = 'Reprogramada para el $when · $customerName';
        toastIcon = Icons.calendar_today_outlined;
        toastColor = MarilinColors.brandBlue;
      case VisitClosed():
        toastMessage = 'Visita cerrada · $customerName';
        toastIcon = Icons.check_circle_rounded;
        toastColor = MarilinColors.success;
    }

    // The toast outlives this screen, so it uses the navigator's context.
    final navigator = Navigator.of(context);
    navigator.pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!navigator.mounted) return;
      TopToast.show(
        navigator.context,
        message: toastMessage,
        icon: toastIcon,
        color: toastColor,
        duration: const Duration(seconds: 4),
      );
    });
  }

  /// Whether [customerId] has an active rental, for the disable warning
  /// (S9). The rental section keeps the rentals live; a first read waits
  /// for them. Rentals that cannot be read count as none: the warning is
  /// informative and must not stop the disable.
  Future<bool> _hasActiveRental(String customerId) async {
    final rentalsProvider = customerActiveRentalsProvider(customerId);
    try {
      final List<CustomerRental> rentals =
          ref.read(rentalsProvider).value ??
          await ref.read(rentalsProvider.future);
      return rentals.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  /// Closes the visit without an outcome and disables its customer (S6,
  /// L7), after the same confirmation as the profile. Only a visit where
  /// nothing was chosen nor delivered can, payments and container returns
  /// included (T6 S5), and only for a customer who owes nothing once this
  /// visit's payments count (L8); otherwise it says why and nothing is
  /// saved.
  Future<void> _disableFromVisit(RouteStop stop) async {
    final blocker = ref
        .read(visitSessionProvider(widget.stopId))
        .disableBlocker;
    if (blocker != null) {
      TopToast.showWarning(context, switch (blocker) {
        VisitDisableBlocker.delivery =>
          'Dar de baja solo se puede en una visita sin venta ni entrega.',
        VisitDisableBlocker.outcome =>
          'Dar de baja solo se puede sin elegir qué pasó en la visita.',
      }, duration: const Duration(seconds: 4));
      return;
    }

    final customer = stop.customer;
    final disableCustomer = ref.read(disableCustomerUseCaseProvider);
    if (!await ensureCustomerCanBeDisabled(
          context,
          disableCustomer,
          customer.id,
        ) ||
        !mounted) {
      return;
    }

    // This stop stays on the route once closed; only another pending stop
    // of the customer today leaves it.
    final hasOtherStopToday =
        ref
            .read(routeAllStopsProvider)
            .value
            ?.any(
              (s) =>
                  s.id != stop.id &&
                  s.customer.id == customer.id &&
                  s.status == StopStatus.pending,
            ) ??
        false;
    final hasActiveRental = await _hasActiveRental(customer.id);
    if (!mounted) return;
    final confirmed = await confirmDisableCustomer(
      context,
      customerName: customer.name,
      hasStopToday: hasOtherStopToday,
      hasActiveRental: hasActiveRental,
    );
    if (!confirmed || !mounted) return;

    final result = await _session.close(
      observations: _noteController.text,
      toDisable: true,
    );
    if (!mounted) return;
    switch (result) {
      case VisitCloseRejected():
        return;
      case VisitCloseFailed(:final error):
        TopToast.showError(
          context,
          failureMessage(
            error,
            fallback: 'No se guardó la visita ni la baja. Reintentá.',
          ),
        );
        return;
      case VisitClosedWithSales() ||
          VisitClosed() ||
          VisitRescheduled() ||
          VisitRescheduledToDay():
        break;
    }

    String? failure;
    try {
      await disableCustomer.execute(customer.id);
    } catch (error) {
      failure = failureMessage(
        error,
        fallback:
            'La visita se cerró, pero no se pudo dar de baja. '
            'Hacelo desde Clientes.',
      );
    }
    if (!mounted) return;

    // The visit is closed either way, so the driver goes back to the route;
    // the toast outlives this screen.
    final navigator = Navigator.of(context);
    navigator.pop();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!navigator.mounted) return;
      if (failure != null) {
        TopToast.showError(navigator.context, failure);
      } else {
        TopToast.showSuccess(
          navigator.context,
          '${customer.name} dado de baja',
          duration: const Duration(seconds: 4),
        );
      }
    });
  }

  /// Opens the sale flow on this stop's visit. On a reopened visit (S3,
  /// #11) the sale turns it into a delivered one.
  Future<void> _sellOnReopened(RouteStop stop) async {
    ref
        .read(saleDraftProvider.notifier)
        .selectCustomer(stop.customer, visitId: stop.id);
    await Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const SaleStep1Screen()));
  }

  /// Lets the driver change the outcome and notes of the closed visit.
  Future<void> _editVisit(
    VisitSummary visit,
    List<VisitOutcome> outcomes,
  ) async {
    final edit = await showModalBottomSheet<VisitEdit>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => VisitEditSheet(
        outcomes: outcomes,
        initialOutcome: visit.outcome,
        initialNotes: visit.notes,
      ),
    );
    if (edit == null || !mounted) return;
    try {
      await ref
          .read(editVisitUseCaseProvider)
          .execute(
            visitId: visit.visitId!,
            outcomeId: edit.outcome.id,
            notes: edit.notes,
          );
    } catch (error) {
      if (!mounted) return;
      TopToast.show(
        context,
        message: failureMessage(
          error,
          fallback: 'No se guardó el cambio. Reintentá.',
        ),
        icon: Icons.error_outline,
        color: MarilinColors.destructive,
      );
      return;
    }
    if (!mounted) return;
    TopToast.show(
      context,
      message: 'Resultado actualizado',
      icon: Icons.check_circle_rounded,
      color: MarilinColors.success,
    );
  }

  /// Cancels a sale of today, with the payments that settled it.
  Future<void> _cancelSale(Sale sale) async {
    final confirmation = await confirmCancelSale(context);
    if (confirmation == null || !mounted) return;
    await runCancellation(
      context,
      () => ref
          .read(cancelSaleUseCaseProvider)
          .execute(sale.id, reason: confirmation.reason),
      done: 'Venta anulada',
    );
  }

  /// Cancels a rental delivery of today: its units in favor and stock come
  /// back (S1, S8).
  Future<void> _cancelRentalDelivery(RentalDeliveryRecord delivery) async {
    final confirmation = await confirmCancelRentalDelivery(context);
    if (confirmation == null || !mounted) return;
    await runCancellation(
      context,
      () => ref
          .read(cancelRentalDeliveryUseCaseProvider)
          .execute(delivery.id, reason: confirmation.reason),
      done: 'Entrega anulada',
    );
  }

  /// Cancels a payment of today that did not settle a sale.
  Future<void> _cancelPayment(Payment payment) async {
    final confirmation = await confirmCancelPayment(context);
    if (confirmation == null || !mounted) return;
    await runCancellation(
      context,
      () => ref
          .read(cancelPaymentUseCaseProvider)
          .execute(payment.id, reason: confirmation.reason),
      done: 'Cobro anulado',
    );
  }

  Future<void> _pickRescheduleTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: _session.initialRescheduleTime(),
      helpText:
          ref.read(visitSessionProvider(widget.stopId)).rescheduleDay == null
          ? 'Hora de la nueva parada (hoy)'
          : 'Hora de la nueva parada',
      cancelText: 'Cancelar',
      confirmText: 'Aceptar',
    );
    if (picked == null || !mounted) return;
    _session.setRescheduleTime(picked);
  }

  Widget _buildSoloVisitSubSection(VisitSessionState session) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const VisitSectionHeader(
          title: '¿Qué pasó?',
          subtitle: 'Elegí el motivo de la visita sin venta',
        ),
        // Toggle Buttons for Results (catalog driven)
        Consumer(
          builder: (context, ref, _) {
            final outcomes = ref.watch(visitOutcomesProvider).value ?? const [];
            if (outcomes.isEmpty) {
              return Text(
                'No hay resultados disponibles. Sincronizá la ruta.',
                style: TextStyle(
                  fontSize: 13,
                  color: context.marilin.inkSecondary,
                ),
              );
            }
            return Row(
              children: [
                for (final (index, outcome) in outcomes.indexed) ...[
                  if (index > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _buildResultButton(
                      outcome,
                      isSelected: session.selectedOutcome?.id == outcome.id,
                      isEnabled: session.isOutcomeEnabled(outcome),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
        const SizedBox(height: 20),

        // Reschedule Form Wheel
        if (session.isRescheduleSelected) ...[
          VisitRescheduleDayPicker(
            today: _session.currentTime(),
            options: _session.rescheduleDayOptions,
            selected: session.rescheduleDay,
            error: session.rescheduleDayError,
            onSelected: _session.selectRescheduleDay,
            allowsToday: session.allowsRescheduleToday,
          ),
          const SizedBox(height: 16),
          VisitRescheduleTimeField(
            selected: session.rescheduleTime,
            day: session.rescheduleDay,
            error: session.rescheduleError,
            onTap: _pickRescheduleTime,
          ),
        ],

        // Notes Text Field, with quick notes for the chosen outcome (S1).
        const SizedBox(height: 16),
        if (visitNoteSuggestions(session.selectedOutcome) case final suggestions
            when suggestions.isNotEmpty) ...[
          SuggestionChips(
            suggestions: suggestions,
            onSelected: (note) =>
                SuggestionChips.applyTo(_noteController, note),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _noteController,
          decoration: InputDecoration(
            labelText: session.isRescheduleSelected
                ? 'Nota de reprogramación (opcional)'
                : 'Observaciones de la visita (opcional)',
            hintText: 'Ej: No tenía plata / Dejar el lunes sin falta...',
            alignLabelWithHint: true,
          ),
          maxLines: 2,
        ),

        if (session.isRescheduleSelected) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: MarilinColors.brandBlue.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.info_outline,
                  color: MarilinColors.brandBlue,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    session.rescheduleDay != null
                        ? 'Se agregará una parada a la ruta de ese día.'
                        : session.rescheduleTime == null
                        ? 'Se agregará una nueva parada a la ruta de hoy, sin hora.'
                        : 'Se agregará una nueva parada a la ruta de hoy a la hora elegida.',
                    style: TextStyle(
                      fontSize: 12,
                      color: MarilinColors.brandBlue.withValues(alpha: 0.9),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildResultButton(
    VisitOutcome outcome, {
    required bool isSelected,
    bool isEnabled = true,
  }) {
    final label = outcome.name;
    final icon = visitOutcomeIcon(outcome);
    final activeColor = MarilinColors.brandBlue;

    return SizedBox(
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          backgroundColor: !isEnabled
              ? context.marilin.fill
              : (isSelected
                    ? activeColor.withValues(alpha: 0.06)
                    : context.marilin.surface),
          foregroundColor: !isEnabled
              ? context.marilin.inkHint
              : (isSelected ? activeColor : context.marilin.inkSecondary),
          side: BorderSide(
            color: !isEnabled
                ? context.marilin.lineStrong
                : (isSelected ? activeColor : context.marilin.lineStrong),
            width: isSelected ? 1.5 : 1,
          ),
          padding: const EdgeInsets.symmetric(vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        onPressed: isEnabled ? () => _session.selectOutcome(outcome) : null,
        child: Column(
          children: [
            Icon(
              icon,
              size: 18,
              color: !isEnabled
                  ? context.marilin.inkHint
                  : (isSelected ? activeColor : context.marilin.inkSecondary),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: !isEnabled
                    ? context.marilin.inkHint
                    : (isSelected ? activeColor : context.marilin.inkSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPaymentRecord(Payment payment, DateTime now) {
    return VisitRecordTile(
      statusLabel: payment.isCancelled ? 'Anulado' : null,
      syncStatus: SyncBadgeContainer(
        entity: PendingEntity.payment,
        entityId: payment.id,
      ),
      action: payment.isCancellableOn(now)
          ? CancelRecordAction(
              label: 'Anular cobro',
              onPressed: () => _cancelPayment(payment),
            )
          : null,
      icon: Icons.payments_outlined,
      title: payment.saleId == null ? 'Cobro registrado' : 'Cobro de la venta',
      // The method as a badge, with the day of a transfer made on another
      // day (S1, #15); the paid sale above carries no method.
      detail: paymentTransferDetail(payment),
      badge: SaleMethodBadge.ofPayment(payment.type),
      amount: formatMoney(payment.amount),
    );
  }

  /// A cobro of several payments (field-test-8 S7): one card with each
  /// concept, the total, one sync badge for its payments and one
  /// "Anular cobro" for its debt parts; its sale parts go with the sale.
  Widget _buildPaymentOperationRecord(
    PaymentOperation operation,
    DateTime now,
  ) {
    final cancellable = operation.cancellablePaymentsOn(now);
    return PaymentOperationTile(
      operation: operation,
      statusLabel: operation.isCancelled ? 'Anulado' : null,
      syncStatus: SyncBadgeGroupContainer(
        entity: PendingEntity.payment,
        entityIds: [for (final payment in operation.payments) payment.id],
      ),
      action: cancellable.isEmpty
          ? null
          : CancelRecordAction(
              label: 'Anular cobro',
              // The use case cancels the other debt parts of the operation
              // with it.
              onPressed: () => _cancelPayment(cancellable.first),
            ),
    );
  }

  /// Units taken from the units in favor: no amount and no payment method
  /// (S1, S8).
  Widget _buildRentalDeliveryRecord(
    RentalDeliveryRecord delivery,
    DateTime now,
  ) {
    return VisitRecordTile(
      statusLabel: delivery.isCancelled ? 'Anulada' : null,
      syncStatus: SyncBadgeContainer(
        entity: PendingEntity.rentalDelivery,
        entityId: delivery.id,
      ),
      action: delivery.isCancellableOn(now)
          ? CancelRecordAction(
              label: 'Anular entrega',
              onPressed: () => _cancelRentalDelivery(delivery),
            )
          : null,
      icon: Icons.local_shipping_outlined,
      title: 'Entrega de alquiler',
      detail: [
        for (final line in delivery.lines)
          '${line.quantity} × ${line.productName}',
      ].join('\n'),
    );
  }

  Widget _buildReturnRecord(
    List<ContainerMovement> returns,
    Map<String, String> containerLabels, {
    bool isCancelled = false,
  }) {
    final returnedByType = <String, int>{};
    for (final movement in returns) {
      returnedByType.update(
        movement.containerType,
        (quantity) => quantity + movement.returnedQuantity,
        ifAbsent: () => movement.returnedQuantity,
      );
    }
    return VisitRecordTile(
      statusLabel: isCancelled ? 'Anulada' : null,
      icon: Icons.inventory_2_outlined,
      title: 'Devolución de envases',
      detail: [
        for (final MapEntry(key: type, value: quantity)
            in returnedByType.entries)
          '$quantity × ${containerLabels[type] ?? type}',
      ].join('\n'),
    );
  }

  Widget _buildRegisteredSaleCard(Sale sale, DateTime now) {
    // Description of products
    final itemsDesc = sale.items
        .map((item) => '${item.quantity}x ${item.product.name}')
        .join('\n');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Heading with blue checkmark
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: context.marilin.soft(
                  MarilinColors.brandBlue.withValues(alpha: 0.12),
                ),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check,
                color: MarilinColors.brandBlue,
                size: 14,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              sale.isCancelled ? 'Venta anulada' : 'Venta registrada',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.bold,
                color: context.marilin.ink,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        // Detailed card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: context.marilin.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: context.marilin.border, width: 1),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(
                  alpha: context.marilin.isDark ? 0.3 : 0.02,
                ),
                blurRadius: 8,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Left: items + payment badge
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      itemsDesc,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: context.marilin.ink,
                        height: 1.3,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (SaleMethodBadge.showsOnSale(sale.paymentMethod))
                          SaleMethodBadge(method: sale.paymentMethod),
                        if (sale.isCancelled)
                          const RecordStatusBadge(label: 'Anulada'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              // Right: Total amount
              Text(
                formatMoney(sale.total),
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  color: sale.isCancelled
                      ? context.marilin.inkHint
                      : context.marilin.ink,
                  letterSpacing: -0.5,
                  decoration: sale.isCancelled
                      ? TextDecoration.lineThrough
                      : null,
                ),
              ),
            ],
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: SyncBadgeContainer(
                  entity: PendingEntity.sale,
                  entityId: sale.id,
                ),
              ),
            ),
            if (sale.isCancellableOn(now))
              CancelRecordAction(
                label: 'Anular venta',
                onPressed: () => _cancelSale(sale),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildAddAnotherSaleButton(RouteStop stop) =>
      _buildSaleButton(stop, label: 'Agregar otra venta');

  /// Registers a new sale on a delivered visit whose sales were cancelled.
  Widget _buildSellAgainButton(RouteStop stop) =>
      _buildSaleButton(stop, label: 'Nueva venta');

  Widget _buildSaleButton(RouteStop stop, {required String label}) {
    return SizedBox(
      width: double.infinity,
      child: OutlinedButton.icon(
        icon: const Icon(Icons.add, size: 18),
        label: Text(label),
        onPressed: () => _sellOnReopened(stop),
        style: OutlinedButton.styleFrom(
          foregroundColor: MarilinColors.brandBlue,
          side: const BorderSide(color: MarilinColors.brandBlue, width: 1.5),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
      ),
    );
  }

  Widget _buildInfoBanner() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.marilin.soft(
          MarilinColors.brandBlue.withValues(alpha: 0.12),
        ),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: context.marilin.soft(
            MarilinColors.brandBlue.withValues(alpha: 0.3),
          ),
          width: 1,
        ),
      ),
      child: const Row(
        children: [
          Icon(Icons.info_outline, color: MarilinColors.brandBlue, size: 16),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'La visita se marcará como completada al finalizar.',
              style: TextStyle(
                fontSize: 12,
                color: MarilinColors.brandBlue,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The visit's overflow menu entries.
enum _VisitMenuAction { disableCustomer }

/// The visit's shape (stop card and account rows) while its records load.
class _VisitLoadingSkeleton extends StatelessWidget {
  const _VisitLoadingSkeleton({
    required this.customerName,
    required this.formattedAddress,
  });

  final String customerName;
  final String formattedAddress;

  @override
  Widget build(BuildContext context) {
    return LoadingSkeleton(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        children: [
          const VisitSectionHeader(
            title: 'Parada',
            subtitle: 'Cliente y ubicación de entrega',
          ),
          VisitCustomerCard(
            customerName: customerName,
            formattedAddress: formattedAddress,
          ),
          const SizedBox(height: 24),
          const VisitSectionHeader(
            title: 'Cuenta y envases',
            subtitle: 'Deuda y bidones en poder del cliente',
          ),
          const SkeletonRow(),
          const SizedBox(height: 12),
          const SkeletonRow(),
        ],
      ),
    );
  }
}
