import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/config/app_config.dart';
import '../../core/network/dio_client.dart';
import '../../core/providers/feature_flags_provider.dart';
import '../../core/providers/clock_provider.dart';
import '../../core/services/database.helper.dart';
import 'pull/address_applier.dart';
import 'pull/agreement_applier.dart';
import 'pull/balance_applier.dart';
import 'pull/cancellation_applier.dart';
import 'pull/catalogs_applier.dart';
import 'pull/container_movement_applier.dart';
import 'pull/customer_applier.dart';
import 'pull/customer_rental_applier.dart';
import 'pull/driver_expense_applier.dart';
import 'pull/payment_applier.dart';
import 'pull/preference_applier.dart';
import 'pull/product_applier.dart';
import 'pull/product_credit_applier.dart';
import 'pull/product_inclusion_applier.dart';
import 'pull/pull_applier.dart';
import 'pull/rental_delivery_applier.dart';
import 'pull/rental_prepayment_applier.dart';
import 'pull/route_applier.dart';
import 'pull/sale_applier.dart';
import 'pull/server_ids.dart';
import 'pull/stop_applier.dart';
import 'pull/truck_container_load_applier.dart';
import 'pull/truck_inventory_applier.dart';
import 'pull/unsent.dart';
import 'pull/visit_applier.dart';

/// Downloads the driver's full day and stores it locally.
///
/// Only orchestrates: the transaction, the cursor, the entity order and how
/// server ids are resolved. Each entity is stored by its [PullApplier], the
/// same one for the bootstrap and the incremental pull.
///
/// Never touches `pending_changes`: unsent and rejected changes survive a
/// bootstrap untouched.
class SyncService {
  SyncService(
    this._dio,
    this._db, {
    DateTime Function()? today,
    this.rentalDeliveries = rentalDeliveriesEnabled,
    this.driverExpenses = false,
    this.rentalPrepayments = false,
  }) : _today = today ?? DateTime.now,
       _catalogs = CatalogsApplier(_db),
       _products = ProductApplier(_db),
       _inclusions = ProductInclusionApplier(_db),
       _productCredits = ProductCreditApplier(_db),
       _rentals = CustomerRentalApplier(_db, prepayments: rentalPrepayments),
       _customers = CustomerApplier(_db),
       _addresses = AddressApplier(_db),
       _preferences = PreferenceApplier(_db),
       _agreements = AgreementApplier(_db),
       _cancellations = CancellationApplier(
         _db,
         rentalDeliveries: rentalDeliveries,
       ),
       _balances = BalanceApplier(_db),
       _routes = RouteApplier(_db),
       _stops = StopApplier(_db),
       _visits = VisitApplier(_db),
       _sales = SaleApplier(_db),
       _rentalDeliveries = RentalDeliveryApplier(_db),
       _payments = PaymentApplier(_db),
       _movements = ContainerMovementApplier(_db),
       _truckInventory = TruckInventoryApplier(
         _db,
         today: today ?? DateTime.now,
       ),
       _containerLoads = TruckContainerLoadApplier(_db),
       _driverExpenses = DriverExpenseApplier(_db),
       _rentalPrepayments = RentalPrepaymentApplier(_db);

  static const pullCursorKey = 'pull_cursor';

  /// Whether the rental deliveries are downloaded (S5): the bootstrap's
  /// `rental_deliveries`, the `rental_delivery_id` of its container
  /// movements and the pull's `rental_delivery_cancellations`. Off, they
  /// are ignored even when the server sends them.
  final bool rentalDeliveries;

  /// Whether the driver's expenses are downloaded (S2, #16): the
  /// bootstrap's `driver_expenses` and the pull's `driver_expenses` and
  /// `driver_expense_cancellations`. Off, they are ignored even when the
  /// server sends them.
  final bool driverExpenses;

