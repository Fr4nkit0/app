import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/notifications/phone_notifications.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/products/presentation/providers/product_list_provider.dart';
import 'package:app/features/products/presentation/widgets/low_stock_notifications_host.dart';

class _ShownNotification {
  const _ShownNotification(this.id, this.channel, this.title, this.body);
  final int id;
  final PhoneNotificationChannel channel;
  final String title;
  final String body;
}

class _FakePhoneNotifications implements PhoneNotifications {
  final shown = <_ShownNotification>[];
  int permissionRequests = 0;

  @override
  Future<void> initialize() async {}

  @override
  Future<void> requestPermission() async => permissionRequests++;

  @override
  Future<void> show({
    required int id,
    required PhoneNotificationChannel channel,
    required String title,
    required String body,
  }) async => shown.add(_ShownNotification(id, channel, title, body));
}

Product _product(String id, String name, int available) => Product(
  id: id,
  name: name,
  unitLabel: 'u',
  price: 1000,
  available: available,
);

void main() {
  late _FakePhoneNotifications notifications;
  late StreamController<List<Product>> products;
  late DateTime now;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    notifications = _FakePhoneNotifications();
    products = StreamController<List<Product>>.broadcast();
    now = DateTime(2026, 12, 9, 10);
  });

  tearDown(() => products.close());

  Future<void> pumpHost(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          phoneNotificationsProvider.overrideWithValue(notifications),
          productListProvider.overrideWith((ref) => products.stream),
          clockProvider.overrideWithValue(() => now),
        ],
        child: const LowStockNotificationsHost(child: SizedBox()),
      ),
    );
    await tester.pump();
  }

  Future<void> emit(WidgetTester tester, List<Product> list) async {
    await tester.runAsync(() async {
      products.add(list);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
  }

  testWidgets('asks for the notification permission when mounted', (
    tester,
  ) async {
    await pumpHost(tester);

    expect(notifications.permissionRequests, 1);
  });

  testWidgets('notifies a jug when it enters the low-stock set', (
    tester,
  ) async {
    await pumpHost(tester);
    await emit(tester, [_product('a', 'Bidón 20L', 8)]);
    expect(notifications.shown, isEmpty);

    await emit(tester, [_product('a', 'Bidón 20L', 4)]);

    expect(notifications.shown, hasLength(1));
    final shown = notifications.shown.single;
    expect(shown.title, 'Stock bajo en el camión');
    expect(shown.body, 'Bidón 20L: quedan 4');
    expect(shown.channel.id, 'low_stock');
    expect(shown.channel.name, 'Stock bajo');
  });

  testWidgets('does not notify again while the jug stays low', (tester) async {
    await pumpHost(tester);
    await emit(tester, [_product('a', 'Bidón 20L', 4)]);
    await emit(tester, [_product('a', 'Bidón 20L', 3)]);
    await emit(tester, [_product('a', 'Bidón 20L', 2)]);

    expect(notifications.shown.map((n) => n.body), ['Bidón 20L: quedan 4']);
  });

  testWidgets('does not notify again the same day after a restock', (
    tester,
  ) async {
    await pumpHost(tester);
    await emit(tester, [_product('a', 'Bidón 20L', 4)]);
    await emit(tester, [_product('a', 'Bidón 20L', 20)]);
    await emit(tester, [_product('a', 'Bidón 20L', 5)]);

    expect(notifications.shown, hasLength(1));
  });

  testWidgets('does not notify again the same day after an app restart', (
    tester,
  ) async {
    await pumpHost(tester);
    await emit(tester, [_product('a', 'Bidón 20L', 4)]);
    expect(notifications.shown, hasLength(1));

    await tester.pumpWidget(const SizedBox());
    await pumpHost(tester);
    await emit(tester, [_product('a', 'Bidón 20L', 4)]);

    expect(notifications.shown, hasLength(1));
  });

  testWidgets('notifies again when the jug enters the low set on a new day', (
    tester,
  ) async {
    await pumpHost(tester);
    await emit(tester, [_product('a', 'Bidón 20L', 4)]);
    await emit(tester, [_product('a', 'Bidón 20L', 20)]);

    now = DateTime(2026, 12, 10, 8);
    await emit(tester, [_product('a', 'Bidón 20L', 3)]);

    expect(notifications.shown.map((n) => n.body), [
      'Bidón 20L: quedan 4',
      'Bidón 20L: quedan 3',
    ]);
  });

  testWidgets('notifies each entering jug once with its own id', (
    tester,
  ) async {
    await pumpHost(tester);
    await emit(tester, [
      _product('a', 'Bidón 20L', 4),
      _product('b', 'Bidón 12L', 1),
      _product('c', 'Soda 1.5L', 0),
    ]);

    expect(notifications.shown.map((n) => n.body), [
      'Bidón 20L: quedan 4',
      'Bidón 12L: queda 1',
    ]);
    expect(notifications.shown[0].id, isNot(notifications.shown[1].id));
  });

  test('the signed-in shell mounts the host', () {
    final shell = File('lib/main.dart').readAsStringSync();

    expect(shell, contains('LowStockNotificationsHost('));
  });
}
