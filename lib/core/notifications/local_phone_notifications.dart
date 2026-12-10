import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:app/core/notifications/phone_notifications.dart';

/// [PhoneNotifications] on top of flutter_local_notifications.
class LocalPhoneNotifications implements PhoneNotifications {
  LocalPhoneNotifications._();

  /// One plugin per process: started in main() and shared by the providers.
  static final instance = LocalPhoneNotifications._();

  final _plugin = FlutterLocalNotificationsPlugin();
  Future<void>? _initialized;

  @override
  Future<void> initialize() => _initialized ??= _plugin
      .initialize(
        settings: const InitializationSettings(
          // The launcher icon, so the notification is recognisable as Marilin.
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          // Permission is asked in requestPermission(), after sign-in.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
      )
      .then((_) {});

  @override
  Future<void> requestPermission() async {
    await initialize();
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android != null) {
      if (await android.areNotificationsEnabled() ?? false) return;
      await android.requestNotificationsPermission();
      return;
    }
    await _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >()
        ?.requestPermissions(alert: true, badge: true, sound: true);
  }

  @override
  Future<void> show({
    required int id,
    required PhoneNotificationChannel channel,
    required String title,
    required String body,
  }) async {
    await initialize();
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          importance: Importance.high,
          priority: Priority.high,
        ),
        iOS: const DarwinNotificationDetails(),
      ),
    );
  }
}
