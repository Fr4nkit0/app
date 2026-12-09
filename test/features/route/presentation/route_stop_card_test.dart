import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/product_chip.dart';
import 'package:app/features/customers/domain/models/customer.address.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/widgets/route_stop_card.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/presentation/providers/pending_change_repository_provider.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/visits/domain/models/visit_outcome.dart';
import 'package:app/features/visits/domain/models/visit_summary.dart';

void main() {
  group('lighter content', () {
    RouteStop stopWith({
      int debt = 0,
      List<String> products = const [],
      List<CustomerAddress> addresses = const [],
    }) => RouteStop(
          id: 's-1',
          customer: Customer(
            id: 'c-1',
            name: 'Kiosco Norte',
            phone: '3874000000',
            debtAmount: debt,
            productLabels: products,
            addresses: addresses,
            preferences: const [],
          ),
          status: StopStatus.pending,
          scheduledAt: DateTime(2026, 10, 28, 9),
        );

    Future<void> pump(
      WidgetTester tester,
      RouteStop stop, {
      bool isNext = false,
    }) => tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RouteStopCard(stop: stop, onTap: () {}, isNext: isNext),
            ),
          ),
        ),
      ),
    );

    testWidgets('drops the avatar, product chips and WhatsApp control', (
      tester,
    ) async {
      await pump(tester, stopWith(debt: 1500, products: ['Bidón 20L']));

      expect(find.byType(ProductChip), findsNothing);
      expect(find.text('KN'), findsNothing);
      expect(find.byTooltip('WhatsApp'), findsNothing);
      expect(find.byType(FaIcon), findsNothing);
    });

    testWidgets('shows the time bubble and the Próxima pill only when next', (
      tester,
    ) async {
      await pump(tester, stopWith());
      expect(find.text('09:00'), findsOneWidget);
      expect(find.text('Próxima'), findsNothing);

      await pump(tester, stopWith(), isNext: true);
      expect(find.text('Próxima'), findsOneWidget);
    });

    testWidgets('shows "Debe" only with debt', (tester) async {
      await pump(tester, stopWith());
      expect(find.textContaining('Debe'), findsNothing);

      await pump(tester, stopWith(debt: 1500));
      expect(find.text('Debe \$1.500'), findsOneWidget);
    });

    testWidgets('address is a single line with an ellipsis', (tester) async {
      await pump(tester, stopWith());

      final address = tester.widget<Text>(find.text('Sin dirección'));
      expect(address.maxLines, 1);
      expect(address.overflow, TextOverflow.ellipsis);
    });

    testWidgets('the address reference has its own line, so a long address '
        'never hides it (S2)', (tester) async {
      await pump(
        tester,
        stopWith(
          addresses: [
            CustomerAddress(
              id: 'a-1',
              street: 'Avenida Presidente Doctor Hipólito Yrigoyen 1234',
              neighborhood: 'Barrio Parque General San Martín Sector Norte',
              visualReference: 'Portón verde, frente a la plaza',
            ),
          ],
        ),
      );

      expect(
        find.text(
          'Av. Presidente Doctor Hipólito Yrigoyen 1234, '
          'Barrio Parque General San Martín Sector Norte',
        ),
        findsOneWidget,
      );
      final reference = tester.widget<Text>(
        find.text('Portón verde, frente a la plaza'),
      );
      expect(reference.maxLines, 2);
    });
  });

  group('sync badge', () {
    RouteStop stopWith(StopStatus status) => RouteStop(
      id: 's-1',
      customer: Customer(
        id: 'c-1',
        name: 'Kiosco Norte',
        addresses: const [],
        preferences: const [],
      ),
      status: status,
      scheduledAt: DateTime(2026, 10, 28, 9),
    );

    final unsent = PendingChange(
      id: 1,
      entity: PendingEntity.routeStop,
      entityId: 's-1',
      action: PendingAction.update,
      status: PendingStatus.pending,
      createdAt: DateTime(2026, 10, 28),
    );

    Future<void> pump(WidgetTester tester, StopStatus status) =>
        tester.pumpWidget(
          ProviderScope(
            overrides: [
              recordSyncStatusProvider((
                entity: PendingEntity.routeStop,
                id: 's-1',
              )).overrideWith((ref) => Stream.value(unsent)),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: SingleChildScrollView(
                  child: RouteStopCard(stop: stopWith(status), onTap: () {}),
                ),
              ),
            ),
          ),
        );

    for (final status in [
      StopStatus.done,
      StopStatus.absent,
      StopStatus.rescheduled,
    ]) {
      testWidgets('closed stop (${status.name}) shows the badge', (
        tester,
      ) async {
        await pump(tester, status);
        await tester.pump();

        expect(find.text('Sin enviar'), findsOneWidget);
      });
    }

    testWidgets('a pending stop shows no badge', (tester) async {
      await pump(tester, StopStatus.pending);
      await tester.pump();

      expect(find.text('Sin enviar'), findsNothing);
    });
  });

  group('closed stop outcome and amount (S10)', () {
    const refused = VisitOutcome(
      id: 2,
      code: 'refused',
      name: 'No quiso',
      triggersReschedule: false,
    );
    const reschedule = VisitOutcome(
      id: 3,
      code: 'reschedule',
      name: 'Reprogramar',
      triggersReschedule: true,
    );

    RouteStop closed(
      VisitSummary? visit, {
      StopStatus status = StopStatus.done,
      DateTime? rescheduledToAt,
    }) => RouteStop(
      id: 's-1',
      customer: Customer(
        id: 'c-1',
        name: 'Tolaba',
        addresses: const [],
        preferences: const [],
      ),
      status: status,
      scheduledAt: DateTime(2026, 10, 29, 9),
      rescheduledToAt: rescheduledToAt,
      visit: visit,
    );

    Future<void> pump(WidgetTester tester, RouteStop stop) => tester.pumpWidget(
      ProviderScope(
        overrides: [
          recordSyncStatusProvider((
            entity: PendingEntity.routeStop,
            id: 's-1',
          )).overrideWith((ref) => Stream.value(null)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RouteStopCard(stop: stop, onTap: () {}),
            ),
          ),
        ),
      ),
    );

    testWidgets('a cash sale shows its amount and method', (tester) async {
      await pump(
        tester,
        closed(
          const VisitSummary(
            salesTotal: 5700,
            saleMethods: [PaymentMethod.cash],
          ),
        ),
      );

      expect(find.text('Venta \$5.700 · Efectivo'), findsOneWidget);
    });

    testWidgets('a credit sale is marked as credit', (tester) async {
      await pump(
        tester,
        closed(
          const VisitSummary(
            salesTotal: 1900,
            saleMethods: [PaymentMethod.credit],
          ),
        ),
      );

      expect(find.text('Venta \$1.900 · Fiado'), findsOneWidget);
    });

    testWidgets('a visit without sale shows its outcome, payment and '
        'returns', (tester) async {
      await pump(
        tester,
        closed(
          const VisitSummary(outcome: refused, collected: 2000, returned: 3),
        ),
      );

      expect(
        find.text('No quiso · Cobró \$2.000 · Devolvió 3'),
        findsOneWidget,
      );
    });

    testWidgets('a visit with only a rental delivery names it, without an '
        'amount or an outcome', (tester) async {
      await pump(tester, closed(const VisitSummary(rentalDeliveries: 1)));

      expect(find.text('Entrega de alquiler'), findsOneWidget);
      expect(find.textContaining('\$'), findsNothing);
    });

    testWidgets('rental deliveries are counted next to the sales', (
      tester,
    ) async {
      await pump(
        tester,
        closed(
          const VisitSummary(
            salesTotal: 5700,
            saleMethods: [PaymentMethod.cash],
            rentalDeliveries: 2,
            returned: 1,
          ),
        ),
      );

      expect(
        find.text(
          'Venta \$5.700 · Efectivo · 2 entregas de alquiler · Devolvió 1',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a rescheduled stop shows the new time once', (tester) async {
      await pump(
        tester,
        closed(
          const VisitSummary(outcome: reschedule),
          status: StopStatus.rescheduled,
          rescheduledToAt: DateTime(2026, 10, 29, 16, 30),
        ),
      );

      expect(find.text('Reprogramada para las 16:30'), findsOneWidget);
      expect(find.textContaining('Reprogramar'), findsNothing);
    });

    testWidgets('a stop closed without a recorded visit shows no line', (
      tester,
    ) async {
      await pump(tester, closed(null));

      expect(find.textContaining('Venta'), findsNothing);
    });
  });

  group('pending replacement of a same-day reschedule (S2)', () {
    RouteStop stopOf({
      StopStatus status = StopStatus.pending,
      String? rescheduledFromStopId,
    }) => RouteStop(
      id: 's-1',
      customer: Customer(
        id: 'c-1',
        name: 'Kiosco Norte',
        addresses: const [],
        preferences: const [],
      ),
      status: status,
      scheduledAt: DateTime(2026, 12, 4, 10, 53),
      rescheduledFromStopId: rescheduledFromStopId,
      rescheduledFromAt: rescheduledFromStopId == null
          ? null
          : DateTime(2026, 12, 4, 8, 0),
      routeNumber: 20,
    );

    Future<void> pump(
      WidgetTester tester,
      RouteStop stop, {
      VoidCallback? onTap,
    }) => tester.pumpWidget(
      ProviderScope(
        overrides: [
          recordSyncStatusProvider((
            entity: PendingEntity.routeStop,
            id: 's-1',
          )).overrideWith((ref) => Stream.value(null)),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: RouteStopCard(stop: stop, onTap: onTap ?? () {}),
            ),
          ),
        ),
      ),
    );

    Color? numberColor(WidgetTester tester) =>
        tester.widget<Text>(find.text('20')).style?.color;

    /// The border color of the round indicator holding the route number.
    Color? indicatorBorder(WidgetTester tester) {
      final box = tester.widget<Container>(
        find
            .ancestor(of: find.text('20'), matching: find.byType(Container))
            .first,
      );
      final border = (box.decoration as BoxDecoration).border as Border;
      return border.top.color;
    }

    testWidgets('shows red, with its number and the time it was moved to', (
      tester,
    ) async {
      await pump(tester, stopOf(rescheduledFromStopId: 's-0'));

      expect(numberColor(tester), MarilinColors.destructive);
      expect(indicatorBorder(tester), MarilinColors.destructive);
      expect(find.text('Reprogramada para las 10:53'), findsOneWidget);
      // Still open work: no sync badge of a closed stop.
      expect(find.text('Sin enviar'), findsNothing);
    });

    testWidgets('a plain pending stop stays blue', (tester) async {
      await pump(tester, stopOf());

      expect(numberColor(tester), MarilinColors.brandBlue);
      expect(indicatorBorder(tester), MarilinColors.brandBlue);
    });

    testWidgets('is tappable', (tester) async {
      var taps = 0;
      await pump(
        tester,
        stopOf(rescheduledFromStopId: 's-0'),
        onTap: () => taps++,
      );

      await tester.tap(find.text('Kiosco Norte'));

      expect(taps, 1);
    });

    testWidgets('once attended it looks like a visited stop', (tester) async {
      await pump(
        tester,
        stopOf(status: StopStatus.done, rescheduledFromStopId: 's-0'),
      );

      expect(numberColor(tester), MarilinColors.success);
      expect(find.text('Reprogramada desde las 08:00'), findsOneWidget);
    });
  });
}
