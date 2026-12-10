import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/errors/domain_failure.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/inventory/domain/models/container_movement.dart';
import 'package:app/features/inventory/presentation/providers/inventory_repository_provider.dart';
import 'package:app/features/payments/domain/models/payment.dart';
import 'package:app/features/payments/presentation/providers/payment_repository_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/stop_status.dart';
import 'package:app/features/route/presentation/providers/route_repository_provider.dart';
import 'package:app/features/sales/domain/models/payment_method.dart';
import 'package:app/features/sales/domain/models/sale.dart';
import 'package:app/features/sales/domain/models/sale_item.dart';
import 'package:app/features/sales/presentation/providers/sale_repository_provider.dart';
import 'package:app/features/visits/domain/models/visit_outcome.dart';
import 'package:app/features/visits/domain/models/visit_type.dart';
import 'package:app/features/visits/domain/reschedule_time.dart';
import 'package:app/features/visits/domain/usecases/complete_visit.usecase.dart';
import 'package:app/features/visits/presentation/providers/complete_visit_usecase_provider.dart';
import 'package:app/features/visits/presentation/providers/visit_session.dart';

class _Call {
  _Call({
    required this.stopId,
    required this.customerId,
    required this.visitType,
    required this.nextStatus,
    required this.outcomeId,
    required this.observations,
    required this.rescheduleAt,
    required this.rescheduleToDay,
    required this.rescheduleToday,
  });

  final String stopId;
  final String customerId;
  final VisitType visitType;
  final StopStatus nextStatus;
  final int? outcomeId;
  final String? observations;
  final DateTime? rescheduleAt;
  final DayReschedule? rescheduleToDay;
  final bool rescheduleToday;
}

class _FakeCompleteVisit implements CompleteVisitUseCase {
  final calls = <_Call>[];
  Object? error;
  Completer<void>? gate;

  @override
  Future<void> execute({
    required String stopId,
    required String customerId,
    required VisitType visitType,
    required StopStatus nextStatus,
    int? outcomeId,
    String? observations,
    DateTime? rescheduleAt,
    DayReschedule? rescheduleToDay,
    bool rescheduleToday = false,
  }) async {
    calls.add(
      _Call(
        stopId: stopId,
        customerId: customerId,
        visitType: visitType,
        nextStatus: nextStatus,
        outcomeId: outcomeId,
        observations: observations,
        rescheduleAt: rescheduleAt,
        rescheduleToDay: rescheduleToDay,
        rescheduleToday: rescheduleToday,
      ),
    );
    await gate?.future;
    final failure = error;
    if (failure != null) throw failure;
  }
}

const _absent = VisitOutcome(
  id: 1,
  code: 'absent',
  name: 'Ausente',
  triggersReschedule: false,
);
const _reschedule = VisitOutcome(
  id: 2,
  code: 'reschedule',
  name: 'Reprogramar',
  triggersReschedule: true,
);
const _refused = VisitOutcome(
  id: 3,
  code: 'refused',
  name: 'No quiso',
  triggersReschedule: false,
);

final _stop = RouteStop(
  id: 's-1',
  customer: Customer(
    id: 'c-1',
    name: 'Kiosco Norte',
    addresses: const [],
    preferences: const [],
  ),
  status: StopStatus.pending,
  scheduledAt: DateTime(2026, 10, 28, 9),
);

final _sale = Sale(
  id: 'sale-1',
  customer: _stop.customer,
  items: const [
    SaleItem(
      product: Product(id: 'p-1', name: 'Soda', unitLabel: 'u', price: 100),
      quantity: 1,
    ),
  ],
  total: 100,
  paymentMethod: PaymentMethod.cash,
  date: DateTime(2026, 10, 28),
  visitId: 's-1',
);

final _payment = Payment(
  id: 'pay-1',
  customerId: 'c-1',
  amount: 100,
  type: PaymentType.cash,
  createdAt: DateTime(2026, 10, 28, 10),
  visitId: 's-1',
);

final _cancelledSale = Sale(
  id: _sale.id,
  customer: _sale.customer,
  items: _sale.items,
  total: _sale.total,
  paymentMethod: _sale.paymentMethod,
  date: _sale.date,
  visitId: _sale.visitId,
  isCancelled: true,
);

