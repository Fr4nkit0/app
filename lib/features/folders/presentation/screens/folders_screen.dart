import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/navigation/root_shell.dart';
import 'package:app/core/providers/clock_provider.dart';
import 'package:app/core/widgets/error_state.dart';
import 'package:app/core/widgets/screen_header.dart';
import 'package:app/core/widgets/top_toast.dart';
import 'package:app/features/customers/presentation/screens/create_customer_screens.dart';
import 'package:app/features/customers/presentation/screens/customer_list_screen.dart';
import 'package:app/features/customers/presentation/screens/customer_profile_screen.dart';
import 'package:app/features/customers/presentation/widgets/new_customer_button.dart';
import 'package:app/features/folders/domain/folders_failure.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/folders/presentation/providers/folders_providers.dart';
import 'package:app/features/folders/presentation/widgets/folder_day_list.dart';
import 'package:app/features/folders/presentation/widgets/folder_day_selector.dart';

/// The Carpetas tab (S6): the driver's weekly folders, a weekday at a time,
/// in the server's route order. Shows the cached snapshot and downloads a
/// new one on open and on pull to refresh.
class FoldersScreen extends ConsumerStatefulWidget {
  const FoldersScreen({super.key});

  @override
  ConsumerState<FoldersScreen> createState() => _FoldersScreenState();
}

class _FoldersScreenState extends ConsumerState<FoldersScreen> {
  late int _day;

  /// The date [_day] was chosen on: the screen lives the whole session, so
  /// once the date changes the tab opens on the new today again.
  late DateTime _dayChosenOn;

  /// Whether the tab was showing at the last check.
  bool _active = false;

  @override
  void initState() {
    super.initState();
    _startOnToday();
  }

  void _startOnToday() {
    final now = ref.read(clockProvider)();
    _day = folderDayOf(now);
    _dayChosenOn = DateUtils.dateOnly(now);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Downloads each time the tab opens.
    final active = RootShellTab.isActiveAt(context);
    if (active && !_active) {
      final today = DateUtils.dateOnly(ref.read(clockProvider)());
      if (today != _dayChosenOn) _startOnToday();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refresh();
      });
    }
    _active = active;
  }

  Future<void> _refresh() =>
      ref.read(foldersRefreshProvider.notifier).refresh();

  void _openCustomer(FolderCustomer customer) {
    final localId = customer.localCustomerId;
    if (localId == null) {
      TopToast.showWarning(
        context,
        'Este cliente todavía no está en el teléfono. '
        'Sincronizá y probá de nuevo.',
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CustomerProfileScreen(customerId: localId),
      ),
    );
  }

  void _openSearch() => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => const CustomerListScreen()));

  void _openNewCustomer() => Navigator.of(
    context,
  ).push(MaterialPageRoute(builder: (_) => const CreateCustomerScreen()));

  @override
  Widget build(BuildContext context) {
    final snapshot = ref.watch(folderSnapshotProvider);
    final refresh = ref.watch(foldersRefreshProvider);

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ScreenHeader(
              title: 'Carpetas',
              subtitle: 'Tus clientes de cada día, en orden',
              trailing: IconButton(
                tooltip: 'Buscar cliente',
                icon: const Icon(Icons.search),
                onPressed: _openSearch,
              ),
            ),
            Expanded(
              child: switch ((snapshot.value, snapshot.hasValue)) {
                (final FolderSnapshot folders, _) => _folders(folders, refresh),
                // Nothing cached and the first download failed.
                (null, true) when refresh.hasError && !refresh.isLoading =>
                  ErrorState(
                    title: 'No pudimos cargar tus carpetas',
                    message: foldersFailureMessage(refresh.error!),
                    onRetry: _refresh,
                  ),
                _ when snapshot.hasError => ErrorState(
                  title: 'No pudimos cargar tus carpetas',
                  message: unavailableFoldersMessage,
                  onRetry: () => ref.invalidate(folderSnapshotProvider),
                ),
                _ => const Center(child: CircularProgressIndicator()),
              },
            ),
          ],
        ),
      ),
      floatingActionButton: NewCustomerButton(onTap: _openNewCustomer),
    );
  }

  Widget _folders(FolderSnapshot folders, AsyncValue<void> refresh) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: FolderDaySelector(
            selected: _day,
            onSelected: (day) => setState(() => _day = day),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: FolderUpdateLine(
            fetchedAt: folders.fetchedAt,
            now: ref.read(clockProvider)(),
            refreshing: refresh.isLoading,
            errorMessage: refresh.hasError && !refresh.isLoading
                ? foldersFailureMessage(refresh.error!)
                : null,
          ),
        ),
        Expanded(
          child: FolderDayList(
            dayOfWeek: _day,
            customers: folders.customersOf(_day),
            onCustomerTap: _openCustomer,
            onRefresh: _refresh,
          ),
        ),
      ],
    );
  }
}
