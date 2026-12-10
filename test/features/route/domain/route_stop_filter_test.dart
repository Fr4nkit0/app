import 'package:flutter_test/flutter_test.dart';

import 'package:app/features/customers/domain/models/customer.address.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/route/domain/models/route_stop.dart';
import 'package:app/features/route/domain/models/route_stop_filter.dart';
import 'package:app/features/route/domain/models/stop_status.dart';

RouteStop _stop(
  String id,
  String name, {
  List<String?> neighborhoods = const [],
  StopStatus status = StopStatus.pending,
  int? number,
  String? rescheduledFromStopId,
  DateTime? rescheduledFromDate,
  int? routeNumber,
  String? phone,
  String? reference,
}) => RouteStop(
  id: id,
  customer: Customer(
    id: 'c-$id',
    name: name,
    number: number,
    phone: phone,
    addresses: [
      for (final (i, n) in neighborhoods.indexed)
        CustomerAddress(id: 'a-$id-$i', neighborhood: n),
      if (reference != null)
        CustomerAddress(id: 'a-$id-ref', visualReference: reference),
    ],
    preferences: const [],
  ),
  status: status,
  scheduledAt: DateTime(2026, 11, 17, 9),
  rescheduledFromStopId: rescheduledFromStopId,
  rescheduledFromDate: rescheduledFromDate,
  routeNumber: routeNumber,
);