extension on Payment {
  Payment copyWithCancelled() => Payment(
    id: id,
    customerId: customerId,
    amount: amount,
    type: type,
    createdAt: createdAt,
    visitId: visitId,
    isCancelled: true,
  );

  Payment copyWithId(String newId) => Payment(
    id: newId,
    customerId: customerId,
    amount: amount,
    type: type,
    createdAt: createdAt,
    visitId: visitId,
  );
}

final _return = ContainerMovement(
  id: 'm-1',
  customerId: 'c-1',
  containerType: 'BOTTLE',
  deliveredQuantity: 0,
  returnedQuantity: 2,
  createdAt: DateTime(2026, 10, 28, 10),
  visitId: 's-1',
);

/// The visit of stop s-1 with its activity streams and a fixed clock.
class _Harness {
  _Harness({List<Sale> sales = const [], this.movements = const []}) {
    container = ProviderContainer(
      overrides: [
        clockProvider.overrideWithValue(() => now),
        completeVisitUseCaseProvider.overrideWithValue(useCase),
        routeStopByIdProvider('s-1').overrideWithValue(_stop),
        stopSalesProvider('s-1').overrideWith((_) => this.sales.stream),
        visitPaymentsProvider('s-1').overrideWith((_) => payments.stream),
        visitMovementsProvider('s-1').overrideWith((_) async => movements),
      ],
    );
    container.listen(visitSessionProvider('s-1'), (_, _) {});
    this.sales.add(sales);
    payments.add(const []);
  }

  late final ProviderContainer container;

  /// The movements of the visit; set it and invalidate the provider to
  /// record one while the visit is open.
  List<ContainerMovement> movements;
  final useCase = _FakeCompleteVisit();
  final sales = StreamController<List<Sale>>();
  final payments = StreamController<List<Payment>>();
  DateTime now = DateTime(2026, 10, 28, 10);

  VisitSessionState get state => container.read(visitSessionProvider('s-1'));
  VisitSession get session =>
      container.read(visitSessionProvider('s-1').notifier);

  /// Lets the activity streams and futures reach the session.
  Future<void> settle() => Future<void>.delayed(Duration.zero);

  Future<void> dispose() async {
    container.dispose();
    await sales.close();
    await payments.close();
  }
}

Future<_Harness> _start({
  List<Sale> sales = const [],
  List<ContainerMovement> movements = const [],
}) async {
  final harness = _Harness(sales: sales, movements: movements);
  addTearDown(harness.dispose);
  await harness.settle();
  return harness;
}

