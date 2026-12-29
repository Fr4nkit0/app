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

/// S5: a stop the driver added to today's route shows "Sumada hoy"; a
/// planned stop and a same-day reschedule do not.
RouteStop _stop({
  StopStatus status = StopStatus.pending,
  bool addedByDriver = false,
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
  scheduledAt: DateTime(2026, 12, 22, 9),
  addedByDriver: addedByDriver,
  rescheduledFromStopId: rescheduledFromStopId,
  rescheduledFromAt: rescheduledFromStopId == null
      ? null
      : DateTime(2026, 12, 22, 8),
);

void main() {
  Future<void> pump(WidgetTester tester, Widget card) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          recordSyncStatusProvider((
            entity: PendingEntity.routeStop,
            id: 's-1',
          )).overrideWith((ref) => Stream.value(null)),
        ],
        child: MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(body: SingleChildScrollView(child: card)),
        ),
      ),
    );
  }

  Widget dayCard(RouteStop stop) => RouteStopCard(stop: stop, onTap: () {});
  Widget nextCard(RouteStop stop) =>
      NextStopCard(stop: stop, custodyCount: 0, onTap: () {});

  for (final (name, build) in [
    ('day list card', dayCard),
    ('next-stop hero', nextCard),
  ]) {
    testWidgets('the $name marks a stop added today with "Sumada hoy"', (
      tester,
    ) async {
      await pump(tester, build(_stop(addedByDriver: true)));

      expect(find.text('Sumada hoy'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the $name shows no mark on a planned stop', (tester) async {
      await pump(tester, build(_stop()));

      expect(find.text('Sumada hoy'), findsNothing);
    });

    testWidgets('the $name shows no mark on a same-day reschedule', (
      tester,
    ) async {
      await pump(
        tester,
        build(_stop(addedByDriver: true, rescheduledFromStopId: 's-0')),
      );

      expect(find.text('Sumada hoy'), findsNothing);
    });
  }

  testWidgets('a visited stop added today keeps its mark in the day list', (
    tester,
  ) async {
    await pump(
      tester,
      dayCard(_stop(status: StopStatus.done, addedByDriver: true)),
    );

    expect(find.text('Sumada hoy'), findsOneWidget);
  });
}
