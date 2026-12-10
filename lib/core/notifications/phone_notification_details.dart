import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'package:app/core/notifications/phone_notification_channel.dart';
import 'package:app/core/theme/marilin_tokens.dart';

/// Monochrome status-bar icon (res/drawable/ic_stat_marilin.xml). Android
/// paints small icons from their alpha only, so the colored launcher icon
/// would show as a blank circle. Kept from shrinking by res/raw/keep.xml.
const notificationSmallIcon = 'ic_stat_marilin';

const androidInitializationSettings = AndroidInitializationSettings(
  notificationSmallIcon,
);

/// How a notification of [channel] looks on Android: Marilin's icon and
/// accent, the full [body] (plus the channel's hint) when expanded.
AndroidNotificationDetails androidNotificationDetails({
  required PhoneNotificationChannel channel,
  required String title,
  required String body,
}) {
  final hint = channel.hint;
  return AndroidNotificationDetails(
    channel.id,
    channel.name,
    icon: notificationSmallIcon,
    color: MarilinColors.brandBlue,
    colorized: false,
    importance: Importance.high,
    priority: Priority.high,
    category: AndroidNotificationCategory.status,
    ticker: title,
    subText: channel.subText,
    styleInformation: BigTextStyleInformation(
      hint == null ? body : '$body\n$hint',
      contentTitle: title,
    ),
  );
}
