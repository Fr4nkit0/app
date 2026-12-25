import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/navigation/root_shell.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/widgets/error_state.dart';
import 'package:app/core/widgets/neighborhood_picker.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/customers/presentation/screens/create_customer_screens.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/customers/presentation/widgets/new_customer_button.dart';
import 'package:app/features/folders/domain/folders_failure.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/folders/domain/models/folder_filter.dart';
import 'package:app/features/folders/presentation/providers/folders_providers.dart';
import 'package:app/features/folders/presentation/widgets/folder_day_list.dart';
import 'package:app/features/folders/presentation/widgets/folder_day_selector.dart';
import 'package:app/features/folders/presentation/widgets/folder_filter_bar.dart';
import 'package:app/features/folders/presentation/widgets/folder_header.dart';
import 'package:app/features/rentals/domain/rental_summary.dart';
import 'package:app/features/rentals/presentation/providers/rental_providers.dart';
import 'package:app/features/sync/presentation/widgets/sync_status_button_container.dart';

/// The Carpetas tab (S6): the driver's weekly folders, a weekday at a time,
/// in the server's route order. Shows the cached snapshot and downloads a
/// new one on open and on pull to refresh.
class FoldersScreen extends ConsumerStatefulWidget {
  const FoldersScreen({super.key});

  @override
  ConsumerState<FoldersScreen> createState() => _FoldersScreenState();
}

class _FoldersScreenState extends ConsumerState<FoldersScreen> {
  late int _day;

  /// The date [_day] was chosen on: the screen lives the whole session, so
  /// once the date changes the tab opens on the new today again.
  late DateTime _dayChosenOn;

  /// Whether the tab was showing at the last check.
  bool _active = false;

  /// The search and neighborhood over the shown day (S12); kept across
  /// days, except a neighborhood the new day does not have.
  FolderFilter _filter = FolderFilter.none;
  final _searchController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _startOnToday();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _selectDay(int day, FolderSnapshot folders) => setState(() {
    _day = day;
    _filter = _filter.forCustomers(folders.customersOf(day));
  });

  void _setQuery(String query) =>
      setState(() => _filter = _filter.withQuery(query));

  void _setNeighborhood(String? neighborhood) =>
      setState(() => _filter = _filter.withNeighborhood(neighborhood));

  void _clearQuery() {
    _searchController.clear();
    _setQuery('');
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() => _filter = FolderFilter.none);
  }

  Future<void> _pickNeighborhood(List<FolderCustomer> customers) async {
    FocusScope.of(context).unfocus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: NeighborhoodPicker(
          options: [
            for (final n in FolderNeighborhood.of(customers))
              NeighborhoodOption(n.name, n.customerCount),
          ],
          selected: _filter.neighborhood,
          countLabel: (count) => count == 1 ? '1 cliente' : '$count clientes',
          emptyMessage: 'Los clientes de este día no tienen barrio cargado.',
          onSelected: (neighborhood) {
            _setNeighborhood(neighborhood);
            Navigator.of(sheetContext).pop();
          },
        ),
      ),
    );
  }

  void _startOnToday() {
    final now = ref.read(clockProvider)();
    _day = folderDayOf(now);
    _dayChosenOn = DateUtils.dateOnly(now);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Downloads each time the tab opens.
    final active = RootShellTab.isActiveAt(context);
    if (active && !_active) {
      final today = DateUtils.dateOnly(ref.read(clockProvider)());
      if (today != _dayChosenOn) _startOnToday();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refresh();
      });
    }
    _active = active;
  }

  Future<void> _refresh() =>
      ref.read(foldersRefreshProvider.notifier).refresh();

  void _openCustomer(FolderCustomer customer) {
    final localId = customer.localCustomerId;
    if (localId == null) {
      TopToast.showWarning(
        context,
        'Este cliente todavía no está en el teléfono. '
        'Sincronizá y probá de nuevo.',
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CustomerProfileScreen(customerId: localId),
      ),
    );
  }

  void _openNewCustomer() => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => const CreateCustomerScreen()));

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(folderSnapshotProvider);
    final refresh = ref.watch(foldersRefreshProvider);
    final folders = snapshot.value;

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Like Ruta's (S14); the filter bar is the only search (L22).
            FolderHeader(
              syncControl: const SyncStatusButtonContainer(),
              dayOfWeek: folders == null ? null : _day,
              count: folders?.customersOf(_day).length,
            ),
            Expanded(
              child: switch ((snapshot.value, snapshot.hasValue)) {
                (final FolderSnapshot folders, _) => _folders(folders, refresh),
                // Nothing cached and the first download failed.
                (null, true) when refresh.hasError && !refresh.isLoading =>
                  ErrorState(
                    title: 'No pudimos cargar tus carpetas',
                    message: foldersFailureMessage(refresh.error!),
                    onRetry: _refresh,
                  ),
                _ when snapshot.hasError => ErrorState(
                  title: 'No pudimos cargar tus carpetas',
                  message: unavailableFoldersMessage,
                  onRetry: () => ref.invalidate(folderSnapshotProvider),
                ),
                _ => const Center(child: CircularProgressIndicator()),
              },
            ),
          ],
        ),
      ),
      floatingActionButton: NewCustomerButton(onTap: _openNewCustomer),
    );
  }

  /// The rental summary of a folder customer on the device, the same one
  /// the Ruta card shows (S13): null without an active rental, while it
  /// loads or for a customer not downloaded yet. One query serves all days.
  String? Function(FolderCustomer) _rentalSummaryOf() {
    final units = ref.watch(activeRentalUnitsProvider).value ?? const {};
    return (customer) => switch (units[customer.localCustomerId]) {
      final u? => rentalSummaryText(units: u, debt: customer.debtAmount),
      null => null,
    };
  }

  Widget _folders(FolderSnapshot folders, AsyncValue<void> refresh) {
    final now = ref.read(clockProvider)();
    final customers = folders.customersOf(_day);
    final visible = _filter.apply(customers);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(13, 12, 13, 4),
          child: FolderDaySelector(
            selected: _day,
            counts: {
              for (final day in folderWeekdays)
                day: folders.customersOf(day).length,
            },
            today: now.weekday == DateTime.sunday ? null : now.weekday,
            onSelected: (day) => _selectDay(day, folders),
          ),
        ),
        FolderRefreshStatus(
          refreshing: refresh.isLoading,
          errorMessage: refresh.hasError && !refresh.isLoading
              ? foldersFailureMessage(refresh.error!)
              : null,
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: FolderFilterBar(
            controller: _searchController,
            neighborhood: _filter.neighborhood,
            shownCount: visible.length,
            totalCount: customers.length,
            onQueryChanged: _setQuery,
            onClearQuery: _clearQuery,
            onPickNeighborhood: () => _pickNeighborhood(customers),
            onClearNeighborhood: () => _setNeighborhood(null),
            onClearAll: _clearFilters,
          ),
        ),
        Expanded(
          child: FolderDayList(
            dayOfWeek: _day,
            customers: visible,
            filtering: _filter.isActive,
            onClearFilters: _clearFilters,
            onCustomerTap: _openCustomer,
            onRefresh: _refresh,
            rentalSummaryOf: _rentalSummaryOf(),
          ),
        ),
      ],
    );
  }
}
