import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/core/widgets/empty_state.dart';
import 'package:app/core/widgets/motion/appear.dart';
import 'package:app/core/widgets/motion/loading_skeleton.dart';
import 'package:app/core/widgets/screen_header.dart';
import 'package:app/core/widgets/core_search_bar.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/customers/presentation/screens/create_customer_screens.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/customers/presentation/widgets/customer_list_tile.dart';
import 'package:app/features/customers/presentation/widgets/new_customer_button.dart';

class CustomerListScreen extends ConsumerStatefulWidget {
  const CustomerListScreen({super.key});

  @override
  ConsumerState<CustomerListScreen> createState() => _CustomerListScreenState();
}

class _CustomerListScreenState extends ConsumerState<CustomerListScreen> {
  final _searchController = TextEditingController();
  final ScrollController _controller = ScrollController();
  Timer? _debounceTimer;

  /// True once the first customer cards were built: cards built later
  /// (scrolled into view, a new page) show at once instead of re-entering.
  bool _customersEntered = false;

  @override
  void initState() {
    super.initState();
    // Load first page when screen opens
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(paginatedCustomerListProvider.notifier).loadNextPage();
    });
    _controller.addListener(() {
      final state = ref.read(paginatedCustomerListProvider);

      if (_controller.position.extentAfter < 300 &&
          !state.isLoading &&
          !state.hasReachedMax) {
        ref.read(paginatedCustomerListProvider.notifier).loadNextPage();
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _controller.dispose();
    _debounceTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(paginatedCustomerListProvider);
    if (!_customersEntered && state.customers.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _customersEntered = true,
      );
    }

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ScreenHeader(
              title: 'Clientes',
              subtitle: 'Gestioná tus clientes y ventas',
              // Opened from the Carpetas search (S6): a way back to it.
              onBackPressed: Navigator.of(context).canPop()
                  ? () => Navigator.of(context).pop()
                  : null,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: CoreSearchBar(
                controller: _searchController,
                hintText: 'Nombre, teléfono o dirección',
                onChanged: (q) {
                  _debounceTimer?.cancel();
                  _debounceTimer = Timer(const Duration(milliseconds: 400), () {
                    ref
                        .read(paginatedCustomerListProvider.notifier)
                        .setSearchQuery(q);
                  });
                },
              ),
            ),
            Expanded(
              child: state.customers.isEmpty && !state.isLoading
                  ? const EmptyState(
                      icon: Icons.people_outline,
                      title: 'Sin clientes',
                      message: 'Tocá el botón para agregar el primero.',
                    )
                  : state.customers.isEmpty
                  ? const SkeletonListPlaceholder(
                      padding: EdgeInsets.fromLTRB(16, 6, 16, 96),
                      rows: 8,
                    )
                  : RefreshIndicator(
                      onRefresh: () async {
                        await ref
                            .read(paginatedCustomerListProvider.notifier)
                            .refresh();
                      },
                      child: ListView.builder(
                        controller: _controller,
                        padding: const EdgeInsets.only(bottom: 96),
                        itemCount:
                            state.customers.length +
                            (state.hasReachedMax ? 0 : 1),
                        itemBuilder: (context, index) {
                          if (index < state.customers.length) {
                            final customer = state.customers[index];
                            return Appear(
                              index: index,
                              // Read when each card is built, not when the
                              // list is: later cards show at once.
                              enabled: !_customersEntered,
                              child: CustomerListTile(
                                customer: customer,
                                onTap: () => Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => CustomerProfileScreen(
                                      customerId: customer.id,
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }

                          // Loader at the bottom
                          return _buildLoader(state);
                        },
                      ),
                    ),
            ),
          ],
        ),
      ),
      floatingActionButton: NewCustomerButton(
        onTap: () async {
          await Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const CreateCustomerScreen()),
          );
          // Recargar la lista al volver de crear un cliente
          if (mounted) {
            ref.read(paginatedCustomerListProvider.notifier).refresh();
          }
        },
      ),
    );
  }

  Widget _buildLoader(PaginatedCustomerListState state) {
    // 1. A page is loading: a placeholder card where the next one goes.
    if (state.isLoading) return const _NextPageSkeleton();

    // 2. Si llegamos al final, mostrar botón de actualizar
    if (state.hasReachedMax) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: TextButton.icon(
            onPressed: () =>
                ref.read(paginatedCustomerListProvider.notifier).refresh(),
            icon: const Icon(Icons.refresh),
            label: const Text('Actualizar lista'),
          ),
        ),
      );
    }

    // 3. Si no llegó al final, cargar más página automáticamente
    // Usamos addPostFrameCallback para evitar modificar el estado durante el build
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(paginatedCustomerListProvider.notifier).loadNextPage();
    });

    return const _NextPageSkeleton();
  }
}

/// Placeholder card at the end of the list while the next page loads.
class _NextPageSkeleton extends StatelessWidget {
  const _NextPageSkeleton();

  @override
  Widget build(BuildContext context) {
    return const LoadingSkeleton(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: SkeletonRow(),
      ),
    );
  }
}
