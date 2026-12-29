import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/presentation/providers/customer_repository_provider.dart';

/// Watches a single listed customer by ID, reading only that customer.
final customerByIdProvider = StreamProvider.family<Customer?, String>(
  (ref, id) => ref.watch(customerRepositoryProvider).watchCustomer(id),
);

// ─── Pagination ──────────────────────────────────────────────────────────────

class PaginatedCustomerListState {
  final List<Customer> customers;
  final int currentPage;
  final bool hasReachedMax;
  final bool isLoading;
  final String searchQuery;

  /// The last read failed; what was already shown stays.
  final bool loadFailed;

  PaginatedCustomerListState({
    this.customers = const [],
    this.currentPage = 0,
    this.hasReachedMax = false,
    this.isLoading = false,
    this.searchQuery = '',
    this.loadFailed = false,
  });

  PaginatedCustomerListState copyWith({
    List<Customer>? customers,
    int? currentPage,
    bool? hasReachedMax,
    bool? isLoading,
    String? searchQuery,
    bool? loadFailed,
  }) {
    return PaginatedCustomerListState(
      customers: customers ?? this.customers,
      currentPage: currentPage ?? this.currentPage,
      hasReachedMax: hasReachedMax ?? this.hasReachedMax,
      isLoading: isLoading ?? this.isLoading,
      searchQuery: searchQuery ?? this.searchQuery,
      loadFailed: loadFailed ?? this.loadFailed,
    );
  }
}

class PaginatedCustomerList extends Notifier<PaginatedCustomerListState> {
  static const int _pageSize = 10;

  /// Bumped by every read that replaces the shown list (a reload, a new
  /// search, a refresh). A read that finishes after a newer replacement
  /// started is discarded: appending a page computed against the previous
  /// list repeats customers (or drops the reloaded ones).
  int _generation = 0;

  /// Pages the user asked to see, including the one on its way. A reload
  /// reads this deep so the page it discards is not lost.
  int _requestedPages = 0;

  @override
  PaginatedCustomerListState build() {
    // The repository signals whenever a sync or an edit touches what the
    // list shows, so the loaded pages are reloaded instead of going stale.
    // The signal itself reads nothing: only the shown pages are re-read.
    final changes = ref
        .watch(customerRepositoryProvider)
        .watchChanges()
        .listen((_) => reload());
    ref.onDispose(changes.cancel);
    return PaginatedCustomerListState();
  }

  Future<List<Customer>> _read({
    required String query,
    required int page,
    required int pageSize,
  }) {
    final repository = ref.read(customerRepositoryProvider);
    return query.isEmpty
        ? repository.getCustomersPage(page: page, pageSize: pageSize)
        : repository.searchCustomers(
            query: query,
            page: page,
            pageSize: pageSize,
          );
  }

  /// Reloads as many customers as are already shown or on their way,
  /// keeping the search and the scroll depth.
  ///
  /// It supersedes a page still loading, and marks the list as loading so
  /// no page is asked for against the list it is about to replace.
  Future<void> reload() async {
    final generation = ++_generation;
    final pages = _requestedPages < 1 ? 1 : _requestedPages;
    _requestedPages = pages;
    state = state.copyWith(isLoading: true);
    try {
      final customers = await _read(
        query: state.searchQuery,
        page: 0,
        pageSize: _pageSize * pages,
      );
      // The screen may close while the page loads: a closed list drops it.
      if (!ref.mounted || generation != _generation) return;
      state = state.copyWith(
        customers: customers,
        currentPage: pages,
        hasReachedMax: customers.length < _pageSize * pages,
        isLoading: false,
        loadFailed: false,
      );
    } catch (_) {
      // Keep what is shown; the next change or a manual refresh retries.
      if (ref.mounted && generation == _generation) {
        state = state.copyWith(isLoading: false, loadFailed: true);
      }
    }
  }

  /// Loads the next page of customers (handles both normal list and search)
  Future<void> loadNextPage() async {
    if (state.isLoading || state.hasReachedMax) return;

    final generation = _generation;
    final page = state.currentPage;
    _requestedPages = page + 1;
    state = state.copyWith(isLoading: true);

    try {
      final newCustomers = await _read(
        query: state.searchQuery,
        page: page,
        pageSize: _pageSize,
      );
      // A reload or a new search replaced the list meanwhile; it owns the
      // loading flag and already covers this page. A closed list drops it.
      if (!ref.mounted || generation != _generation) return;

      // Offsets shift when a customer is added or removed between two
      // pages; the reload that change triggers fixes the list, and until
      // then a customer is never shown twice.
      final shown = {for (final c in state.customers) c.id};
      state = state.copyWith(
        customers: [
          ...state.customers,
          for (final c in newCustomers)
            if (!shown.contains(c.id)) c,
        ],
        currentPage: page + 1,
        hasReachedMax: newCustomers.length < _pageSize,
        isLoading: false,
        loadFailed: false,
      );
    } catch (e) {
      if (ref.mounted && generation == _generation) {
        state = state.copyWith(isLoading: false, loadFailed: true);
      }
    }
  }

  /// Updates search query, resets list, and triggers load
  Future<void> setSearchQuery(String query) async {
    _reset(searchQuery: query);
    // Load first page of results
    await loadNextPage();
  }

  /// Resets the list and reloads from page 0 (keeps current search query)
  Future<void> refresh() async {
    _reset();
    await loadNextPage();
  }

  /// Empties the list and supersedes any read still on its way.
  void _reset({String? searchQuery}) {
    _generation++;
    _requestedPages = 0;
    state = state.copyWith(
      searchQuery: searchQuery,
      customers: [],
      currentPage: 0,
      hasReachedMax: false,
      isLoading: false,
      loadFailed: false,
    );
  }
}

/// The Clientes tab's list.
final paginatedCustomerListProvider =
    NotifierProvider<PaginatedCustomerList, PaginatedCustomerListState>(
      PaginatedCustomerList.new,
    );

/// The sale picker's list: same paged search as Clientes, with its own
/// query and pages. Both tabs stay mounted side by side, so sharing one
/// instance would leak a search typed in one into the other. Disposed
/// while the picker is not shown.
final customerPickerListProvider =
    NotifierProvider.autoDispose<
      PaginatedCustomerList,
      PaginatedCustomerListState
    >(PaginatedCustomerList.new);