  /// Whether rental prepayments are downloaded (S6, #7): the rentals'
  /// `prepaid_periods`, `paid_until` and `next_due_on`, the bootstrap's and
  /// the pull's `rental_prepayments` and the pull's
  /// `rental_prepayment_cancellations`. Off, they are ignored even when the
  /// server sends them.
  final bool rentalPrepayments;

  final Dio _dio;
  final AppDatabase _db;
  final DateTime Function() _today;
  final CatalogsApplier _catalogs;
  final ProductApplier _products;
  final ProductInclusionApplier _inclusions;
  final ProductCreditApplier _productCredits;
  final CustomerRentalApplier _rentals;
  final CustomerApplier _customers;
  final AddressApplier _addresses;
  final PreferenceApplier _preferences;
  final AgreementApplier _agreements;
  final CancellationApplier _cancellations;
  final BalanceApplier _balances;
  final RouteApplier _routes;
  final StopApplier _stops;
  final VisitApplier _visits;
  final SaleApplier _sales;
  final RentalDeliveryApplier _rentalDeliveries;
  final PaymentApplier _payments;
  final ContainerMovementApplier _movements;
  final TruckInventoryApplier _truckInventory;
  final TruckContainerLoadApplier _containerLoads;
  final DriverExpenseApplier _driverExpenses;
  final RentalPrepaymentApplier _rentalPrepayments;

  /// Appliers of the incremental pull in dependency order: a row is applied
  /// after the rows it references. Cancellations go before the balances and
  /// the truck inventory, which already count them and replace the local
  /// values.
  late final List<PullApplier> _pullOrder = [
    _catalogs,
    _products,
    _customers,
    _addresses,
    _preferences,
    _agreements,
    _cancellations,
    _balances,
    _inclusions,
    _productCredits,
    _rentals,
    // After the rentals they belong to (S6, #7).
    if (rentalPrepayments) _rentalPrepayments,
    _routes,
    _stops,
    _truckInventory,
    _containerLoads,
    if (driverExpenses) _driverExpenses,
  ];

  /// True on the first run (no cursor) or when no stored route is today's.
  Future<bool> needsBootstrap() async {
    final cursor = await (_db.select(
      _db.syncStateTable,
    )..where((t) => t.key.equals(pullCursorKey))).getSingleOrNull();
    if (cursor == null) return true;

    final route =
        await (_db.select(_db.routeTable)
              ..where((t) => t.route_date.equals(dateOnly(_today())))
              ..limit(1))
            .getSingleOrNull();
    return route == null;
  }

  Future<void> bootstrapIfNeeded() async {
    if (await needsBootstrap()) await bootstrap();
  }

