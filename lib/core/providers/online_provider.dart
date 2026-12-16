import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the device has a network right now (wifi, mobile data or any
/// other). It does not prove the server answers. Tests override it.
final isOnlineProvider = Provider<Future<bool> Function()>(
  (ref) => () async {
    final results = await Connectivity().checkConnectivity();
    return results.any((r) => r != ConnectivityResult.none);
  },
);
