import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/history/presentation/providers/customer_history_download_provider.dart';
import 'package:app/features/history/presentation/providers/customer_visits_provider.dart';
import 'package:app/features/history/presentation/widgets/customer_history_download_status.dart';
import 'package:app/features/visits/presentation/widgets/customer_visits_section.dart';

/// The profile's VISITAS (S13): every visit of the customer from what the
/// device stores plus the customer's server history (the data strategy of
/// Historial, S10), a page at a time. Its newest page is downloaded when it
/// shows unless it is fresh; "Ver más" downloads older ones once the device
/// has no more.
class CustomerVisitsPanel extends ConsumerStatefulWidget {
  const CustomerVisitsPanel({
    super.key,
    required this.customerId,
    required this.currentStopId,
    required this.now,
    this.containerLabels = const {},
  });

  final String customerId;

  /// Today's still-pending stop of the customer, left out of the list; null
  /// when there is none.
  final String? currentStopId;

  final DateTime now;
  final Map<String, String> containerLabels;

  @override
  ConsumerState<CustomerVisitsPanel> createState() =>
      _CustomerVisitsPanelState();
}

class _CustomerVisitsPanelState extends ConsumerState<CustomerVisitsPanel> {
  @override
  void initState() {
    super.initState();
    // The download is shared with Historial: a fresh page or one already
    // downloading is not asked for again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(customerHistoryDownloadProvider(widget.customerId).notifier)
          .open();
    });
  }

  @override
  Widget build(BuildContext context) {
    final downloadProvider = customerHistoryDownloadProvider(widget.customerId);
    final download = ref.watch(downloadProvider);
    final visitsProvider = customerVisitsProvider((
      customerId: widget.customerId,
      currentStopId: widget.currentStopId,
    ));
    final visits = ref.watch(visitsProvider);
    if (!visits.hasValue) {
      if (visits.hasError) {
        return Text(
          'No pudimos cargar las visitas. Volvé a abrir el perfil.',
          style: TextStyle(fontSize: 14, color: context.marilin.textMuted),
        );
      }
      return CustomerVisitsSection(
        visits: const [],
        now: widget.now,
        isLoading: true,
      );
    }
    final page = visits.requireValue;
    // Until the first answer from the server (or the device), nothing is
    // confirmed: the download has not started or is running.
    final notAnsweredYet =
        download.phase == CustomerHistoryDownloadPhase.idle &&
        download.progress == null;
    final isLoading = download.isDownloading || notAnsweredYet;
    final status = switch (download) {
      // With nothing listed the searching line already says it.
      CustomerHistoryDownload(isDownloading: true)
          when page.visits.isNotEmpty =>
        const CustomerHistoryDownloadStatus.downloading(),
      CustomerHistoryDownload(hasFailed: true, :final errorMessage?) =>
        CustomerHistoryDownloadStatus.failed(
          errorMessage: errorMessage,
          onRetry: () => ref.read(downloadProvider.notifier).retry(),
        ),
      CustomerHistoryDownload(isOffline: true) =>
        const CustomerHistoryDownloadStatus.offline(),
      _ => null,
    };
    final moreOnServer = download.hasOlderPages && !download.isDownloading;
    return CustomerVisitsSection(
      visits: page.visits,
      now: widget.now,
      containerLabels: widget.containerLabels,
      isLoading: isLoading && status == null,
      isEmptyConfirmed: !download.hasFailed,
      status: status,
      onShowMore: page.hasMore || moreOnServer
          ? () => ref.read(visitsProvider.notifier).showMore()
          : null,
    );
  }
}
