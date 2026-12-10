import 'package:flutter/foundation.dart';

/// How far a customer's server history is on the device (S3).
@immutable
class CustomerHistoryProgress {
  const CustomerHistoryProgress({
    this.lastFetchedAt,
    this.nextBefore,
    this.fullyDownloaded = false,
  });

  /// Nothing downloaded yet.
  static const none = CustomerHistoryProgress();

  /// When the newest page was last downloaded; null when never.
  final DateTime? lastFetchedAt;

  /// The server's cursor for the next older page; null when every page is
  /// on the device or nothing was downloaded yet.
  final String? nextBefore;

  /// Whether every page of the server history is on the device.
  final bool fullyDownloaded;

  bool get downloaded => lastFetchedAt != null;

  /// Whether the server has older pages not downloaded yet.
  bool get hasOlderPages => !fullyDownloaded && nextBefore != null;

  /// Whether the newest page was downloaded less than [maxAge] before [now].
  bool isFresh(DateTime now, Duration maxAge) {
    final fetched = lastFetchedAt;
    return fetched != null && now.difference(fetched) < maxAge;
  }

  @override
  bool operator ==(Object other) =>
      other is CustomerHistoryProgress &&
      other.lastFetchedAt == lastFetchedAt &&
      other.nextBefore == nextBefore &&
      other.fullyDownloaded == fullyDownloaded;

  @override
  int get hashCode => Object.hash(lastFetchedAt, nextBefore, fullyDownloaded);

  @override
  String toString() =>
      'CustomerHistoryProgress(lastFetchedAt: $lastFetchedAt, '
      'nextBefore: $nextBefore, fullyDownloaded: $fullyDownloaded)';
}
