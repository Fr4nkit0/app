import 'dart:async';

import 'package:app/core/utils/money_formatter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/core/theme/marilin_motion.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/error_state.dart';
import 'package:app/core/widgets/motion/loading_skeleton.dart';
import 'package:app/core/widgets/motion/pressable.dart';
import 'package:app/core/theme/sales_tokens.dart';
import 'package:app/core/widgets/screen_header.dart';
import 'package:app/core/widgets/core_search_bar.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/rentals/presentation/widgets/sale_units_in_favor_banner.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/customers/presentation/screens/create_customer_screens.dart';
import 'package:app/features/customers/presentation/widgets/customer_list_tile.dart';
import 'package:app/features/customers/presentation/providers/customer_agreements_provider.dart';
import 'package:app/features/customers/presentation/widgets/customer_agreements_tab.dart';
import 'package:app/features/customers/presentation/widgets/new_agreement_sheet.dart';
import 'package:app/features/customers/presentation/widgets/new_customer_button.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/sales/domain/models/sale_draft_state.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/products/presentation/providers/product_list_provider.dart';
import 'package:app/features/sales/presentation/providers/sale_draft_provider.dart';
import 'package:app/features/sales/presentation/screens/sale_step3_screen.dart';
import 'package:app/features/sales/presentation/widgets/discard_sale_dialog.dart';
import 'package:app/features/sales/presentation/widgets/product_quantity_row.dart';
import 'package:app/features/sales/presentation/widgets/sale_bottle_debt_callout.dart';
import 'package:app/core/widgets/core_horizontal_stepper.dart';

class SaleStep1Screen extends ConsumerStatefulWidget {
  const SaleStep1Screen({super.key});

  @override
  ConsumerState<SaleStep1Screen> createState() => _SaleStep1ScreenState();
}

class _SaleStep1ScreenState extends ConsumerState<SaleStep1Screen> {
  final _searchController = TextEditingController();
  String _query = '';

  /// Opened above another screen (a visit or a customer profile), not as
  /// the Venta tab. Its sale belongs to that screen and ends with it.
  bool _pushed = false;

  /// Kept for [dispose], where ref can no longer be read.
  late final SaleDraft _draft;

  @override
  void initState() {
    super.initState();
    _draft = ref.read(saleDraftProvider.notifier);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _pushed = !(ModalRoute.of(context)?.isFirst ?? true);
  }

  @override
  void dispose() {
    _searchController.dispose();
    // A pushed sale must not reach the Venta tab once its screen is gone.
    // Deferred: providers cannot change while the tree is finalized.
    if (_pushed) Future.microtask(_draft.reset);
    super.dispose();
  }

  /// A pushed sale with products asks before it is thrown away.
  Future<void> _onPopBlocked() async {
    final discard = await confirmDiscardSale(context);
    if (!discard || !mounted) return;
    Navigator.of(context).pop();
  }

  // ─── Habitual order apply ──────────────────────────────────────────────────

  void _onApplyHabitual(Customer customer, List<Product> products) {
    String norm(String s) => s.toLowerCase().trim();

    for (final label in customer.productLabels) {
      // Exact match first, then substring fallback (bidirectional)
      final match =
          products.where((p) => norm(p.name) == norm(label)).firstOrNull ??
          products
              .where(
                (p) =>
                    norm(p.name).contains(norm(label)) ||
                    norm(label).contains(norm(p.name)),
              )
              .firstOrNull;

      if (match != null) {
        ref
            .read(saleDraftProvider.notifier)
            .setQuantity(SaleItem(product: match, quantity: 0), 1);
      }
      // unmatched labels are silently ignored (REQ-S1-04b)
    }
  }

  // ─── Navigation ───────────────────────────────────────────────────────────

