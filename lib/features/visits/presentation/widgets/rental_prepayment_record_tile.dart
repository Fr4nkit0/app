import 'package:flutter/material.dart';

import 'package:app/core/utils/money_formatter.dart';
import 'package:app/features/history/domain/rental_prepayment_text.dart';
import 'package:app/features/rentals/domain/models/rental_prepayment.dart';
import 'package:app/features/visits/presentation/widgets/visit_record_tile.dart';

/// A rental prepayment (field-test-8 S3) in the visit REGISTRO, VISITA
/// ANTERIOR or the profile Historial: its periods, method, rental and
/// amount; a cancelled one is marked "Anulado" like a cancelled payment.
class RentalPrepaymentRecordTile extends StatelessWidget {
  const RentalPrepaymentRecordTile({
    super.key,
    required this.prepayment,
    this.when,
    this.syncStatus,
  });

  final RentalPrepayment prepayment;

  /// A line before the detail, e.g. the profile's day and time.
  final String? when;

  /// Whether it still has to reach the server.
  final Widget? syncStatus;

  @override
  Widget build(BuildContext context) => VisitRecordTile(
    icon: Icons.event_available_outlined,
    title: rentalPrepaymentTitle,
    detail: [?when, rentalPrepaymentDetail(prepayment)].join('\n'),
    amount: formatMoney(prepayment.amount),
    statusLabel: prepayment.status == RentalPrepaymentStatus.cancelled
        ? 'Anulado'
        : null,
    syncStatus: syncStatus,
  );
}
