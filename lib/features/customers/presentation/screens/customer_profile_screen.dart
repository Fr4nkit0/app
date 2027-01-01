import 'package:app/features/customers/presentation/widgets/customer_name_text.dart';
import 'package:app/core/utils/whatsapp_link.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:flutter/material.dart';
import 'package:app/core/widgets/product_glyph.dart';
import 'package:app/core/theme/marilin_motion.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/motion/loading_skeleton.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:skeletonizer/skeletonizer.dart' show Bone;
import 'package:url_launcher/url_launcher.dart';
import 'package:app/core/utils/avatar_utils.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/core/presentation/failure_message.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/customers/presentation/providers/customer_usecase_providers.dart';
import 'package:app/features/customers/presentation/widgets/disable_customer_dialog.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/customers/presentation/screens/edit_customer_screen.dart';
import 'package:app/features/customers/presentation/widgets/customer_addresses_section.dart';
import 'package:app/features/customers/presentation/widgets/customer_agreements_tab.dart';
import 'package:app/features/customers/presentation/widgets/customer_preferences_section.dart';
import 'package:app/features/customers/presentation/widgets/customer_history_list.dart';
import 'package:app/features/customers/presentation/widgets/customer_section_skeleton.dart';
import 'package:app/features/visits/presentation/widgets/customer_visits_panel.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/history/presentation/providers/customer_history_provider.dart';
import 'package:app/features/history/presentation/providers/customer_history_download_provider.dart';
import 'package:app/features/history/presentation/widgets/customer_history_download_status.dart';
import 'package:app/features/history/domain/models/customer_record.dart';
import 'package:app/features/sales/presentation/providers/cancel_sale_usecase_provider.dart';
import 'package:app/features/sales/presentation/widgets/cancel_record_dialog.dart';
import 'package:app/features/customers/presentation/widgets/route_visit_choice.dart';
import 'package:app/features/customers/presentation/widgets/visit_now_button.dart';
import 'package:app/features/route/domain/usecases/visit_now.usecase.dart';
import 'package:app/features/visits/presentation/screens/visit_screen.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/inventory/domain/custody.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/customer_container_balance.dart';
import 'package:app/features/balance_corrections/domain/models/balance_correction.dart';
import 'package:app/features/balance_corrections/presentation/correct_balance.dart';
import 'package:app/features/inventory/presentation/widgets/register_container_return_dialog.dart';
import 'package:app/core/widgets/error_state.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/payments/presentation/register_debt_payment.dart';
import 'package:app/features/rentals/presentation/widgets/customer_rental_section.dart';
import 'package:app/features/rentals/presentation/providers/rental_delivery_providers.dart';
import 'package:app/features/rentals/domain/models/customer_rental.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';

/// The tabs under the profile header, in order.
enum _ProfileTab {
  history('Historial'),
  visit('Visita'),
  preferences('Preferencias'),
  agreements('Acuerdos'),
  rental('Alquiler'),
  details('Datos');

  const _ProfileTab(this.label);

  final String label;
}

class CustomerProfileScreen extends ConsumerStatefulWidget {
  const CustomerProfileScreen({super.key, required this.customerId});

  final String customerId;

  @override
  ConsumerState<CustomerProfileScreen> createState() =>
      _CustomerProfileScreenState();
}

class _CustomerProfileScreenState extends ConsumerState<CustomerProfileScreen> {
  _ProfileTab _selectedTab = _ProfileTab.history;

  /// How many records the Historial tab shows; grows a page per "Ver más".
  int _recordsLimit = customerRecordsPageSize;

  /// The records last shown, kept while a larger page loads.
  List<CustomerRecord>? _shownRecords;

  /// Whether the Historial tab asked for the newest page of the server
  /// history since it was last shown (S3).
  bool _historyRequested = false;

