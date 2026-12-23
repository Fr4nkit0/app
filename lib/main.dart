import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:app/core/navigation/root_shell.dart';
import 'package:app/core/notifications/local_phone_notifications.dart';
import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/theme/theme_mode_controller.dart';
import 'package:app/features/customers/presentation/screens/customer_list_screen.dart';
import 'package:app/features/history/presentation/screens/history_screen.dart';
import 'package:app/features/products/presentation/widgets/low_stock_notifications_host.dart';
import 'package:app/features/route/presentation/screens/route_day_screen.dart';
import 'package:app/features/truck/truck_screen.dart';

import 'package:app/features/auth/auth_controller.dart';
import 'package:app/features/auth/login_screen.dart';
import 'package:app/features/auth/session_route_reset.dart';
import 'package:app/features/sync/background/background_sync_task.dart';
import 'package:app/features/sync/presentation/widgets/sync_triggers_host.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The theme is known before the first frame, so a dark choice does not flash light.
  ThemeModeController.initial = await ThemeModeController.readSaved(
    const FlutterSecureStorage(),
  );
  // Best effort: a device that refuses background work still syncs while
  // the app is open.
  unawaited(scheduleBackgroundSync().catchError((Object _) {}));
  // Best effort: without notifications the app still works.
  unawaited(
    LocalPhoneNotifications.instance.initialize().catchError((Object _) {}),
  );
  runApp(
    ProviderScope(
      // The app and the background job share the cross-isolate cycle lease.
      overrides: [leasedSyncEngineOverride(owner: foregroundLeaseOwner)],
      child: const MarilinApp(),
    ),
  );
}

class MarilinApp extends ConsumerWidget {
  const MarilinApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp(
      title: 'Marilin',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      // The phone's theme unless the driver picked one in the profile.
      themeMode: ref.watch(themeModeProvider),
      // Pickers and dialogs from Material speak the driver's language.
      locale: const Locale('es', 'AR'),
      supportedLocales: const [Locale('es', 'AR'), Locale('es'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: const AuthWrapper(),
    );
  }
}

class AuthWrapper extends ConsumerWidget {
  const AuthWrapper({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authState = ref.watch(authControllerProvider);

    final Widget content;
    if (authState.isLoading) {
      content = const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    } else if (authState.isAuthenticated) {
      content = const _RootShell();
    } else {
      content = const LoginScreen();
    }
    return SessionRouteReset(child: content);
  }
}

/// The signed-in app: the sync and low-stock hosts around the bottom bar.
class _RootShell extends StatelessWidget {
  const _RootShell();

  @override
  Widget build(BuildContext context) {
    // The sync cycle (push, then bootstrap or pull) runs on open, on return
    // to the foreground, when connectivity comes back and periodically.
    // Low truck stock raises a phone notification (S7).
    return const SyncTriggersHost(
      child: LowStockNotificationsHost(
        child: RootShell(
          pages: [
            RouteDayScreen(),
            CustomerListScreen(),
            TruckScreen(),
            HistoryScreen(),
          ],
        ),
      ),
    );
  }
}
