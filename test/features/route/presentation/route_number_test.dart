import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/widgets/next_stop_card.dart';
import 'package:app/features/route/presentation/widgets/route_stop_card.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/presentation/providers/pending_change_repository_provider.dart';

RouteStop _stop({StopStatus status = StopStatus.pending, int? routeNumber}) =>
    RouteStop(
      id: 's-1',
      customer: Customer(
        id: 'c-1',
        name: 'Kiosco Norte',
        number: 152,
        addresses: const [],
        preferences: const [],
      ),
      status: status,
      scheduledAt: DateTime(2026, 10, 28, 9),
      routeNumber: routeNumber,
    );

Future<void> _pump(WidgetTester tester, Widget child) => tester.pumpWidget(
  ProviderScope(
    overrides: [
      // A closed stop shows its sync badge; the record never entered the
      // queue here.
      recordSyncStatusProvider((
        entity: PendingEntity.routeStop,
        id: 's-1',
      )).overrideWith((ref) => Stream.value(null)),
    ],
    child: MaterialApp(
      theme: AppTheme.lightTheme,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  ),
);

void main() {
  group('route stop card (S5)', () {
    for (final status in StopStatus.values) {
      testWidgets('a ${status.name} stop shows its route number', (
        tester,
      ) async {
        await _pump(
          tester,
          RouteStopCard(
            stop: _stop(status: status, routeNumber: 3),
            onTap: () {},
          ),
        );

        expect(find.text('3'), findsOneWidget);
        expect(find.bySemanticsLabel('Parada 3'), findsOneWidget);
      });
    }

    testWidgets('a stop without a route number shows none', (tester) async {
      await _pump(tester, RouteStopCard(stop: _stop(), onTap: () {}));

      expect(find.bySemanticsLabel(RegExp('^Parada ')), findsNothing);
    });
  });

  group('next stop card (S5)', () {
    testWidgets('shows the route number of the next stop', (tester) async {
      await _pump(
        tester,
        NextStopCard(
          stop: _stop(routeNumber: 11),
          custodyCount: 0,
          onTap: () {},
        ),
      );

      expect(find.text('Próxima parada'), findsOneWidget);
      expect(find.text('Parada 11'), findsOneWidget);
    });

    testWidgets('without a route number it shows only the title', (
      tester,
    ) async {
      await _pump(
        tester,
        NextStopCard(stop: _stop(), custodyCount: 0, onTap: () {}),
      );

      expect(find.text('Próxima parada'), findsOneWidget);
      expect(find.textContaining('Parada '), findsNothing);
    });
  });
}