void main() {
  group('outcome enablement', () {
    test('without returns or payments every outcome is enabled', () async {
      final h = await _start();

      expect(h.state.isOutcomeEnabled(_absent), isTrue);
      expect(h.state.isOutcomeEnabled(_reschedule), isTrue);
      expect(h.state.isOutcomeEnabled(_refused), isTrue);
    });

    test('returns disable absent but not reschedule or a refusal', () async {
      final h = await _start(movements: [_return]);

      expect(h.state.hasReturns, isTrue);
      expect(h.state.isOutcomeEnabled(_absent), isFalse);
      expect(h.state.isOutcomeEnabled(_reschedule), isTrue);
      expect(h.state.isOutcomeEnabled(_refused), isTrue);
    });

    test('payments disable absent and reschedule', () async {
      final h = await _start();
      h.payments.add([_payment]);
      await h.settle();

      expect(h.state.hasPayments, isTrue);
      expect(h.state.isOutcomeEnabled(_absent), isFalse);
      expect(h.state.isOutcomeEnabled(_reschedule), isFalse);
    });

    test(
      'a cancelled payment does not disable absent and reschedule',
      () async {
        final h = await _start();
        h.payments.add([_payment]);
        await h.settle();

        h.payments.add([_payment.copyWithCancelled()]);
        await h.settle();

        expect(h.state.hasPayments, isFalse);
        expect(h.state.isOutcomeEnabled(_absent), isTrue);
        expect(h.state.isOutcomeEnabled(_reschedule), isTrue);
      },
    );

    test('a confirmed payment next to a cancelled one still disables '
        'absent and reschedule', () async {
      final h = await _start();

      h.payments.add([
        _payment.copyWithCancelled(),
        _payment.copyWithId('pay-2'),
      ]);
      await h.settle();

      expect(h.state.hasPayments, isTrue);
      expect(h.state.isOutcomeEnabled(_absent), isFalse);
      expect(h.state.isOutcomeEnabled(_reschedule), isFalse);
    });

    test('a disabled outcome cannot be selected', () async {
      final h = await _start(movements: [_return]);

      h.session.selectOutcome(_absent);

      expect(h.state.selectedOutcome, isNull);
    });
  });

  group('reschedule cleared by activity', () {
    test('a selected reschedule is cleared when a payment appears', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);
      expect(h.state.isRescheduleSelected, isTrue);

      h.payments.add([_payment]);
      await h.settle();

      expect(h.state.selectedOutcome, isNull);
      expect(h.state.isRescheduleSelected, isFalse);
    });

    test('an outcome that does not reschedule stays selected', () async {
      final h = await _start();
      h.session.selectOutcome(_absent);

      h.payments.add([_payment]);
      await h.settle();

      expect(h.state.selectedOutcome, _absent);
    });
  });

  group('reschedule after a container return (S2)', () {
    test('selecting reschedule picks the first other day and today is '
        'not offered', () async {
      final h = await _start(movements: [_return]);

      h.session.selectOutcome(_reschedule);

      expect(h.state.isRescheduleSelected, isTrue);
      expect(h.state.allowsRescheduleToday, isFalse);
      expect(h.state.rescheduleDay, DateTime(2026, 10, 29));
      expect(h.state.rescheduleDayError, isNull);
    });

    test('going back to today is ignored', () async {
      final h = await _start(movements: [_return]);
      h.session.selectOutcome(_reschedule);
      h.session.selectRescheduleDay(DateTime(2026, 10, 30));

      h.session.selectRescheduleDay(null);

      expect(h.state.rescheduleDay, DateTime(2026, 10, 30));
    });

    test(
      'closing records the visit rescheduled to that day as absent',
      () async {
        final h = await _start(movements: [_return]);
        h.session.selectOutcome(_reschedule);
        h.session.selectRescheduleDay(DateTime(2026, 10, 30));

        final result = await h.session.close();

        final call = h.useCase.calls.single;
        expect(call.rescheduleAt, isNull);
        expect(call.rescheduleToDay?.day, DateTime(2026, 10, 30));
        expect(call.nextStatus, StopStatus.absent);
        expect(call.outcomeId, 2);
        expect(result, isA<VisitRescheduledToDay>());
      },
    );

    test('a return clears a reschedule for later today, not one for '
        'another day', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);

      h.movements = [_return];
      h.container.invalidate(visitMovementsProvider('s-1'));
      await h.settle();

      expect(h.state.selectedOutcome, isNull);

      h.session.selectOutcome(_reschedule);
      h.session.selectRescheduleDay(DateTime(2026, 10, 30));
      h.container.invalidate(visitMovementsProvider('s-1'));
      await h.settle();

      expect(h.state.selectedOutcome, _reschedule);
      expect(h.state.rescheduleDay, DateTime(2026, 10, 30));
    });

    test('without returns today stays the default', () async {
      final h = await _start();

      h.session.selectOutcome(_reschedule);

      expect(h.state.allowsRescheduleToday, isTrue);
      expect(h.state.rescheduleDay, isNull);
    });
  });

  group('canClose and nextStatus', () {
    test('a visit without sales needs an outcome to close', () async {
      final h = await _start();
      expect(h.state.canClose, isFalse);

      h.session.selectOutcome(_absent);

      expect(h.state.canClose, isTrue);
    });

    test('a visit with sales can close without an outcome', () async {
      final h = await _start(sales: [_sale]);

      expect(h.state.hasSales, isTrue);
      expect(h.state.canClose, isTrue);
      expect(h.state.nextStatus, StopStatus.done);
    });

    test('a visit whose only sale was cancelled needs an outcome to '
        'close', () async {
      final h = await _start(sales: [_sale]);
      expect(h.state.hasSales, isTrue);

      h.sales.add([_cancelledSale]);
      await h.settle();

      expect(h.state.hasSales, isFalse);
      expect(h.state.canClose, isFalse);
      h.session.selectOutcome(_refused);
      expect(h.state.canClose, isTrue);
    });

    test('activity keeps the choices already made', () async {
      final h = await _start();
      h.session.selectOutcome(_absent);
      h.session.selectSaleMode();

      h.sales.add([_cancelledSale]);
      h.payments.add([_payment.copyWithCancelled()]);
      await h.settle();

      expect(h.state.selectedOutcome, _absent);
      expect(h.state.isSaleSelected, isTrue);
    });

    test('a reschedule closes the stop as absent, any other outcome as '
        'done', () async {
      final h = await _start();

      h.session.selectOutcome(_reschedule);
      expect(h.state.nextStatus, StopStatus.absent);

      h.session.selectOutcome(_absent);
      expect(h.state.nextStatus, StopStatus.done);
    });

    test(
      'in sale mode without sales the primary action starts a sale',
      () async {
        final h = await _start();
        expect(h.state.startsSale, isFalse);

        h.session.selectSaleMode();
        expect(h.state.startsSale, isTrue);
        expect(h.state.visitType, VisitType.sale);

        h.session.selectVisitMode();
        expect(h.state.startsSale, isFalse);
        expect(h.state.visitType, VisitType.visit);
      },
    );
  });

  group('reschedule time', () {
    test('the picker starts one hour after now', () async {
      final h = await _start();

      expect(
        h.session.initialRescheduleTime(),
        const TimeOfDay(hour: 11, minute: 0),
      );
    });

    test('a time not later than now is rejected as notLater', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);

      h.session.setRescheduleTime(const TimeOfDay(hour: 9, minute: 30));

      expect(h.state.rescheduleTime, const TimeOfDay(hour: 9, minute: 30));
      expect(h.state.rescheduleError, RescheduleTimeError.notLater);
    });

    test('a later time today clears the error', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);
      h.session.setRescheduleTime(const TimeOfDay(hour: 9, minute: 30));

      h.session.setRescheduleTime(const TimeOfDay(hour: 11, minute: 15));

      expect(h.state.rescheduleError, isNull);
      expect(
        h.session.initialRescheduleTime(),
        const TimeOfDay(hour: 11, minute: 15),
      );
    });

    test('closing today without a time reschedules for today without a '
        'time (S4)', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);

      final result = await h.session.close(observations: 'Volver más tarde');

      expect(h.state.rescheduleError, isNull);
      expect(result, isA<VisitRescheduled>().having((r) => r.at, 'at', null));
      final call = h.useCase.calls.single;
      expect(call.rescheduleToday, isTrue);
      expect(call.rescheduleAt, isNull);
      expect(call.rescheduleToDay, isNull);
      expect(call.nextStatus, StopStatus.absent);
      expect(call.outcomeId, 2);
      expect(call.observations, 'Volver más tarde');
    });

    test('without a time the state shows no time error (S4)', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);
      h.session.selectRescheduleDay(DateTime(2026, 10, 30));

      h.session.selectRescheduleDay(null);

      expect(h.state.rescheduleTime, isNull);
      expect(h.state.rescheduleError, isNull);
    });

    test('a time that became past before closing is rejected', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);
      h.session.setRescheduleTime(const TimeOfDay(hour: 10, minute: 30));
      h.now = DateTime(2026, 10, 28, 10, 45);

      final result = await h.session.close();

      expect(result, isA<VisitCloseRejected>());
      expect(h.state.rescheduleError, RescheduleTimeError.notLater);
      expect(h.useCase.calls, isEmpty);
    });

    test('a ValidationFailure for the time while saving shows the reason '
        'inline', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);
      h.session.setRescheduleTime(const TimeOfDay(hour: 10, minute: 30));
      h.useCase.error = const ValidationFailure('x');
      h.useCase.gate = Completer<void>();

      final closing = h.session.close();
      h.now = DateTime(2026, 10, 28, 10, 45);
      h.useCase.gate!.complete();
      final result = await closing;

      expect(result, isA<VisitCloseRejected>());
      expect(h.state.rescheduleError, RescheduleTimeError.notLater);
      expect(h.state.isClosing, isFalse);
    });
  });

  // The clock is Wednesday 2026-10-28 10:00: the window runs to Wednesday
  // 2026-11-04 and Sunday 2026-11-01 has no delivery.
  group('reschedule day', () {
    test('today is the default and the options come from the clock', () async {
      final h = await _start();

      expect(h.state.rescheduleDay, isNull);
      expect(h.state.rescheduleDayError, isNull);
      expect(h.session.rescheduleDayOptions, rescheduleDays(h.now));
      expect(h.session.rescheduleDayOptions.first, DateTime(2026, 10, 29));
    });

    test('another day is stored as a date and clears the time error', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);
      h.session.setRescheduleTime(const TimeOfDay(hour: 9, minute: 30));
      expect(h.state.rescheduleError, RescheduleTimeError.notLater);

      h.session.selectRescheduleDay(DateTime(2026, 10, 30, 15, 20));

      expect(h.state.rescheduleDay, DateTime(2026, 10, 30));
      expect(h.state.rescheduleDayError, isNull);
      expect(h.state.rescheduleError, isNull);
    });

    test('any time of another day is valid', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);
      h.session.selectRescheduleDay(DateTime(2026, 10, 30));

      h.session.setRescheduleTime(const TimeOfDay(hour: 8, minute: 0));

      expect(h.state.rescheduleError, isNull);
    });

    test('going back to today checks the time again', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);
      h.session.selectRescheduleDay(DateTime(2026, 10, 30));
      h.session.setRescheduleTime(const TimeOfDay(hour: 9, minute: 30));

      h.session.selectRescheduleDay(null);

      expect(h.state.rescheduleDay, isNull);
      expect(h.state.rescheduleDayError, isNull);
      expect(h.state.rescheduleError, RescheduleTimeError.notLater);
    });

    test('a Sunday is rejected and closing saves nothing', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);

      h.session.selectRescheduleDay(DateTime(2026, 11, 1));

      expect(h.state.rescheduleDayError, RescheduleDayError.sunday);
      final result = await h.session.close();
      expect(result, isA<VisitCloseRejected>());
      expect(h.state.rescheduleDayError, RescheduleDayError.sunday);
      expect(h.useCase.calls, isEmpty);
    });

    test('a day past the window is rejected and closing saves '
        'nothing', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);

      h.session.selectRescheduleDay(DateTime(2026, 11, 5));

      expect(h.state.rescheduleDayError, RescheduleDayError.outOfRange);
      final result = await h.session.close();
      expect(result, isA<VisitCloseRejected>());
      expect(h.useCase.calls, isEmpty);
    });

    test('a day that left the window before closing is rejected', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);
      h.session.selectRescheduleDay(DateTime(2026, 10, 29));
      h.now = DateTime(2026, 10, 29, 0, 5);

      final result = await h.session.close();

      expect(result, isA<VisitCloseRejected>());
      expect(h.state.rescheduleDayError, RescheduleDayError.outOfRange);
      expect(h.useCase.calls, isEmpty);
    });

    test('another day without a time is recorded without a time', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);
      h.session.selectRescheduleDay(DateTime(2026, 10, 30));

      final result = await h.session.close(observations: 'Pasar el viernes');

      final call = h.useCase.calls.single;
      expect(call.rescheduleAt, isNull);
      expect(call.rescheduleToDay?.day, DateTime(2026, 10, 30));
      expect(call.rescheduleToDay?.hasTime, isFalse);
      expect(call.nextStatus, StopStatus.absent);
      expect(call.outcomeId, 2);
      expect(call.observations, 'Pasar el viernes');
      expect(
        result,
        isA<VisitRescheduledToDay>()
            .having((r) => r.to.day, 'day', DateTime(2026, 10, 30))
            .having((r) => r.to.hasTime, 'hasTime', isFalse),
      );
    });

    test('another day with a time is recorded with that time', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);
      h.session.selectRescheduleDay(DateTime(2026, 11, 4));
      h.session.setRescheduleTime(const TimeOfDay(hour: 8, minute: 45));

      final result = await h.session.close();

      final to = h.useCase.calls.single.rescheduleToDay!;
      expect(to.day, DateTime(2026, 11, 4));
      expect(to.hour, 8);
      expect(to.minute, 45);
      expect(h.useCase.calls.single.rescheduleAt, isNull);
      expect(
        result,
        isA<VisitRescheduledToDay>().having((r) => r.to.hour, 'hour', 8),
      );
    });

    test('a ValidationFailure for the day while saving shows the reason '
        'inline', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);
      h.session.selectRescheduleDay(DateTime(2026, 10, 29));
      h.useCase.error = const ValidationFailure('x');
      h.useCase.gate = Completer<void>();

      final closing = h.session.close();
      h.now = DateTime(2026, 10, 29, 0, 5);
      h.useCase.gate!.complete();
      final result = await closing;

      expect(result, isA<VisitCloseRejected>());
      expect(h.state.rescheduleDayError, RescheduleDayError.outOfRange);
      expect(h.state.isClosing, isFalse);
    });

    test('a ValidationFailure with the day still valid is a failure', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);
      h.session.selectRescheduleDay(DateTime(2026, 10, 30));
      const failure = ValidationFailure('x');
      h.useCase.error = failure;

      final result = await h.session.close();

      expect(
        result,
        isA<VisitCloseFailed>().having((r) => r.error, 'error', failure),
      );
      expect(h.state.rescheduleDayError, isNull);
      expect(h.state.isClosing, isFalse);
    });
  });

  group('close', () {
    test('a plain visit records the outcome and the note and closes as '
        'done', () async {
      final h = await _start();
      h.session.selectOutcome(_absent);

      final result = await h.session.close(observations: 'No estaba');

      expect(result, isA<VisitClosed>());
      final call = h.useCase.calls.single;
      expect(call.stopId, 's-1');
      expect(call.customerId, 'c-1');
      expect(call.visitType, VisitType.visit);
      expect(call.nextStatus, StopStatus.done);
      expect(call.outcomeId, 1);
      expect(call.observations, 'No estaba');
      expect(call.rescheduleAt, isNull);
      expect(h.state.isClosing, isTrue);
    });

    test('an empty note is not recorded', () async {
      final h = await _start();
      h.session.selectOutcome(_absent);

      await h.session.close();

      expect(h.useCase.calls.single.observations, isNull);
    });

    test('a visit with sales records no outcome', () async {
      final h = await _start(sales: [_sale]);

      final result = await h.session.close();

      expect(result, isA<VisitClosedWithSales>());
      expect(h.useCase.calls.single.outcomeId, isNull);
      expect(h.useCase.calls.single.nextStatus, StopStatus.done);
    });

    test('a reschedule records the chosen time today', () async {
      final h = await _start();
      h.session.selectOutcome(_reschedule);
      h.session.setRescheduleTime(const TimeOfDay(hour: 11, minute: 15));

      final result = await h.session.close();

      final at = DateTime(2026, 10, 28, 11, 15);
      expect(result, isA<VisitRescheduled>().having((r) => r.at, 'at', at));
      expect(h.useCase.calls.single.rescheduleAt, at);
      expect(h.useCase.calls.single.rescheduleToday, isTrue);
      expect(h.useCase.calls.single.nextStatus, StopStatus.absent);
      expect(h.useCase.calls.single.outcomeId, 2);
      expect(h.useCase.calls.single.rescheduleToDay, isNull);
    });

    test('a failure is reported and the visit can be closed again', () async {
      final h = await _start();
      h.session.selectOutcome(_absent);
      final failure = StorageFailure(Exception('boom'));
      h.useCase.error = failure;

      final result = await h.session.close();

      expect(
        result,
        isA<VisitCloseFailed>().having((r) => r.error, 'error', failure),
      );
      expect(h.state.isClosing, isFalse);
      expect(h.state.rescheduleError, isNull);
    });

    test('a second close while saving runs the use case once', () async {
      final h = await _start();
      h.session.selectOutcome(_absent);
      h.useCase.gate = Completer<void>();

      final first = h.session.close();
      expect(h.state.isClosing, isTrue);
      final second = await h.session.close();
      h.useCase.gate!.complete();
      await first;

      expect(second, isA<VisitCloseRejected>());
      expect(h.useCase.calls, hasLength(1));
    });

    test('a visit that cannot close saves nothing', () async {
      final h = await _start();

      final result = await h.session.close();

      expect(result, isA<VisitCloseRejected>());
      expect(h.useCase.calls, isEmpty);
    });
  });
}
