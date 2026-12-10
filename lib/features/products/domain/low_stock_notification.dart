import 'package:app/core/notifications/phone_notification_channel.dart';
import 'package:app/features/products/domain/models/product.dart';

/// Low truck stock is told with a phone notification (S7).
const lowStockChannel = PhoneNotificationChannel(
  id: 'low_stock',
  name: 'Stock bajo',
  subText: 'Camión',
  hint: 'Reponé antes de la próxima parada.',
);

const lowStockNotificationTitle = 'Stock bajo en el camión';

/// "Bidón 20L: quedan 4", or "queda 1" for the last unit.
String lowStockNotificationBody(Product jug) {
  final left = jug.available ?? 0;
  return left == 1 ? '${jug.name}: queda 1' : '${jug.name}: quedan $left';
}

/// [moment]'s local date as yyyy-MM-dd, the unit of "once per day".
String calendarDay(DateTime moment) {
  String two(int n) => n.toString().padLeft(2, '0');
  return '${moment.year}-${two(moment.month)}-${two(moment.day)}';
}

/// A stable, non-negative notification id per product, so a new
/// notification of the same jug replaces the previous one.
///
/// FNV-1a over the id: [String.hashCode] is not guaranteed across runs.
int lowStockNotificationId(String productId) {
  var hash = 0x811c9dc5;
  for (final unit in productId.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0x7fffffff;
  }
  return hash;
}

/// The jugs of [low] to notify: those that entered the low set (not in
/// [previouslyLow]) and were not notified on [today] according to
/// [lastNotifiedDay] (product id -> [calendarDay]). Keeps [low]'s order.
List<Product> jugsToNotify({
  required Set<String> previouslyLow,
  required List<Product> low,
  required Map<String, String> lastNotifiedDay,
  required String today,
}) => [
  for (final jug in low)
    if (!previouslyLow.contains(jug.id) && lastNotifiedDay[jug.id] != today)
      jug,
];
