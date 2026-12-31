import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:app/features/sync/domain/models/pending_change.dart';
import 'package:app/features/sync/presentation/providers/pending_change_repository_provider.dart';
import 'package:app/features/sync/presentation/widgets/sync_badge.dart';

/// Watches the latest queue row of one record and renders its [SyncBadge].
class SyncBadgeContainer extends ConsumerWidget {
  const SyncBadgeContainer({
    super.key,
    required this.entity,
    required this.entityId,
  });

  final PendingEntity entity;
  final String entityId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final change = ref.watch(
      recordSyncStatusProvider((entity: entity, id: entityId)),
    );
    return SyncBadge(change: change.value);
  }
}

/// Watches the latest queue row of several records shown as one (the
/// payments of one cobro, field-test-8 S7) and renders one [SyncBadge]
/// summarising them: "Sin enviar" while any is pending, else "Rechazado"
/// when any was refused, else the approval or outdated state of any;
/// nothing when every one was sent or never queued.
class SyncBadgeGroupContainer extends ConsumerWidget {
  const SyncBadgeGroupContainer({
    super.key,
    required this.entity,
    required this.entityIds,
  });

  final PendingEntity entity;
  final List<String> entityIds;

  /// The order in which a record's state speaks for the group.
  static const _precedence = [
    PendingStatus.pending,
    PendingStatus.rejected,
    PendingStatus.awaitingApproval,
    PendingStatus.outdated,
  ];

  /// The change that speaks for [changes]: the first by [_precedence]; null
  /// when none needs a badge.
  static PendingChange? summarize(Iterable<PendingChange?> changes) {
    final present = changes.nonNulls.toList();
    for (final status in _precedence) {
      final match = present.where((c) => c.status == status).firstOrNull;
      if (match != null) return match;
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final changes = [
      for (final id in entityIds)
        ref.watch(recordSyncStatusProvider((entity: entity, id: id))).value,
    ];
    return SyncBadge(change: summarize(changes));
  }
}
