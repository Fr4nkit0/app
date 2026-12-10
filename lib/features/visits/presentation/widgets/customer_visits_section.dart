import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/history/domain/previous_visit.dart';
import 'package:app/features/visits/presentation/widgets/previous_visit_section.dart';
import 'package:app/features/visits/presentation/widgets/visit_section_header.dart';

/// VISITAS (S13): every visit of the customer, newest first, one card each
/// with its day, how long ago and how it ended; the first opens showing its
/// records, the rest open on tap. "Ver más" asks for older visits.
class CustomerVisitsSection extends StatelessWidget {
  const CustomerVisitsSection({
    super.key,
    required this.visits,
    required this.now,
    this.containerLabels = const {},
    this.isLoading = false,
    this.isEmptyConfirmed = true,
    this.status,
    this.onShowMore,
  });

  /// The visits shown, newest first.
  final List<PreviousVisit> visits;

  /// Today, for "hace 7 días".
  final DateTime now;

  /// Container labels by catalog code, for the returns.
  final Map<String, String> containerLabels;

  /// Whether, with no [visits], the customer's history is still being
  /// looked for: a loading line shows instead of "no visits".
  final bool isLoading;

  /// Whether, with no [visits] and not [isLoading], the customer is known to
  /// have no visit; false when the history could not be checked, so only
  /// [status] says why.
  final bool isEmptyConfirmed;

  /// How the download of the customer's history goes (downloading, failed
  /// with a retry, offline), under the list, when there is something to
  /// say.
  final Widget? status;

  /// Shows older visits; null when there are none.
  final VoidCallback? onShowMore;

  @override
  Widget build(BuildContext context) {
    final muted = context.marilin.textMuted;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const VisitSectionHeader(title: 'Visitas'),
        for (final (index, visit) in visits.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: PreviousVisitCard(
              // Keyed by visit, so a card keeps its open state when a page
              // is added under it.
              key: ValueKey(
                'visit-card-${visit.stopId ?? visit.date.toIso8601String()}',
              ),
              visit: visit,
              now: now,
              containerLabels: containerLabels,
              initiallyExpanded: index == 0,
            ),
          ),
        if (visits.isEmpty && onShowMore == null)
          if (isLoading)
            const _SearchingLine()
          else if (isEmptyConfirmed)
            Text(
              'Sin visitas registradas.',
              style: TextStyle(fontSize: 14, color: muted),
            ),
        ?status,
        if (onShowMore != null)
          Center(
            child: TextButton(
              onPressed: onShowMore,
              child: const Text('Ver más'),
            ),
          ),
      ],
    );
  }
}

/// A compact line while the customer's history downloads.
class _SearchingLine extends StatelessWidget {
  const _SearchingLine();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: Row(
        children: [
          const SizedBox.square(
            dimension: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Buscando visitas…',
              style: TextStyle(fontSize: 14, color: context.marilin.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}
