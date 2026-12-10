import 'package:flutter_test/flutter_test.dart';
import 'package:app/features/products/domain/low_stock_notification.dart';
import 'package:app/features/products/domain/models/product.dart';

Product _jug(String id, int available, {String name = 'Bidón 20L'}) => Product(
  id: id,
  name: name,
  unitLabel: 'u',
  price: 1000,
  available: available,
);

void main() {
  group('jugsToNotify', () {
    test('a jug that enters the low set is notified', () {
      final due = jugsToNotify(
        previouslyLow: const {},
        low: [_jug('a', 4)],
        lastNotifiedDay: const {},
        today: '2026-12-09',
      );

      expect(due.map((p) => p.id), ['a']);
    });

    test('a jug that was already low is not notified again', () {
      final due = jugsToNotify(
        previouslyLow: const {'a'},
        low: [_jug('a', 3)],
        lastNotifiedDay: const {},
        today: '2026-12-09',
      );

      expect(due, isEmpty);
    });

    test('a jug already notified today is not notified again', () {
      final due = jugsToNotify(
        previouslyLow: const {},
        low: [_jug('a', 4)],
        lastNotifiedDay: const {'a': '2026-12-09'},
        today: '2026-12-09',
      );

      expect(due, isEmpty);
    });

    test('a jug notified on an earlier day is notified again', () {
      final due = jugsToNotify(
        previouslyLow: const {},
        low: [_jug('a', 4)],
        lastNotifiedDay: const {'a': '2026-12-08'},
        today: '2026-12-09',
      );

      expect(due.map((p) => p.id), ['a']);
    });

    test('only the entering jugs are notified, in the given order', () {
      final due = jugsToNotify(
        previouslyLow: const {'b'},
        low: [_jug('c', 1), _jug('b', 2), _jug('a', 5)],
        lastNotifiedDay: const {},
        today: '2026-12-09',
      );

      expect(due.map((p) => p.id), ['c', 'a']);
    });
  });

  test('calendarDay is the local date as yyyy-MM-dd', () {
    expect(calendarDay(DateTime(2026, 3, 7, 23, 59)), '2026-03-07');
    expect(calendarDay(DateTime(2026, 12, 9)), '2026-12-09');
  });

  test(
    'the notification reads "Stock bajo en el camión" and the stock left',
    () {
      expect(lowStockNotificationTitle, 'Stock bajo en el camión');
      expect(lowStockNotificationBody(_jug('a', 4)), 'Bidón 20L: quedan 4');
      expect(lowStockNotificationBody(_jug('a', 1)), 'Bidón 20L: queda 1');
      expect(lowStockNotificationBody(_jug('a', 0)), 'Bidón 20L: quedan 0');
    },
  );

  test('the channel is "low_stock" named "Stock bajo"', () {
    expect(lowStockChannel.id, 'low_stock');
    expect(lowStockChannel.name, 'Stock bajo');
  });

  test('the channel shows "Camión" and a restock hint', () {
    expect(lowStockChannel.subText, 'Camión');
    expect(lowStockChannel.hint, 'Reponé antes de la próxima parada.');
  });

  test('each jug keeps one stable notification id', () {
    expect(lowStockNotificationId('a'), lowStockNotificationId('a'));
    expect(lowStockNotificationId('a'), isNot(lowStockNotificationId('b')));
    expect(lowStockNotificationId('some-long-uuid'), greaterThanOrEqualTo(0));
  });
}