  void _goToCobro() {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const SaleStep3Screen()));
  }

  @override
  Widget build(BuildContext context) {
    final draft = ref.watch(saleDraftProvider);
    final customer = draft.customer;
    final inSelectedMode = customer != null;

    // 3-state CTA logic
    final String ctaLabel;
    final VoidCallback? ctaAction;
    if (customer == null) {
      ctaLabel = 'Seleccioná un cliente';
      ctaAction = null;
    } else if (draft.items.isEmpty) {
      ctaLabel = 'Agregá productos';
      ctaAction = null;
    } else {
      ctaLabel = 'Continuar al cobro';
      ctaAction = draft.canProceedToStep3 ? _goToCobro : null;
    }

    final bottomInset = MediaQuery.of(context).viewPadding.bottom;

    return PopScope(
      canPop: !_pushed || !draft.needsDiscardConfirmation,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onPopBlocked();
      },
      child: Scaffold(
        primary: false,
        backgroundColor: context.marilin.scaffoldMuted,
        body: Column(
          children: [
            Expanded(
              child: SafeArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ScreenHeader(
                      title: 'Nueva Venta',
                      subtitle: inSelectedMode
                          ? 'Elegí los productos de la venta'
                          : 'Elegí el cliente para registrar la venta',
                      onBackPressed: _pushed
                          ? () => Navigator.of(context).maybePop()
                          : null,
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      child: CoreHorizontalStepper(
                        steps: ['Pedido', 'Cobro'],
                        stepDescriptions: [
                          'Elegir productos',
                          'Registrar pago',
                        ],
                        layoutRow: true,
                        currentStep: 0,
                      ),
                    ),
                    const SizedBox(height: 12),
                    // ── Mode-based content ─────────────────────────────────────
                    Expanded(
                      child: inSelectedMode
                          ? _SelectedMode(
                              customer: customer,
                              onChangeCustomer: () {
                                ref
                                    .read(saleDraftProvider.notifier)
                                    .clearCustomer();
                                setState(() {
                                  _query = '';
                                  _searchController.clear();
                                });
                              },
                              onApplyHabitual: _onApplyHabitual,
                            )
                          : _SearchMode(
                              controller: _searchController,
                              query: _query,
                              onQueryChanged: (q) => setState(() => _query = q),
                              onSelectCustomer: (c) => ref
                                  .read(saleDraftProvider.notifier)
                                  .selectCustomer(c),
                              onNewCustomer: () async {
                                final created = await Navigator.of(context)
                                    .push<Customer>(
                                      MaterialPageRoute(
                                        builder: (_) =>
                                            const CreateCustomerScreen(),
                                      ),
                                    );
                                // The new customer is selected so the sale goes
                                // straight to picking products.
                                if (created != null) {
                                  ref
                                      .read(saleDraftProvider.notifier)
                                      .selectCustomer(created);
                                }
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
            _StickyFooter(draft: draft, label: ctaLabel, onTap: ctaAction),
            SizedBox(height: bottomInset),
          ],
        ),
      ),
    );
  }
}

// ─── SEARCH MODE ──────────────────────────────────────────────────────────────

/// Picks the sale's customer from the same paged search as Clientes.
class _SearchMode extends ConsumerStatefulWidget {
  const _SearchMode({
    required this.controller,
    required this.query,
    required this.onQueryChanged,
    required this.onSelectCustomer,
    required this.onNewCustomer,
  });

  final TextEditingController controller;
  final String query;
  final ValueChanged<String> onQueryChanged;
  final ValueChanged<Customer> onSelectCustomer;
  final VoidCallback onNewCustomer;

  @override
  ConsumerState<_SearchMode> createState() => _SearchModeState();
}

class _SearchModeState extends ConsumerState<_SearchMode> {
  /// How close to the end of the list the next page is asked for.
  static const double _loadMoreExtent = 300;

  final _scrollController = ScrollController();
  Timer? _debounceTimer;

  PaginatedCustomerList get _list =>
      ref.read(customerPickerListProvider.notifier);

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_loadMoreIfNearEnd);
    // Opens on whatever the search field holds, so the list always matches
    // the text the driver sees.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _list.setSearchQuery(widget.controller.text);
    });
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  /// Asks for the next page near the end of the list, or right away while
  /// the shown customers do not fill the screen.
  void _loadMoreIfNearEnd() {
    if (!_scrollController.hasClients) return;
    final state = ref.read(customerPickerListProvider);
    if (state.isLoading || state.hasReachedMax) return;
    if (_scrollController.position.extentAfter < _loadMoreExtent) {
      _list.loadNextPage();
    }
  }

  void _onChanged(String query) {
    widget.onQueryChanged(query);
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) _list.setSearchQuery(query);
    });
  }

  void _onClear() {
    _debounceTimer?.cancel();
    widget.controller.clear();
    widget.onQueryChanged('');
    _list.setSearchQuery('');
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(customerPickerListProvider);
    final selected = ref.watch(saleDraftProvider.select((s) => s.customer));
    // A page that lands may still leave the screen unfilled.
    ref.listen(customerPickerListProvider, (_, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadMoreIfNearEnd();
      });
    });

    final Widget body;
    if (state.loadFailed && state.customers.isEmpty) {
      body = ErrorState(
        title: 'No pudimos cargar los clientes',
        message:
            'Revisá la conexión y reintentá. '
            'Lo que ya cargaste sigue guardado en el teléfono.',
        onRetry: _list.refresh,
      );
    } else if (state.searchQuery.isNotEmpty &&
        state.customers.isEmpty &&
        state.hasReachedMax) {
      body = _EmptyState(query: state.searchQuery);
    } else if (state.isLoading && state.customers.isEmpty) {
      // The first page: a skeleton of the list. Later pages keep the small
      // spinner at the end of the list.
      body = const SkeletonListPlaceholder(
        padding: EdgeInsets.fromLTRB(20, 8, 20, 100),
      );
    } else {
      final customers = state.customers;
      final showLoader = state.isLoading;
      body = ListView.builder(
        controller: _scrollController,
        padding: const EdgeInsets.only(bottom: 100),
        itemCount: 1 + customers.length + (showLoader ? 1 : 0),
        itemBuilder: (context, index) {
          if (index == 0) return const _SectionHeader('Todos los clientes');
          final i = index - 1;
          if (i < customers.length) {
            final c = customers[i];
            return CustomerListTile(
              customer: c,
              selectable: true,
              selected: selected?.id == c.id,
              onTap: () => widget.onSelectCustomer(c),
            );
          }
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(child: CircularProgressIndicator()),
          );
        },
      );
    }

    return Column(
      children: [
        // Search bar + new customer button
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Row(
            children: [
              Expanded(
                child: CoreSearchBar(
                  controller: widget.controller,
                  onChanged: _onChanged,
                  hintText: 'Buscar por nombre, dirección...',
                  focusedBorderColor: Theme.of(
                    context,
                  ).extension<SalesTokens>()!.primary,
                  onClear: widget.query.isNotEmpty ? _onClear : null,
                ),
              ),
              const SizedBox(width: 10),
              NewCustomerButton(onTap: widget.onNewCustomer),
            ],
          ),
        ),
        Expanded(child: body),
      ],
    );
  }
}

