import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:app/features/history/presentation/providers/customer_history_download_provider.dart';
import 'package:app/features/history/presentation/providers/previous_visit_provider.dart';
import 'package:app/features/history/presentation/widgets/customer_history_download_status.dart';
import 'package:app/features/visits/presentation/widgets/previous_visit_section.dart';

/// VISITA ANTERIOR with the data strategy of Historial (S10): what the
/// device stores plus the customer's server history, whose newest page is
/// downloaded when it shows unless it is fresh. Used by the visit screen;
/// the profile's Visita tab lists every visit instead (S13).
class PreviousVisitPanel extends ConsumerStatefulWidget {
  const PreviousVisitPanel({
    super.key,
    required this.customerId,
    required this.currentStopId,
    required this.now,
    this.containerLabels = const {},
    this.initiallyExpanded = false,
  });

  final String customerId;

  /// The stop being visited, left out of the previous visit; null when
  /// there is none.
  final String? currentStopId;

  final DateTime now;
  final Map<String, String> containerLabels;
  final bool initiallyExpanded;

  @override
  ConsumerState<PreviousVisitPanel> createState() => _PreviousVisitPanelState();
}

class _PreviousVisitPanelState extends ConsumerState<PreviousVisitPanel> {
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
    final previousVisit = ref.watch(
      previousVisitProvider((
        customerId: widget.customerId,
        currentStopId: widget.currentStopId,
      )),
    );
    // Shown once the device's records have loaded, and not at all when
    // they cannot be read (S6).
    if (!previousVisit.hasValue) return const SizedBox.shrink();
    final visit = previousVisit.value;
    // Until the first answer from the server (or the device), nothing is
    // confirmed: the download has not started or is running.
    final notAnsweredYet =
        download.phase == CustomerHistoryDownloadPhase.idle &&
        download.progress == null;
    final isLoading = download.isDownloading || notAnsweredYet;
    final status = switch (download) {
      CustomerHistoryDownload(isOffline: true) =>
        const CustomerHistoryDownloadStatus.offline(),
      // A failure only matters when there is nothing to show; a visit the
      // device already has stands on its own.
      CustomerHistoryDownload(hasFailed: true, :final errorMessage?)
          when visit == null =>
        CustomerHistoryDownloadStatus.failed(
          errorMessage: errorMessage,
          onRetry: () => ref.read(downloadProvider.notifier).retry(),
        ),
      _ => null,
    };
    return PreviousVisitSection(
      visit: visit,
      now: widget.now,
      containerLabels: widget.containerLabels,
      initiallyExpanded: widget.initiallyExpanded,
      isLoading: isLoading && status == null,
      isEmptyConfirmed: !download.hasFailed,
      status: status,
    );
  }
}