void main() {
  final stops = [
    _stop('1', 'Kiosco Norte', neighborhoods: ['Barrio Güemes']),
    _stop('2', 'Almacén Doña Rosa', neighborhoods: ['Centro']),
    _stop('3', 'Servicio Penitenciario', status: StopStatus.done),
    _stop(
      '4',
      'Panadería Centro',
      neighborhoods: ['centro ', 'Barrio Guemes'],
      status: StopStatus.absent,
    ),
  ];

  List<String> ids(RouteStopFilter filter) => [
    for (final s in filter.apply(stops)) s.id,
  ];

  test('no query, neighborhood or status keeps every stop and is not '
      'active', () {
    expect(RouteStopFilter.none.isActive, isFalse);
    expect(ids(RouteStopFilter.none), ['1', '2', '3', '4']);
    expect(const RouteStopFilter(query: '   ').isActive, isFalse);
  });

  group('query: customer name only', () {
    test('matches the start of a word, ignoring case and accents', () {
      expect(ids(const RouteStopFilter(query: 'almacen')), ['2']);
      expect(ids(const RouteStopFilter(query: 'ROSA')), ['2']);
    });

    test('does not match the neighborhood', () {
      expect(ids(const RouteStopFilter(query: 'guemes')), isEmpty);
    });

    test('a word inside another word does not match ("centro" vs '
        '"Penitenciario")', () {
      expect(ids(const RouteStopFilter(query: 'centro')), ['4']);
    });

    test('letters spread over several words do not match; letters in order '
        'inside one word only show when nothing matches better', () {
      final people = [
        _stop('a', 'Fernando Ruiz'),
        _stop('b', 'Franco Calisaya'),
        _stop('c', 'Mayorista Sur'),
      ];
      List<String> peopleIds(String q) => [
        for (final s in RouteStopFilter(query: q).apply(people)) s.id,
      ];
      expect(peopleIds('franco'), ['b']);
      expect(peopleIds('f'), ['a', 'b']);
      expect(peopleIds('myrst'), ['c']);
      expect(peopleIds('frnc'), ['b']);
    });

    test('every query word must match', () {
      expect(ids(const RouteStopFilter(query: 'kiosco norte')), ['1']);
      expect(ids(const RouteStopFilter(query: 'kiosco rosa')), isEmpty);
    });
  });

  group('query: customer number', () {
    final numbered = [
      _stop('1', 'Kiosco Norte', number: 128),
      _stop('2', 'Almacén 128', number: 12),
      _stop('3', 'Nuevo sin sincronizar'),
    ];
    List<String> numberedIds(String query) => [
      for (final s in RouteStopFilter(query: query).apply(numbered)) s.id,
    ];

    test('digits match the exact number, with or without "#", and still '
        'the name', () {
      expect(numberedIds('128'), ['1', '2']);
      expect(numberedIds('#12'), ['2']);
      expect(numberedIds('129'), isEmpty);
    });

    test('a customer not synced yet has no number: found by name only', () {
      expect(numberedIds('nuevo'), ['3']);
    });
  });

  group('query: phone and address reference (S1, S2)', () {
    final reachable = [
      _stop('p', 'Kiosco Norte', number: 128, phone: '387 587-4823'),
      _stop('r', 'Almacén Rosa', reference: 'Portón verde, frente a la plaza'),
      _stop('n', 'Panadería Sol', phone: '387 111-2222'),
    ];
    List<String> found(String query) => [
      for (final s in RouteStopFilter(query: query).apply(reachable)) s.id,
    ];

    test('six or more digits find the customer whose phone holds them, '
        'with or without spaces, dashes or the area code', () {
      expect(found('3875874823'), ['p']);
      expect(found('387 587-4823'), ['p']);
      expect(found('5874823'), ['p']);
      expect(found('+54 387 5874823'), ['p']);
    });

    test('a few digits are still the customer number, never the phone', () {
      expect(found('128'), ['p']);
      expect(found('4823'), isEmpty);
    });

    test('words that begin words of the address reference find the stop, '
        'ignoring case and accents', () {
      expect(found('porton verde'), ['r']);
      expect(found('PLAZA'), ['r']);
      expect(found('frente plaza'), ['r']);
    });
  });

  group('neighborhood', () {
    test('keeps the stops with an address in it, ignoring case, accents '
        'and spaces', () {
      expect(ids(const RouteStopFilter(neighborhood: 'Barrio Güemes')), [
        '1',
        '4',
      ]);
      expect(ids(const RouteStopFilter(neighborhood: 'Centro')), ['2', '4']);
      expect(const RouteStopFilter(neighborhood: 'Centro').isActive, isTrue);
    });

    test('combines with the query and the status', () {
      expect(
        ids(const RouteStopFilter(query: 'panaderia', neighborhood: 'Centro')),
        ['4'],
      );
      expect(
        ids(
          const RouteStopFilter(
            neighborhood: 'Centro',
            status: StopStatus.pending,
          ),
        ),
        ['2'],
      );
    });
  });

  test('a status keeps only the stops in it', () {
    expect(ids(const RouteStopFilter(status: StopStatus.pending)), ['1', '2']);
    expect(const RouteStopFilter(status: StopStatus.done).isActive, isTrue);
  });

  group('reschedules (S2)', () {
    final day = [
      _stop('1', 'Kiosco Norte'),
      // A same-day replacement: its original is not listed.
      _stop('2', 'Almacén Doña Rosa', rescheduledFromStopId: '0'),
      _stop(
        '3',
        'Servicio Penitenciario',
        status: StopStatus.done,
        rescheduledFromStopId: '9',
      ),
      // Rescheduled to another day: it stays on today's route, closed.
      _stop('4', 'Panadería Centro', status: StopStatus.rescheduled),
    ];

    List<String> idsOf(RouteStopFilter filter) => [
      for (final s in filter.apply(day)) s.id,
    ];

    test('the rescheduled filter keeps each reschedule once: the '
        'replacements and the stops rescheduled to another day', () {
      expect(idsOf(const RouteStopFilter(status: StopStatus.rescheduled)), [
        '2',
        '3',
        '4',
      ]);
    });

    test('a pending replacement counts as visited, not pending, and an '
        'attended one stays visited (L10)', () {
      expect(idsOf(const RouteStopFilter(status: StopStatus.pending)), ['1']);
      expect(idsOf(const RouteStopFilter(status: StopStatus.done)), ['2', '3']);
    });

    test('the counts match the filters and every stop counts once in all', () {
      expect(RouteStopFilter.statusCounts(day), {
        null: 4,
        StopStatus.pending: 1,
        StopStatus.done: 2,
        StopStatus.rescheduled: 3,
      });
    });

    test('«Visitadas» lists a pending replacement in route order with the '
        'visited stops, though the list has it first (L10)', () {
      // The repository lists pending stops first, so A3 leads the list.
      final list = [
        _stop('a3', 'A3', routeNumber: 3, rescheduledFromStopId: 'orig-a3'),
        _stop('a1', 'A1', status: StopStatus.done, routeNumber: 1),
        _stop('a2', 'A2', status: StopStatus.done, routeNumber: 2),
      ];
      expect(
        [
          for (final s in const RouteStopFilter(
            status: StopStatus.done,
          ).apply(list))
            s.id,
        ],
        ['a1', 'a2', 'a3'],
      );
      // «Todas» keeps the list's order.
      expect(
        [for (final s in RouteStopFilter.none.apply(list)) s.id],
        ['a3', 'a1', 'a2'],
      );
    });

    test('a pending replacement shows in «Todas» in its place', () {
      expect(idsOf(RouteStopFilter.none), ['1', '2', '3', '4']);
    });
  });

  group('stops rescheduled from another day (S11)', () {
    final monday = DateTime(2026, 11, 16);
    final day = [
      _stop('1', 'Kiosco Norte'),
      // Came into today's route from Monday's; still to visit.
      _stop('2', 'Almacén Doña Rosa', rescheduledFromDate: monday),
      // Came from Monday's route and is already visited.
      _stop(
        '3',
        'Servicio Penitenciario',
        status: StopStatus.done,
        rescheduledFromDate: monday,
      ),
      _stop('4', 'Panadería Centro', status: StopStatus.rescheduled),
    ];

    List<String> idsOf(RouteStopFilter filter) => [
      for (final s in filter.apply(day)) s.id,
    ];

    test('they are in «Reprogramadas», pending or visited', () {
      expect(RouteStopFilter.hasStatus(day[1], StopStatus.rescheduled), isTrue);
      expect(RouteStopFilter.hasStatus(day[2], StopStatus.rescheduled), isTrue);
      expect(idsOf(const RouteStopFilter(status: StopStatus.rescheduled)), [
        '2',
        '3',
        '4',
      ]);
    });

    test('a pending one stays in «Pendientes» and a visited one in '
        '«Visitadas»', () {
      expect(idsOf(const RouteStopFilter(status: StopStatus.pending)), [
        '1',
        '2',
      ]);
      expect(idsOf(const RouteStopFilter(status: StopStatus.done)), ['3']);
    });

    test('the counts match the filters', () {
      expect(RouteStopFilter.statusCounts(day), {
        null: 4,
        StopStatus.pending: 2,
        StopStatus.done: 1,
        StopStatus.rescheduled: 3,
      });
    });
  });

  test('clearing one part keeps the others', () {
    const filter = RouteStopFilter(
      query: 'kiosco',
      neighborhood: 'Centro',
      status: StopStatus.done,
    );
    expect(filter.withNeighborhood(null).neighborhood, isNull);
    expect(filter.withNeighborhood(null).query, 'kiosco');
    expect(filter.withStatus(null).neighborhood, 'Centro');
    expect(filter.withQuery('').status, StopStatus.done);
  });

  group('neighborhoodsOf', () {
    test('lists each neighborhood once, by name, with how many stops it '
        'has; blank ones are left out', () {
      final list = RouteNeighborhood.of([
        ...stops,
        _stop('5', 'Sin barrio', neighborhoods: ['  ', null]),
      ]);

      expect(
        [for (final n in list) (n.name, n.stopCount)],
        [('Barrio Güemes', 2), ('Centro', 2)],
      );
    });
  });
}
