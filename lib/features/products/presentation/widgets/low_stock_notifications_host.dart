import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/notifications/phone_notifications.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/features/products/data/low_stock_notification_log.dart';
import 'package:app/features/products/domain/low_stock_notification.dart';
import 'package:app/features/products/domain/models/product.dart';
import 'package:app/features/products/presentation/providers/product_list_provider.dart';

/// Raises a phone notification when a truck jug enters the low-stock set
/// (S7), at most once per jug per day, for as long as the signed-in shell is
/// mounted. Asks for the notification permission when first mounted.
class LowStockNotificationsHost extends ConsumerStatefulWidget {
  const LowStockNotificationsHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LowStockNotificationsHost> createState() =>
      _LowStockNotificationsHostState();
}

class _LowStockNotificationsHostState
    extends ConsumerState<LowStockNotificationsHost> {
  /// Ids of the jugs that were low at the last check; empty on start, so a
  /// jug already low when the app opens counts as entering (the daily log
  /// keeps it from repeating).
  Set<String> _previouslyLow = const {};

  /// Checks run one after another so two quick stock changes cannot both
  /// read the log before either records its notification.
  Future<void> _queue = Future.value();

  late final ProviderSubscription<List<Product>> _subscription;

  @override
  void initState() {
    super.initState();
    unawaited(
      ref
          .read(phoneNotificationsProvider)
          .requestPermission()
          .catchError((Object _) {}),
    );
    _subscription = ref.listenManual<List<Product>>(
      lowStockJugsProvider,
      (_, low) => _enqueue(low),
      fireImmediately: true,
    );
  }

  void _enqueue(List<Product> low) {
    final previouslyLow = _previouslyLow;
    _previouslyLow = {for (final jug in low) jug.id};
    final notifications = ref.read(phoneNotificationsProvider);
    final log = ref.read(lowStockNotificationLogProvider);
    final today = calendarDay(ref.read(clockProvider)());
    // Best effort: a failed notification must not break the route.
    _queue = _queue
        .then((_) => _notify(notifications, log, previouslyLow, low, today))
        .catchError((Object _) {});
  }

  Future<void> _notify(
    PhoneNotifications notifications,
    LowStockNotificationLog log,
    Set<String> previouslyLow,
    List<Product> low,
    String today,
  ) async {
    if (low.every((jug) => previouslyLow.contains(jug.id))) return;
    final due = jugsToNotify(
      previouslyLow: previouslyLow,
      low: low,
      lastNotifiedDay: await log.read(),
      today: today,
    );
    if (due.isEmpty) return;
    for (final jug in due) {
      await notifications.show(
        id: lowStockNotificationId(jug.id),
        channel: lowStockChannel,
        title: lowStockNotificationTitle,
        body: lowStockNotificationBody(jug),
      );
    }
    await log.markNotified(due.map((jug) => jug.id), today);
  }

  @override
  void dispose() {
    _subscription.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