// ─── SELECTED MODE ────────────────────────────────────────────────────────────

class _SelectedMode extends ConsumerWidget {
  const _SelectedMode({
    required this.customer,
    required this.onChangeCustomer,
    required this.onApplyHabitual,
  });

  final Customer customer;
  final VoidCallback onChangeCustomer;
  final void Function(Customer, List<Product>) onApplyHabitual;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = Theme.of(context).extension<SalesTokens>()!;
    // Priced for this customer: agreement in force, else list price.
    final productsAsync = ref.watch(customerProductListProvider(customer.id));
    // Agreements behind the prices, to change or delete them from the sale.
    final agreements =
        ref.watch(customerAgreementsProvider(customer.id)).value ?? const [];
    // An agreement created, changed or deleted from here applies to the
    // lines already loaded.
    ref.listen(customerProductListProvider(customer.id), (_, next) {
      final products = next.value;
      if (products != null) {
        ref.read(saleDraftProvider.notifier).repriceItems(products);
      }
    });

    final draft = ref.watch(saleDraftProvider);
    final isFromRouteStop = draft.visitId != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // ── Client chip + "Cambiar" action ────────────────────────────
        Container(
          margin: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: tokens.primary.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: tokens.primary.withValues(alpha: 0.25)),
          ),
          child: Row(
            children: [
              Icon(Icons.person_outline, size: 16, color: tokens.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  customer.name,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (!isFromRouteStop)
                TextButton(
                  onPressed: onChangeCustomer,
                  style: TextButton.styleFrom(
                    foregroundColor: tokens.primary,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text(
                    'Cambiar',
                    style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                  ),
                ),
            ],
          ),
        ),
        // ── Product list ───────────────────────────────────────────────
        Expanded(
          child: productsAsync.when(
            data: (products) => ListView(
              padding: const EdgeInsets.only(bottom: 100),
              children: [
                // Habitual order card
                if (customer.productLabels.isNotEmpty)
                  _HabitualOrderCard(
                    labels: customer.productLabels,
                    onApply: () => onApplyHabitual(customer, products),
                  ),
                // Units in favor go as a rental delivery, not a sale (S10).
                SaleUnitsInFavorBanner(customerId: customer.id),
                // Past the units in favor the customer is left owing
                // bidones (S6, field-test-8).
                if (unitsOwedTotal(draft) > 0)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                    child: SaleBottleDebtCallout(units: unitsOwedTotal(draft)),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 8, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'PRODUCTOS',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: context.marilin.textMuted,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      // Agrees a price without leaving the sale.
                      TextButton.icon(
                        onPressed: () =>
                            showNewAgreementSheet(context, customer.id),
                        style: TextButton.styleFrom(
                          foregroundColor: tokens.primary,
                          minimumSize: const Size(48, 48),
                        ),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text(
                          'Nuevo acuerdo',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                ...products.map((p) {
                  final qty =
                      draft.items
                          .where((i) => i.product.id == p.id)
                          .map((i) => i.quantity)
                          .firstOrNull ??
                      0;
                  final agreement = agreements
                      .where((a) => a.id == p.agreementUuid)
                      .firstOrNull;
                  return ProductQuantityRow(
                    product: p,
                    quantity: qty,
                    onEditAgreement: agreement == null
                        ? null
                        : () => showNewAgreementSheet(
                            context,
                            customer.id,
                            initial: agreement,
                          ),
                    onDeleteAgreement: agreement == null
                        ? null
                        : () => deleteAgreement(context, ref, agreement),
                    onIncrement: () => ref
                        .read(saleDraftProvider.notifier)
                        .setQuantity(
                          SaleItem(product: p, quantity: 0),
                          qty + 1,
                        ),
                    onDecrement: () => ref
                        .read(saleDraftProvider.notifier)
                        .setQuantity(
                          SaleItem(product: p, quantity: 0),
                          qty - 1,
                        ),
                    onQuantitySubmitted: (value) => ref
                        .read(saleDraftProvider.notifier)
                        .setQuantity(SaleItem(product: p, quantity: 0), value),
                  );
                }),
              ],
            ),
            loading: () => const _ProductListSkeleton(),
            error: (e, _) => ErrorState(
              title: 'No pudimos cargar los productos',
              message:
                  'Revisá la conexión y reintentá. '
                  'Lo que ya cargaste sigue guardado en el teléfono.',
              onRetry: () =>
                  ref.invalidate(customerProductListProvider(customer.id)),
            ),
          ),
        ),
      ],
    );
  }
}

