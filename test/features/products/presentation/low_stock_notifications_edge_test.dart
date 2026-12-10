import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:app/core/notifications/phone_notifications.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/features/products/data/low_stock_notification_log.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/products/presentation/providers/product_list_provider.dart';
import 'package:app/features/products/presentation/widgets/low_stock_notifications_host.dart';

class _Fake implements PhoneNotifications {
  final shown = <String>[];
  int permissionRequests = 0;
  bool failShow = false;
  bool failPermission = false;
  @override
  Future<void> initialize() async {}
  @override
  Future<void> requestPermission() async {
    permissionRequests++;
    if (failPermission) throw Exception('denied');
  }

  @override
  Future<void> show({
    required int id,
    required PhoneNotificationChannel channel,
    required String title,
    required String body,
  }) async {
    if (failShow) throw Exception('boom');
    shown.add(body);
  }
}

Product _p(String id, String name, int? available) =>
    Product(id: id, name: name, unitLabel: 'u', price: 1000, available: available);

void main() {
  late _Fake fake;
  late StreamController<List<Product>> products;
  late DateTime now;
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    fake = _Fake();
    products = StreamController<List<Product>>.broadcast();
    now = DateTime(2026, 12, 9, 10);
  });
  tearDown(() => products.close());

  Widget host(Widget child) => ProviderScope(
        overrides: [
          phoneNotificationsProvider.overrideWithValue(fake),
          productListProvider.overrideWith((ref) => products.stream),
          clockProvider.overrideWithValue(() => now),
        ],
        child: LowStockNotificationsHost(child: child),
      );

  Future<void> emit(WidgetTester t, List<Product> l) async {
    await t.runAsync(() async {
      products.add(l);
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  }

  testWidgets('boundary: 5 is low and notified, 6 is not', (t) async {
    await t.pumpWidget(host(const SizedBox()));
    await emit(t, [_p('a', 'Bidón 20L', 6)]);
    expect(fake.shown, isEmpty);
    await emit(t, [_p('a', 'Bidón 20L', 5)]);
    expect(fake.shown, ['Bidón 20L: quedan 5']);
  });

  testWidgets('untracked product and unknown stock never notify', (t) async {
    await t.pumpWidget(host(const SizedBox()));
    await emit(t, [_p('s', 'Soda 1.5L', 0), _p('b', 'Bidón 12L', null), _p('c', 'Bidón 120L', 1)]);
    expect(fake.shown, isEmpty);
  });

  testWidgets('two quick emissions notify once', (t) async {
    await t.pumpWidget(host(const SizedBox()));
    await t.runAsync(() async {
      products.add([_p('a', 'Bidón 20L', 4)]);
      products.add([_p('a', 'Bidón 20L', 20)]);
      products.add([_p('a', 'Bidón 20L', 3)]);
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await t.pump();
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    expect(fake.shown, hasLength(1));
  });

  testWidgets('a rebuild of the parent does not ask permission again', (t) async {
    await t.pumpWidget(host(const SizedBox()));
    await t.pumpWidget(host(const SizedBox(width: 1)));
    await t.pump();
    expect(fake.permissionRequests, 1);
  });

  testWidgets('a refused permission and a failing show do not break, and a later entry retries', (t) async {
    fake.failPermission = true;
    fake.failShow = true;
    await t.pumpWidget(host(const SizedBox()));
    await emit(t, [_p('a', 'Bidón 20L', 4)]);
    expect(fake.shown, isEmpty);
    expect(t.takeException(), isNull);
    fake.failShow = false;
    await emit(t, [_p('a', 'Bidón 20L', 20)]);
    await emit(t, [_p('a', 'Bidón 20L', 4)]);
    expect(fake.shown, ['Bidón 20L: quedan 4']);
  });

  testWidgets('a malformed log still notifies', (t) async {
    FlutterSecureStorage.setMockInitialValues({LowStockNotificationLog.storageKey: '{not json'});
    await t.pumpWidget(host(const SizedBox()));
    await emit(t, [_p('a', 'Bidón 20L', 4)]);
    expect(fake.shown, ['Bidón 20L: quedan 4']);
  });

  testWidgets('the log drops earlier days', (t) async {
    FlutterSecureStorage.setMockInitialValues({LowStockNotificationLog.storageKey: '{"old":"2026-12-01"}'});
    await t.pumpWidget(host(const SizedBox()));
    await emit(t, [_p('a', 'Bidón 20L', 4)]);
    final saved = await t.runAsync(() => const FlutterSecureStorage().read(key: LowStockNotificationLog.storageKey));
    expect(saved, '{"a":"2026-12-09"}');
  });
}
