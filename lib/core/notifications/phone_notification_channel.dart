/// An Android notification channel: the phone's settings let the driver
/// silence or tune each channel on its own.
class PhoneNotificationChannel {
  const PhoneNotificationChannel({required this.id, required this.name});

  final String id;

  /// The name the phone's notification settings show to the driver.
  final String name;
}