  Future<void> bootstrap() async {
    final response = await _dio.get('/sync/bootstrap');
    final data = Map<String, dynamic>.from(response.data['data'] as Map);

    await _db.transaction(() async {
      final context = PullContext(
        unsent: await Unsent.load(_db),
        ids: ServerIds.downloaded(_db),
      );
      await _catalogs.store(data, snapshot: true);
      await _products.applySnapshot(
        jsonList(data['products']),
        jsonList(data['truck_inventory']),
        context,
      );
      for (final c in jsonList(data['customers'])) {
        final customerId = await _customers.upsert(c, context);
        await _addresses.applyForCustomer(
          customerId,
          jsonList(c['addresses']),
          context,
        );
        await _preferences.applyForCustomer(
          customerId,
          jsonList(c['preferences']),
          context,
        );
        await _agreements.replaceForCustomer(
          customerId,
          jsonList(c['agreements']),
          context,
        );
        await _balances.reconcileCustomer(customerId, c);
        await _rentals.replaceForCustomer(
          customerId,
          _listOrNull(c, 'rentals'),
          context,
        );
        await _productCredits.replaceForCustomer(
          customerId,
          _listOrNull(c, 'product_credits'),
          context,
        );
      }
      await _inclusions.store(jsonList(data['product_inclusions']), context);
      // After the customers' rentals they belong to (S6, #7).
      if (rentalPrepayments) {
        await _rentalPrepayments.storeAll(jsonList(data['rental_prepayments']));
      }
      final route = data['route'] as Json?;
      if (route != null) {
        final routeId = await _routes.upsert(route, context);
        await _stops.replaceRoute(routeId, jsonList(data['stops']), context);
        await _truckInventory.replaceRoute(
          routeId,
          jsonList(data['truck_inventory']),
          context,
        );
        await _containerLoads.store(
          jsonList(data['truck_container_loads']),
          context,
        );
      }
      // Only the bootstrap carries today's visits, sales, rental
      // deliveries, payments and container movements.
      await _visits.storeToday(jsonList(data['visits']), context);
      final newSales = await _sales.storeToday(
        jsonList(data['sales']),
        context,
      );
      // Before the container movements, which reference them.
      if (rentalDeliveries) {
        await _rentalDeliveries.storeToday(
          jsonList(data['rental_deliveries']),
          context,
        );
      }
      await _payments.storeToday(jsonList(data['payments']), context);
      // A download without payments keeps the method its sales imply.
      if (data.containsKey('payments')) {
        await _sales.settleFromPayments(newSales);
      }
      await _movements.storeToday(
        jsonList(data['container_movements']),
        context,
      );
      if (driverExpenses) {
        await _driverExpenses.storeToday(jsonList(data['driver_expenses']));
      }
      await _saveCursor(data['server_time'] as String);
    });
  }

  /// Downloads every page changed since the stored cursor and applies them.
  ///
  /// All pages are fetched before anything is written, then applied in one
  /// transaction together with the new cursor: a failure on any page leaves
  /// the local data and the previous cursor untouched, so the next pull
  /// repeats the same window.
  Future<void> pull() async {
    final cursor = await _storedCursor();
    final rows = <String, List<Json>>{};
    String? until;
    String? nextCursor;

    for (var page = 1; nextCursor == null; page++) {
      final response = await _dio.get(
        '/sync/pull',
        queryParameters: {'cursor': ?cursor, 'until': ?until, 'page': page},
      );
      final body = Map<String, dynamic>.from(response.data as Map);
      final data = Map<String, dynamic>.from(body['data'] as Map);
      final meta = Map<String, dynamic>.from(body['meta'] as Map);
      for (final entry in data.entries) {
        rows.putIfAbsent(entry.key, () => []).addAll(jsonList(entry.value));
      }
      until ??= meta['until'] as String;
      if (meta['is_last_page'] == true) nextCursor = meta['cursor'] as String;
    }

    await _db.transaction(() async {
      final context = PullContext(
        unsent: await Unsent.load(_db),
        ids: ServerIds.stored(_db),
      );
      for (final applier in _pullOrder) {
        await applier.applyChanges(rows, context);
      }
      await _saveCursor(nextCursor!);
    });
  }

  /// The list under [key], or null when [row] omits it (an older server).
  static List<Json>? _listOrNull(Json row, String key) =>
      row.containsKey(key) ? jsonList(row[key]) : null;

  Future<String?> _storedCursor() async => (await (_db.select(
    _db.syncStateTable,
  )..where((t) => t.key.equals(pullCursorKey))).getSingleOrNull())?.value;

  Future<void> _saveCursor(String value) => _db
      .into(_db.syncStateTable)
      .insertOnConflictUpdate(
        SyncStateTableCompanion.insert(key: pullCursorKey, value: value),
      );
}

final syncServiceProvider = Provider<SyncService>((ref) {
  return SyncService(
    ref.watch(dioProvider),
    ref.watch(databaseProvider),
    today: ref.watch(clockProvider),
    rentalDeliveries: ref.watch(rentalDeliveriesEnabledProvider),
    driverExpenses: ref.watch(driverExpensesEnabledProvider),
    rentalPrepayments: ref.watch(rentalPrepaymentsEnabledProvider),
  );
});