// ─── Product list skeleton ────────────────────────────────────────────────────

/// The product rows' shape while the customer's prices load.
class _ProductListSkeleton extends StatelessWidget {
  const _ProductListSkeleton();

  static const _placeholders = [
    Product(
      id: 'placeholder-1',
      name: 'Bidón 20 litros',
      unitLabel: 'u',
      price: 0,
    ),
    Product(
      id: 'placeholder-2',
      name: 'Sifón de soda',
      unitLabel: 'u',
      price: 0,
    ),
    Product(
      id: 'placeholder-3',
      name: 'Agua mineral',
      unitLabel: 'u',
      price: 0,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return LoadingSkeleton(
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.only(top: 8),
        children: [
          for (final product in _placeholders)
            ProductQuantityRow(
              product: product,
              quantity: 0,
              onIncrement: () {},
              onDecrement: () {},
            ),
        ],
      ),
    );
  }
}

// ─── Habitual order card ──────────────────────────────────────────────────────

class _HabitualOrderCard extends StatelessWidget {
  const _HabitualOrderCard({required this.labels, required this.onApply});

  final List<String> labels;
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).extension<SalesTokens>()!.primary;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: primary.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: primary.withValues(alpha: 0.2)),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.history, size: 18, color: primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Pedido habitual',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    color: primary,
                  ),
                ),
                Text(
                  labels.join(' · '),
                  style: TextStyle(
                    fontSize: 12,
                    color: context.marilin.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: onApply,
            style: TextButton.styleFrom(
              foregroundColor: primary,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: const Text(
              'Usar',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Empty state ──────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.query});

  final String query;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.search_off, size: 48, color: context.marilin.lineStrong),
          const SizedBox(height: 16),
          Text(
            'Sin resultados para "$query"',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: context.marilin.inkSecondary,
              fontSize: 15,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            '¿Buscás por número de cliente o dirección?',
            style: TextStyle(color: context.marilin.inkHint, fontSize: 13),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
// ─── Section header ───────────────────────────────────────────────────────────

class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 6),
      child: Text(
        label.toUpperCase(),
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: context.marilin.textMuted,
          letterSpacing: 0.8,
        ),
      ),
    );
  }
}

