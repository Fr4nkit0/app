import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/notifications/phone_notification_details.dart';
import 'package:app/core/notifications/phone_notifications.dart';
import 'package:app/core/theme/marilin_tokens.dart';

void main() {
  const channel = PhoneNotificationChannel(
    id: 'low_stock',
    name: 'Stock bajo',
    subText: 'Camión',
    hint: 'Reponé antes de la próxima parada.',
  );

  AndroidNotificationDetails build({
    PhoneNotificationChannel notificationChannel = channel,
  }) => androidNotificationDetails(
    channel: notificationChannel,
    title: 'Stock bajo en el camión',
    body: 'Bidón 20L: quedan 3',
  );

  test('the plugin starts with the monochrome status-bar icon', () {
    expect(notificationSmallIcon, 'ic_stat_marilin');
    expect(androidInitializationSettings.defaultIcon, 'ic_stat_marilin');
  });

  test('a notification uses the monochrome icon and the brand accent', () {
    final details = build();

    expect(details.icon, 'ic_stat_marilin');
    expect(details.color, MarilinColors.brandBlue);
    expect(details.colorized, isFalse);
  });

  test('a notification stays on its channel as a high-priority status', () {
    final details = build();

    expect(details.channelId, 'low_stock');
    expect(details.channelName, 'Stock bajo');
    expect(details.importance, Importance.high);
    expect(details.priority, Priority.high);
    expect(details.category, AndroidNotificationCategory.status);
    expect(details.ticker, 'Stock bajo en el camión');
    expect(details.subText, 'Camión');
  });

  test('the expanded text shows the whole body and the hint', () {
    final style = build().styleInformation;

    expect(style, isA<BigTextStyleInformation>());
    final bigText = style! as BigTextStyleInformation;
    expect(
      bigText.bigText,
      'Bidón 20L: quedan 3\nReponé antes de la próxima parada.',
    );
    expect(bigText.contentTitle, 'Stock bajo en el camión');
  });

  test('a channel without hint nor subText shows only the body', () {
    final details = build(
      notificationChannel: const PhoneNotificationChannel(
        id: 'other',
        name: 'Otro',
      ),
    );

    expect(details.subText, isNull);
    expect(
      (details.styleInformation! as BigTextStyleInformation).bigText,
      'Bidón 20L: quedan 3',
    );
  });

  test('the same input builds the same details (id stays with caller)', () {
    final first = build();
    final second = build();

    expect(first.channelId, second.channelId);
    expect(first.icon, second.icon);
    expect(
      (first.styleInformation! as BigTextStyleInformation).bigText,
      (second.styleInformation! as BigTextStyleInformation).bigText,
    );
  });
}
