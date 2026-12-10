import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:app/core/network/dio_client.dart';

/// The day each jug was last notified as low, kept on the phone so an app
/// restart does not repeat the same day's notification.
class LowStockNotificationLog {
  const LowStockNotificationLog(this._storage);

  static const storageKey = 'low_stock_notified_days';

  final FlutterSecureStorage _storage;

  /// Product id -> calendar day (yyyy-MM-dd) of its last notification.
  Future<Map<String, String>> read() async {
    final saved = await _storage.read(key: storageKey);
    if (saved == null) return {};
    try {
      final decoded = jsonDecode(saved);
      if (decoded is! Map) return {};
      return {
        for (final entry in decoded.entries)
          if (entry.value is String) '${entry.key}': entry.value as String,
      };
    } on FormatException {
      return {};
    }
  }

  /// Records [productIds] as notified on [day]. Earlier days are dropped:
  /// only [day]'s entries decide whether to notify again.
  Future<void> markNotified(Iterable<String> productIds, String day) async {
    final days = {
      for (final entry in (await read()).entries)
        if (entry.value == day) entry.key: entry.value,
      for (final id in productIds) id: day,
    };
    await _storage.write(key: storageKey, value: jsonEncode(days));
  }
}

final lowStockNotificationLogProvider = Provider<LowStockNotificationLog>(
  (ref) => LowStockNotificationLog(ref.watch(secureStorageProvider)),
);
