/// An Android notification channel: the phone's settings let the driver
/// silence or tune each channel on its own.
class PhoneNotificationChannel {
  const PhoneNotificationChannel({
    required this.id,
    required this.name,
    this.subText,
    this.hint,
  });

  final String id;

  /// The name the phone's notification settings show to the driver.
  final String name;

  /// Short context shown next to the app name in the header (e.g. "Camión").
  final String? subText;

  /// Extra line shown under the body when the notification is expanded.
  final String? hint;
}
