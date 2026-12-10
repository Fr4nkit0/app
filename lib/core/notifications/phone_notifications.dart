import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/notifications/local_phone_notifications.dart';
import 'package:app/core/notifications/phone_notification_channel.dart';

export 'package:app/core/notifications/phone_notification_channel.dart';

/// System (phone) notifications, behind an interface so features and tests
/// do not depend on the platform plugin.
abstract interface class PhoneNotifications {
  /// Prepares the platform plugin; safe to call more than once.
  Future<void> initialize();

  /// Asks the driver to allow notifications (Android 13+) unless they are
  /// already allowed.
  Future<void> requestPermission();

  /// Shows [title] and [body] in the phone's notification shade. A later
  /// notification with the same [id] replaces this one.
  Future<void> show({
    required int id,
    required PhoneNotificationChannel channel,
    required String title,
    required String body,
  });
}

final phoneNotificationsProvider = Provider<PhoneNotifications>(
  (ref) => LocalPhoneNotifications.instance,
);
