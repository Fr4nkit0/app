import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/presentation/failure_message.dart';
import 'package:app/core/widgets/core_search_bar.dart';
import 'package:app/core/widgets/empty_state.dart';
import 'package:app/core/widgets/error_state.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/presentation/providers/customer_count_provider.dart';
import 'package:app/features/customers/presentation/widgets/route_visit_choice.dart';
import 'package:app/features/route/domain/usecases/visit_now.usecase.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/route/presentation/widgets/add_stop_customer_tile.dart';
import 'package:app/features/visits/presentation/screens/visit_screen.dart';

/// "Sumar parada" (S4): the driver searches an existing customer and visits
/// it now, as the profile's "Visitar ahora" does (S3): its stop of today
/// when it has one, else a new stop on today's route.
class AddStopScreen extends ConsumerStatefulWidget {
  const AddStopScreen({super.key});

  static const searchFieldKey = Key('add-stop-search-field');

  /// The key of the tile of the customer [customerId].
  static Key tileKeyOf(String customerId) => ValueKey('add-stop-$customerId');

  @override
  ConsumerState<AddStopScreen> createState() => _AddStopScreenState();
}

class _AddStopScreenState extends ConsumerState<AddStopScreen> {
  /// How close to the end of the list the next page is asked for.
  static const double _loadMoreExtent = 300;

  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounceTimer;

  /// A visit is being opened: further taps are ignored, so a double tap
  /// never adds the customer twice.
  bool _visiting = false;

  PaginatedCustomerList get _list =>
      ref.read(addStopCustomerListProvider.notifier);

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_loadMoreIfNearEnd);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _list.setSearchQuery('');
    });
  }

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _loadMoreIfNearEnd() {
    if (!_scrollController.hasClients) return;
    final state = ref.read(addStopCustomerListProvider);
    if (state.isLoading || state.hasReachedMax) return;
    if (_scrollController.position.extentAfter < _loadMoreExtent) {
      _list.loadNextPage();
    }
  }

  void _onQueryChanged(String query) {
    setState(() {}); // Shows or hides the clear button.
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 400), () {
      if (mounted) _list.setSearchQuery(query);
    });
  }

  void _onClear() {
    _debounceTimer?.cancel();
    _searchController.clear();
    setState(() {});
    _list.setSearchQuery('');
  }

  Future<void> _visit(Customer customer) async {
    if (_visiting) return;
    setState(() => _visiting = true);
    try {
      final result = await ref
          .read(visitNowUseCaseProvider)
          .execute(customer.id);
      if (!mounted) return;
      switch (result) {
        case VisitNowExistingStop(:final stopId) ||
            VisitNowAddedStop(:final stopId):
          // Back from the visit goes to Ruta, not to the search.
          await Navigator.of(context).pushReplacement(
            MaterialPageRoute<void>(
              builder: (_) => VisitScreen(stopId: stopId),
            ),
          );
          return;
        case VisitNowNoRouteToday():
          TopToast.showError(context, RouteVisitChoice.noRouteToday);
      }
    } catch (e) {
      if (!mounted) return;
      TopToast.showError(
        context,
        failureMessage(e, fallback: 'No se pudo sumar a la ruta. Reintentá.'),
      );
    }
    if (mounted) setState(() => _visiting = false);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(addStopCustomerListProvider);
    final todayCustomerIds = {
      for (final stop in ref.watch(routeAllStopsProvider).value ?? const [])
        stop.customer.id,
    };
    // A page that lands may still leave the screen unfilled.
    ref.listen(addStopCustomerListProvider, (_, _) {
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
    } else if (state.customers.isEmpty && state.hasReachedMax) {
      body = EmptyState(
        icon: Icons.search_off_outlined,
        title: 'Ningún cliente coincide',
        message: state.searchQuery.isEmpty
            ? 'Todavía no tenés clientes cargados.'
            : 'Probá con otro nombre, número o dirección.',
      );
    } else {
      final customers = state.customers;
      body = ListView.builder(
        controller: _scrollController,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.only(bottom: 24),
        itemCount: customers.length + (state.isLoading ? 1 : 0),
        itemBuilder: (context, i) {
          if (i >= customers.length) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          final customer = customers[i];
          return AddStopCustomerTile(
            key: AddStopScreen.tileKeyOf(customer.id),
            customer: customer,
            onRouteToday: todayCustomerIds.contains(customer.id),
            onTap: _visiting ? null : () => _visit(customer),
          );
        },
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Sumar parada')),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: CoreSearchBar(
                key: AddStopScreen.searchFieldKey,
                controller: _searchController,
                hintText: 'Nombre, número o dirección',
                onChanged: _onQueryChanged,
                onClear: _searchController.text.isNotEmpty ? _onClear : null,
              ),
            ),
            Expanded(child: body),
          ],
        ),
      ),
    );
  }
}
