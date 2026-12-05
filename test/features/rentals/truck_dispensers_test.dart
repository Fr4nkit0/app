import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/services/database.helper.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/usecases/drift_transaction_runner.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/data/repositories/inventory.repository.dart';
import 'package:app/features/inventory/domain/models/container_type.dart';
import 'package:app/features/inventory/domain/models/truck_skeletons.dart';
import 'package:app/features/payments/data/repositories/payment.repository.dart';
import 'package:app/features/payments/domain/usecases/register_debt_payment.usecase.dart';
import 'package:app/features/products/data/repositories/drift.product.repository.dart';
import 'package:app/features/rentals/data/repositories/drift_rental.repository.dart';
import 'package:app/features/rentals/domain/models/rental_end_reason.dart';
import 'package:app/features/rentals/domain/models/rental_offer.dart';
import 'package:app/features/rentals/domain/usecases/end_rental.usecase.dart';
import 'package:app/features/rentals/domain/usecases/start_rental.usecase.dart';
import 'package:app/features/rentals/presentation/widgets/start_rental_sheet.dart';
import 'package:app/features/sales/data/repositories/drift.sale.repository.dart';
import 'package:app/features/sales/domain/usecases/register_sale.usecase.dart';

/// The dispensers on the truck (S13 CAMIÓN): counted like the skeletons,
/// loads minus deliveries plus returns of the route's visits, the rental
/// start and ending included; the start sheet blocks when the truck lacks
/// the dispensers it delivers (field test 5, S12).
void main() {
  group('counting the dispensers on the truck', () {
    late AppDatabase db;
    final today = DateTime(2026, 11, 25, 9);
    final customer = Customer(
      id: 'c-1',
      name: 'Kiosco',
      addresses: const [],
      preferences: const [],
    );

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await db
          .into(db.customerTable)
          .insert(
            CustomerTableCompanion.insert(
              customerId: const drift.Value('c-1'),
              name: 'Kiosco',
              serverId: const drift.Value(10),
            ),
          );
      await db
          .into(db.routeTable)
          .insert(
            RouteTableCompanion.insert(
              routeId: const drift.Value('r-1'),
              route_date: '2026-11-25',
            ),
          );
      await db
          .into(db.routeStopTable)
          .insert(
            RouteStopTableCompanion.insert(
              routeStopId: const drift.Value('stop-1'),
              routeId: 'r-1',
              customerId: 'c-1',
              sequence: 1,
              scheduledAt: DateTime(2026, 11, 25),
            ),
          );
      await db
          .into(db.containerTypeTable)
          .insert(
            ContainerTypeTableCompanion.insert(
              id: const drift.Value(5),
              code: 'FRIO_Y_CALOR',
            ),
          );
      await db
          .into(db.productTable)
          .insert(
            ProductTableCompanion.insert(
              productId: const drift.Value('rental'),
              name: 'Alquiler',
              price: 43000,
              isRental: const drift.Value(true),
              containerTypeId: const drift.Value(5),
              serverId: const drift.Value(3),
            ),
          );
      var id = 1;
      for (final (code, quantity) in [
        ('FRIO_Y_CALOR', 3),
        (ContainerType.skeletonCode, 7),
      ]) {
        await db
            .into(db.routeContainerLoadTable)
            .insert(
              RouteContainerLoadTableCompanion.insert(
                id: drift.Value(id++),
                routeId: 'r-1',
                containerType: code,
                quantity: quantity,
                type: 'load',
                loadedAt: DateTime(2026, 11, 25, 8),
              ),
            );
      }
    });
    tearDown(() => db.close());

    Future<TruckContainers?> dispensers() => DriftInventoryRepository(
      db,
    ).watchTruckContainers(today, 'FRIO_Y_CALOR').first;

    test('loads of the dispenser only, apart from the skeletons', () async {
      expect(
        await dispensers(),
        const TruckContainers(loaded: 3, remaining: 3, hasActivity: true),
      );
      expect(
        await DriftInventoryRepository(db).watchTruckSkeletons(today).first,
        const TruckSkeletons(loaded: 7, remaining: 7, hasActivity: true),
      );
    });

    test('the start in a visit takes one off the truck and the ending in a '
        'visit puts it back', () async {
      await StartRentalUseCase(
        DriftRentalRepository(db),
        inventory: DriftInventoryRepository(db),
        products: DriftProductRepository(db),
        registerSale: RegisterSaleUseCase(
          saleRepo: DriftSaleRepository(db),
          paymentRepo: DriftPaymentRepository(db),
          inventoryRepo: DriftInventoryRepository(db),
          transaction: driftTransactionRunner(db),
        ),
        registerPayment: RegisterDebtPaymentUseCase(
          paymentRepo: DriftPaymentRepository(db),
          transaction: driftTransactionRunner(db),
        ),
        transaction: driftTransactionRunner(db),
        now: () => today,
      ).execute(
        customer: customer,
        productId: 'rental',
        dispensersDelivered: 1,
        bidones: 0,
        visitId: 'stop-1',
      );
      expect((await dispensers())!.remaining, 2);

      final rental = await db.select(db.customerRentalTable).getSingle();
      await EndRentalUseCase(
        DriftRentalRepository(db),
        inventory: DriftInventoryRepository(db),
        transaction: driftTransactionRunner(db),
        now: () => today,
      ).execute(
        rentalId: rental.rentalId,
        reason: RentalEndReason.moved,
        dispensersReturned: 1,
        visitId: 'stop-1',
      );
      expect((await dispensers())!.remaining, 3);
      // The skeletons never moved.
      expect(
        (await DriftInventoryRepository(
          db,
        ).watchTruckSkeletons(today).first)!.remaining,
        7,
      );
    });
  });

  group('start sheet', () {
    const offer = RentalOffer(
      productId: 'rental',
      productName: 'Alquiler',
      containerType: 'FRIO_Y_CALOR',
      includedProductId: 'water',
      includedProductName: 'Bidón 20L',
      includedContainerType: 'BIDON_20L',
      includedQuantity: 4,
    );

    Future<void> openSheet(
      WidgetTester tester, {
      Map<String, int> custody = const {},
      required Map<String, TruckContainers> truck,
    }) async {
      tester.view.physicalSize = const Size(1080, 2600);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: [MarilinTokens.light]),
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () => showStartRentalSheet(
                  context,
                  offers: const [offer],
                  containerTypes: const [],
                  custody: custody,
                  fees: const {},
                  truck: truck,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    Color? colorOf(WidgetTester tester, String text) =>
        tester.widget<Text>(find.text(text)).style?.color;

    testWidgets('says how many dispensers the truck carries, muted while one '
        'is left', (tester) async {
      await openSheet(
        tester,
        truck: const {
          'FRIO_Y_CALOR': TruckContainers(
            loaded: 3,
            remaining: 2,
            hasActivity: true,
          ),
        },
      );

      expect(find.text('En el camión: 2'), findsOneWidget);
      expect(colorOf(tester, 'En el camión: 2'), MarilinTokens.light.textMuted);
      // Enough on the truck: it does not block.
      expect(
        tester
            .widget<FilledButton>(find.byKey(StartRentalSheet.confirmKey))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('an empty truck warns, in the warning tone, and still lets '
        'the driver confirm the start (S12, S18)', (tester) async {
      await openSheet(
        tester,
        truck: const {
          'FRIO_Y_CALOR': TruckContainers(
            loaded: 0,
            remaining: 0,
            hasActivity: false,
          ),
        },
      );

      expect(
        colorOf(tester, 'En el camión: 0'),
        MarilinTokens.light.destructive,
      );
      expect(
        find.text(StartRentalSheet.noTruckDispensersMessage),
        findsOneWidget,
      );
      expect(
        colorOf(tester, StartRentalSheet.noTruckDispensersMessage),
        MarilinTokens.light.warning,
      );
      expect(
        find.text('La oficina corrige la carga desde la web'),
        findsOneWidget,
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(StartRentalSheet.confirmKey))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('no count when no dispenser goes, nor without a route '
        'today', (tester) async {
      await openSheet(
        tester,
        custody: const {'FRIO_Y_CALOR': 1},
        truck: const {
          'FRIO_Y_CALOR': TruckContainers(
            loaded: 3,
            remaining: 3,
            hasActivity: true,
          ),
        },
      );
      expect(find.textContaining('En el camión'), findsNothing);
    });

    testWidgets('without a route today there is no count', (tester) async {
      await openSheet(tester, truck: const {});
      expect(find.textContaining('En el camión'), findsNothing);
    });
  });
}