  /// Downloads the newest page of the customer's server history once the
  /// Historial tab is on screen, watching the download (S3); a recent
  /// download is not repeated.
  void _requestHistoryOnce(String customerId) {
    if (_historyRequested) return;
    _historyRequested = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _selectedTab != _ProfileTab.history) return;
      ref.read(customerHistoryDownloadProvider(customerId).notifier).open();
    });
  }

  /// Whether [customerId] has an active rental, for the disable warning
  /// (S9). The screen keeps the rentals live; while they are still loading
  /// the read waits for them. Rentals that cannot be read count as none:
  /// the warning is informative and must not stop the disable.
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

  /// Disabling is allowed with a stop today; the dialog only warns about it.
  /// A customer who owes money is not asked about: the reason shows instead
  /// (T6 S5, L8).
  Future<void> _disable(Customer customer) async {
    final canDisable = await ensureCustomerCanBeDisabled(
      context,
      ref.read(disableCustomerUseCaseProvider),
      customer.id,
    );
    if (!canDisable || !mounted) return;
    final hasStopToday =
        ref
            .read(routeAllStopsProvider)
            .value
            ?.any((s) => s.customer.id == customer.id) ??
        false;
    final hasActiveRental = await _hasActiveRental(customer.id);
    if (!mounted) return;
    final confirmed = await confirmDisableCustomer(
      context,
      customerName: customer.name,
      hasStopToday: hasStopToday,
      hasActiveRental: hasActiveRental,
    );
    if (!confirmed || !mounted) return;

    try {
      await ref.read(disableCustomerUseCaseProvider).execute(customer.id);
      if (!mounted) return;
      TopToast.showSuccess(context, '${customer.name} dado de baja');
      Navigator.of(context).pop();
    } catch (e) {
      if (!mounted) return;
      TopToast.showError(
        context,
        failureMessage(e, fallback: 'No se pudo dar de baja. Reintentá.'),
      );
    }
  }

  /// Whether a "Visitar ahora" tap is being handled; a second tap waits.
  bool _visiting = false;

  /// Opens [customerId]'s visit of today, adding the customer to today's
  /// route first when it has no stop there (S3).
  Future<void> _visitNow(String customerId) async {
    setState(() => _visiting = true);
    try {
      final result = await ref
          .read(visitNowUseCaseProvider)
          .execute(customerId);
      if (!mounted) return;
      switch (result) {
        case VisitNowExistingStop(:final stopId) ||
            VisitNowAddedStop(:final stopId):
          await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => VisitScreen(stopId: stopId)),
          );
        case VisitNowNoRouteToday():
          TopToast.showError(context, RouteVisitChoice.noRouteToday);
      }
    } catch (e) {
      if (!mounted) return;
      TopToast.showError(
        context,
        failureMessage(e, fallback: 'No se pudo sumar a la ruta. Reintentá.'),
      );
    } finally {
      if (mounted) setState(() => _visiting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final customerAsync = ref.watch(customerByIdProvider(widget.customerId));
    // Kept live so the disable dialog and the visit button know about
    // today's stop.
    ref.watch(routeAllStopsProvider);
    // Kept live so the disable dialog knows about an active rental (S9).
    ref.watch(customerActiveRentalsProvider(widget.customerId));

    // Every address or preference write re-emits the customer list, which
    // reloads this provider; keeping the shown customer keeps the scroll view
    // (and its position) instead of swapping in the loading scaffold.
    return customerAsync.when(
      skipLoadingOnReload: true,
      data: (customer) {
        if (customer == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Perfil de Cliente')),
            body: const Center(child: Text('Cliente no encontrado')),
          );
        }

        return _buildScaffold(context, customer);
      },
      loading: () => Scaffold(
        appBar: AppBar(title: const Text('Perfil de Cliente')),
        body: const _ProfileSkeleton(),
      ),
      error: (e, _) => Scaffold(
        appBar: AppBar(title: const Text('Perfil de Cliente')),
        body: ErrorState(
          title: 'No pudimos cargar el cliente',
          message:
              'Revisá la conexión y reintentá. '
              'Lo que ya cargaste sigue guardado en el teléfono.',
          onRetry: () =>
              ref.invalidate(customerByIdProvider(widget.customerId)),
        ),
      ),
    );
  }

  Widget _buildScaffold(BuildContext context, dynamic customer) {
    final hasStopToday =
        ref
            .watch(routeAllStopsProvider)
            .value
            ?.any((s) => s.customer.id == customer.id) ??
        false;
    return Scaffold(
      backgroundColor: context.marilin.fill,
      appBar: AppBar(
        title: Text(
          'Perfil de Cliente',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            fontSize: 18,
            color: context.marilin.ink,
          ),
        ),
        backgroundColor: context.marilin.surface,
        foregroundColor: context.marilin.ink,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        actions: [
          IconButton(
            tooltip: 'Editar',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => EditCustomerScreen(customer: customer),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Dar de baja',
            icon: const Icon(Icons.person_off_outlined),
            onPressed: () => _disable(customer),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: SingleChildScrollView(
          child: Column(
            children: [
              _buildProfileHeader(customer),
              const SizedBox(height: 16),
              _buildTabBar(),
              _buildTabContent(customer),
            ],
          ),
        ),
      ),
      // A fixed bar instead of a floating button: the content ends above it,
      // so it never covers an address or preference menu.
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: context.marilin.surface,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.06),
              blurRadius: 12,
              offset: const Offset(0, -4),
            ),
          ],
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
            child: VisitNowButton(
              hasStopToday: hasStopToday,
              onPressed: _visiting ? null : () => _visitNow(customer.id),
            ),
          ),
        ),
      ),
    );
  }

  /// The Visita tab: every visit of the customer, newest first, a page at a
  /// time, each with what was recorded at it (S13), with the data strategy
  /// of Historial (S10). Today's completed visits are listed; today's open
  /// stop of the customer, the visit under way, is not.
  Widget _buildVisitTab(String customerId) {
    // Until today's stops load the open stop is unknown, so nothing shows.
    final stops = ref.watch(routeAllStopsProvider).value;
    if (stops == null) return const SizedBox.shrink();
    final currentStopId = stops
        .where(
          (s) => s.customer.id == customerId && s.status == StopStatus.pending,
        )
        .firstOrNull
        ?.id;
    final containerLabels = <String, String>{
      for (final type
          in ref.watch(containerTypesProvider).value ?? const <ContainerType>[])
        type.code: type.label,
    };
    return Padding(
      padding: const EdgeInsets.all(16),
      child: CustomerVisitsPanel(
        customerId: customerId,
        currentStopId: currentStopId,
        now: ref.watch(clockProvider)(),
        containerLabels: containerLabels,
      ),
    );
  }

  Widget _buildProfileHeader(dynamic customer) {
    return Container(
      color: context.marilin.surface,
      width: double.infinity,
      padding: const EdgeInsets.only(top: 16, bottom: 16),
      child: Column(
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: const BoxDecoration(
              color: MarilinColors.brandBlue,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              AvatarUtils.getInitials(customer.name),
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 26,
              ),
            ),
          ),
          const SizedBox(height: 12),
          CustomerNameText(
            name: customer.name,
            number: customer.number,
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: context.marilin.ink,
            ),
          ),
          const SizedBox(height: 10),
          if (customer.phone != null && customer.phone!.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: MarilinColors.brandBlue.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(30),
                border: Border.all(
                  color: MarilinColors.brandBlue.withValues(alpha: 0.15),
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.phone_outlined,
                    size: 16,
                    color: context.marilin.ink,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    customer.phone!,
                    style: TextStyle(
                      color: context.marilin.ink,
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    height: 14,
                    width: 1,
                    color: MarilinColors.brandBlue.withValues(alpha: 0.2),
                  ),
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () async {
                      try {
                        await launchUrl(
                          whatsAppUri(customer.phone)!,
                          mode: LaunchMode.externalApplication,
                        );
                      } catch (_) {
                        if (context.mounted) {
                          TopToast.showError(
                            context,
                            'No se pudo abrir WhatsApp',
                          );
                        }
                      }
                    },
                    child: const Text(
                      'Contactar',
                      style: TextStyle(
                        color: MarilinColors.brandBlue,
                        fontWeight: FontWeight.bold,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 20),
          // Stacked full-width cards: side by side, a phone squeezed the
          // custody labels into two lines and stretched the balance card
          // into a tall empty block.
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Builder(
              builder: (context) {
                final balanceAsync = ref.watch(
                  customerBalanceProvider(customer.id),
                );
                final balance = balanceAsync.value ?? customer.debtAmount;
                final containerBalancesAsync = ref.watch(
                  customerContainerBalancesProvider(customer.id),
                );
                final containerTypes = ref
                    .watch(containerTypesProvider)
                    .maybeWhen(
                      data: (types) => types,
                      orElse: () => <ContainerType>[],
                    );

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Material(
                      color: balance > 0
                          ? context.marilin.soft(
                              MarilinColors.destructive.withValues(alpha: 0.12),
                            )
                          : context.marilin.soft(
                              MarilinColors.success.withValues(alpha: 0.12),
                            ),
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: balance > 0
                            ? () => registerDebtPayment(
                                context,
                                ref,
                                customer: customer,
                                debt: balance,
                              )
                            : null,
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: balance > 0
                                  ? context.marilin.soft(
                                      MarilinColors.destructive.withValues(
                                        alpha: 0.12,
                                      ),
                                    )
                                  : context.marilin.soft(
                                      MarilinColors.success.withValues(
                                        alpha: 0.3,
                                      ),
                                    ),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Saldo en dinero',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: balance > 0
                                            ? Colors.red.shade900
                                            : Colors.green.shade900,
                                      ),
                                    ),
                                  ),
                                  // Replaces the card's status icon:
                                  // the amount below already tells it.
                                  _buildCorrectBalanceButton(
                                    color: balance > 0
                                        ? context.marilin.vivid(
                                            MarilinColors.destructive,
                                          )
                                        : context.marilin.vivid(
                                            MarilinColors.success,
                                          ),
                                    onPressed: () => correctBalance(
                                      context,
                                      customerId: customer.id,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                balance > 0
                                    ? formatMoney(balance)
                                    : (balance == 0
                                          ? formatMoney(0)
                                          : formatMoney(-balance)),
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  color: balance > 0
                                      ? context.marilin.vivid(
                                          MarilinColors.destructive,
                                        )
                                      : context.marilin.vivid(
                                          MarilinColors.success,
                                        ),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                balance > 0
                                    ? 'Debe ${formatMoney(balance)}'
                                    : (balance == 0
                                          ? 'Al día'
                                          : 'Saldo a favor: ${formatMoney(-balance)}'),
                                style: TextStyle(
                                  fontSize: 13,
                                  color: balance > 0
                                      ? Colors.red.shade700
                                      : Colors.green.shade700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Material(
                      color: context.marilin.surface,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () {
                          showDialog(
                            context: context,
                            builder: (_) => RegisterContainerReturnDialog(
                              customerId: customer.id,
                            ),
                          );
                        },
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: context.marilin.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      'Comodatos activos',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: context.marilin.ink,
                                      ),
                                    ),
                                  ),
                                  _buildCorrectBalanceButton(
                                    color: MarilinColors.brandBlue,
                                    onPressed: () => correctBalance(
                                      context,
                                      customerId: customer.id,
                                      initialTarget: BalanceTarget.containers,
                                      initialContainerType:
                                          _firstHeldContainerType(
                                            containerTypes,
                                            containerBalancesAsync.value,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              containerBalancesAsync.when(
                                data: (balances) => _buildCustodyRows(
                                  containerTypes,
                                  custodyByContainerType(balances),
                                ),
                                // The same rows, with no counts yet.
                                loading: () => LoadingSkeleton(
                                  child: containerTypes.isEmpty
                                      ? const Bone.text(words: 3)
                                      : _buildCustodyRows(
                                          containerTypes,
                                          const {},
                                        ),
                                ),
                                error: (_, __) => Text(
                                  'Sin comodatos',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: context.marilin.textMuted,
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar() {
    const tabs = _ProfileTab.values;
    return Container(
      color: context.marilin.surface,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Container(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: context.marilin.border, width: 1.5),
          ),
        ),
        // Six tabs do not fit a phone at a readable size: the row scrolls
        // sideways and each tab keeps its natural width, so no label is
        // shrunk or cut. The tapped tab scrolls fully into view.
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: List.generate(tabs.length, (index) {
              final tab = tabs[index];
              final isSelected = _selectedTab == tab;
              return Builder(
                builder: (tabContext) => InkWell(
                  onTap: () {
                    setState(() {
                      _selectedTab = tab;
                      // Coming back to Historial checks the server again.
                      if (tab != _ProfileTab.history) {
                        _historyRequested = false;
                      }
                    });
                    // Only the tab row scrolls: Scrollable.ensureVisible
                    // would also move the page under it.
                    Scrollable.of(tabContext).position.ensureVisible(
                      tabContext.findRenderObject()!,
                      alignment: 0.5,
                      duration: MarilinMotion.resolve(
                        context,
                        MarilinMotion.medium,
                      ),
                      curve: MarilinMotion.standard,
                    );
                  },
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      border: Border(
                        bottom: BorderSide(
                          color: isSelected
                              ? MarilinColors.brandBlue
                              : Colors.transparent,
                          width: 3.0,
                        ),
                      ),
                    ),
                    child: Text(
                      tab.label,
                      key: ValueKey('profile-tab-${tab.name}'),
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: isSelected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: isSelected
                            ? MarilinColors.brandBlue
                            : context.marilin.textMuted,
                      ),
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }

  Widget _buildTabContent(Customer customer) {
    return switch (_selectedTab) {
      _ProfileTab.history => _buildHistoryTab(customer),
      _ProfileTab.visit => _buildVisitTab(customer.id),
      _ProfileTab.preferences => _buildPreferencesTab(customer),
      _ProfileTab.agreements => CustomerAgreementsTab(customerId: customer.id),
      // The rental subscription and units in favor (S12, S13).
      _ProfileTab.rental => CustomerRentalSection(customerId: customer.id),
      _ProfileTab.details => _buildDatosTab(customer),
    };
  }

  /// The newest records of the customer stored on the device, including
  /// the ones the bootstrap brought and the server history downloaded for
  /// it (S3), a page at a time. "Ver más" shows more of them and, once the
  /// device has no more, downloads the next older page.
  Widget _buildHistoryTab(Customer customer) {
    final containerLabels = <String, String>{
      for (final type
          in ref.watch(containerTypesProvider).value ?? const <ContainerType>[])
        type.code: type.label,
    };
    final limit = _recordsLimit;
    final downloadProvider = customerHistoryDownloadProvider(customer.id);
    final download = ref.watch(downloadProvider);
    _requestHistoryOnce(customer.id);
    final status = switch (download) {
      CustomerHistoryDownload(isDownloading: true) =>
        const CustomerHistoryDownloadStatus.downloading(),
      CustomerHistoryDownload(hasFailed: true, :final errorMessage?) =>
        CustomerHistoryDownloadStatus.failed(
          errorMessage: errorMessage,
          onRetry: () => ref.read(downloadProvider.notifier).retry(),
        ),
      CustomerHistoryDownload(isOffline: true) =>
        const CustomerHistoryDownloadStatus.offline(),
      _ => null,
    };
    Widget list(List<CustomerRecord> records) {
      if (records.isEmpty) {
        // Empty only once the server confirmed it, or when it cannot be
        // reached and nothing is stored.
        final confirmedEmpty =
            !download.isDownloading &&
            (download.isComplete || download.isOffline);
        if (!confirmedEmpty && status == null && download.hasOlderPages) {
          // The newest page held nothing to list; older pages may.
          return Center(
            child: TextButton(
              onPressed: () => ref.read(downloadProvider.notifier).loadOlder(),
              child: const Text('Ver más'),
            ),
          );
        }
        if (!confirmedEmpty) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: status ?? const CustomerHistoryDownloadStatus.downloading(),
          );
        }
        return Column(
          children: [
            _buildEmptyState(
              icon: Icons.history_outlined,
              title: 'Sin actividad reciente',
              subtitle: 'Este cliente no tiene historial de visitas ni ventas.',
            ),
            if (status != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: status,
              ),
          ],
        );
      }
      final moreStored = records.length > limit;
      final moreOnServer = download.hasOlderPages && !download.isDownloading;
      return CustomerHistoryList(
        records: records.take(limit).toList(),
        containerLabels: containerLabels,
        now: ref.watch(clockProvider)(),
        onCancelSale: _cancelSale,
        onCancelPayment: _cancelPayment,
        onCancelRentalDelivery: _cancelRentalDelivery,
        status: status,
        onShowMore: moreStored || moreOnServer
            ? () {
                setState(() => _recordsLimit += customerRecordsPageSize);
                if (!moreStored) {
                  ref.read(downloadProvider.notifier).loadOlder();
                }
              }
            : null,
      );
    }

    return ref
        .watch(customerRecordsProvider((customerId: customer.id, limit: limit)))
        .when(
          skipLoadingOnReload: true,
          data: (records) {
            _shownRecords = records;
            return list(records);
          },
          loading: () => switch (_shownRecords) {
            final shown? => list(shown),
            null => const CustomerSectionSkeleton(padding: EdgeInsets.all(16)),
          },
          error: (_, _) => _buildEmptyState(
            icon: Icons.error_outline,
            title: 'No pudimos cargar el historial',
            subtitle: 'Volvé a abrir el perfil para reintentar.',
          ),
        );
  }

  /// Cancels an off-route sale of today, with the payments that settled it.
  Future<void> _cancelSale(String saleId) async {
    final confirmation = await confirmCancelSale(context);
    if (confirmation == null || !mounted) return;
    await runCancellation(
      context,
      () => ref
          .read(cancelSaleUseCaseProvider)
          .execute(saleId, reason: confirmation.reason),
      done: 'Venta anulada',
    );
  }

  /// Cancels an off-route payment of today that did not settle a sale.
  Future<void> _cancelPayment(String paymentId) async {
    final confirmation = await confirmCancelPayment(context);
    if (confirmation == null || !mounted) return;
    await runCancellation(
      context,
      () => ref
          .read(cancelPaymentUseCaseProvider)
          .execute(paymentId, reason: confirmation.reason),
      done: 'Cobro anulado',
    );
  }

  /// Cancels an off-route rental delivery of today: its units in favor and
  /// stock come back (S1).
  Future<void> _cancelRentalDelivery(String rentalDeliveryId) async {
    final confirmation = await confirmCancelRentalDelivery(context);
    if (confirmation == null || !mounted) return;
    await runCancellation(
      context,
      () => ref
          .read(cancelRentalDeliveryUseCaseProvider)
          .execute(rentalDeliveryId, reason: confirmation.reason),
      done: 'Entrega anulada',
    );
  }

  Widget _buildPreferencesTab(Customer customer) {
    return Container(
      padding: const EdgeInsets.all(16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.marilin.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: context.marilin.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.015),
              blurRadius: 8,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: CustomerPreferencesSection(customerId: customer.id),
      ),
    );
  }

  Widget _buildDatosTab(Customer customer) {
    return Container(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Card 1: Direcciones de entrega
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.marilin.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.marilin.border),
            ),
            child: CustomerAddressesSection(customerId: customer.id),
          ),

          const SizedBox(height: 16),

          // Card 2: Otros Datos
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: context.marilin.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: context.marilin.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.person_outline_rounded,
                      color: MarilinColors.brandBlue,
                      size: 20,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Datos de Cuenta',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: context.marilin.ink,
                      ),
                    ),
                  ],
                ),
                Divider(height: 24, color: context.marilin.border),
                _buildDataRow(
                  label: 'Teléfono',
                  value: customer.phone ?? 'No registrado',
                  icon: Icons.phone_android_rounded,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDataRow({
    required String label,
    required String value,
    required IconData icon,
    Color? valueColor,
  }) {
    return Row(
      children: [
        Icon(icon, size: 18, color: context.marilin.inkHint),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: context.marilin.inkHint,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: valueColor ?? context.marilin.ink,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// The "Corregir saldo" entry of a balance card: a 48dp icon button in
  /// its header.
  Widget _buildCorrectBalanceButton({
    required Color color,
    required VoidCallback onPressed,
  }) {
    return IconButton(
      tooltip: 'Corregir saldo',
      icon: const Icon(Icons.edit_outlined, size: 18),
      color: color,
      style: IconButton.styleFrom(
        minimumSize: const Size(48, 48),
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      onPressed: onPressed,
    );
  }

  /// The catalog type the customer holds first, else the first catalog
  /// type; the custody correction opens on it.
  String? _firstHeldContainerType(
    List<ContainerType> types,
    List<CustomerContainerBalance>? balances,
  ) {
    final custody = custodyByContainerType(
      balances ?? const <CustomerContainerBalance>[],
    );
    for (final type in types) {
      if ((custody[type.code] ?? 0) > 0) return type.code;
    }
    return types.isEmpty ? null : types.first.code;
  }

  /// One custody row per container type, with the count held of each.
  Widget _buildCustodyRows(
    List<ContainerType> containerTypes,
    Map<String, int> custody,
  ) {
    return Column(
      children: [
        for (final (index, type) in containerTypes.indexed) ...[
          if (index > 0) const SizedBox(height: 8),
          _buildProfileCustodyRow(
            glyph: ProductGlyph.resolve(code: type.code, label: type.label),
            label: type.label,
            count: custody[type.code] ?? 0,
          ),
        ],
      ],
    );
  }

  Widget _buildProfileCustodyRow({
    required ProductGlyph glyph,
    required String label,
    required int count,
  }) {
    final hasStock = count > 0;
    final color = hasStock ? MarilinColors.brandBlue : context.marilin.inkHint;

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: hasStock
                ? MarilinColors.brandBlue.withValues(alpha: 0.08)
                : context.marilin.fill,
            shape: BoxShape.circle,
          ),
          child: ProductGlyphIcon(glyph, size: 14, color: color),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: hasStock ? context.marilin.ink : context.marilin.textMuted,
            ),
          ),
        ),
        Text(
          '$count',
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w900,
            color: color,
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState({
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: context.marilin.lineStrong),
          const SizedBox(height: 16),
          Text(
            title,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: context.marilin.ink,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: context.marilin.textMuted),
          ),
        ],
      ),
    );
  }
}

/// The profile while the customer loads: header, balance cards and a few
/// rows in the places they take once loaded.
class _ProfileSkeleton extends StatelessWidget {
  const _ProfileSkeleton();

  @override
  Widget build(BuildContext context) {
    return LoadingSkeleton(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        children: const [
          Row(
            children: [
              Bone.circle(size: 56),
              SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Bone.text(words: 2, fontSize: 20),
                    SizedBox(height: 8),
                    Bone.text(words: 4, fontSize: 13),
                  ],
                ),
              ),
            ],
          ),
          SizedBox(height: 20),
          Row(
            children: [
              Expanded(child: Bone(height: 72, borderRadius: _cardRadius)),
              SizedBox(width: 12),
              Expanded(child: Bone(height: 72, borderRadius: _cardRadius)),
            ],
          ),
          SizedBox(height: 20),
          SkeletonRow(),
          SizedBox(height: 12),
          SkeletonRow(),
          SizedBox(height: 12),
          SkeletonRow(),
        ],
      ),
    );
  }

  static const _cardRadius = BorderRadius.all(Radius.circular(16));
}