// ─── Sticky footer (strongly typed — satisfies REQ-QW-02) ────────────────────

class _StickyFooter extends StatelessWidget {
  const _StickyFooter({
    required this.draft,
    required this.label,
    required this.onTap,
  });

  final SaleDraftState draft;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<SalesTokens>()!;
    final enabled = onTap != null;
    return Container(
      decoration: BoxDecoration(
        color: context.marilin.surface,
        border: Border(
          top: BorderSide(color: context.marilin.border, width: 1),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Show total summary when items present
          if (draft.items.isNotEmpty) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  '${draft.items.length} producto${draft.items.length != 1 ? 's' : ''}',
                  style: TextStyle(
                    color: context.marilin.textMuted,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'Total: ${formatMoney(draft.total)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w900,
                    color: tokens.primary,
                    fontSize: 18,
                    fontFeatures: tokens.tabularStyle.fontFeatures,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          // A disabled button does not react to the press.
          Pressable(
            scale: enabled ? MarilinMotion.pressedScale : 1,
            child: AnimatedContainer(
              duration: MarilinMotion.resolve(context, MarilinMotion.short),
              curve: MarilinMotion.standard,
              width: double.infinity,
              height: 56,
              child: FilledButton(
                onPressed: onTap,
                // Disabled colors come from the theme: a visible, inactive shape.
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 56),
                  elevation: enabled ? 4 : 0,
                  shadowColor: tokens.primary.withValues(alpha: 0.4),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: AnimatedSwitcher(
                  duration: MarilinMotion.resolve(context, MarilinMotion.short),
                  switchInCurve: MarilinMotion.enter,
                  switchOutCurve: MarilinMotion.exit,
                  child: Text(
                    label,
                    key: ValueKey(label),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      fontSize: 16,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
