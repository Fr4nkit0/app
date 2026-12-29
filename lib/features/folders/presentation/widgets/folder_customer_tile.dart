import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/address_formatter.dart';
import 'package:app/core/utils/money_formatter.dart';
import 'package:app/core/widgets/customer_card.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/rentals/presentation/widgets/rental_summary_label.dart';
import 'package:app/features/route/presentation/widgets/address_reference_text.dart';

/// One customer of a weekday folder on the same card as a Ruta stop (S11):
/// its order in the rail, name, address, address reference and time
/// window, and what it owes like the Ruta card (S13); an unplaced one says
/// so, and an optional [marker] label. Tapping it calls [onTap].
class FolderCustomerTile extends StatelessWidget {
  const FolderCustomerTile({
    super.key,
    required this.customer,
    required this.onTap,
    this.isFirst = false,
    this.isLast = false,
    this.rentalSummary,
    this.marker,
  });

  final FolderCustomer customer;
  final VoidCallback onTap;
  final bool isFirst;
  final bool isLast;

  /// The customer's rental summary, which carries the debt too; null for a
  /// customer without an active rental. Same source as the Ruta card.
  final String? rentalSummary;

  /// An extra label under the others, e.g. "En la ruta de hoy" in
  /// "Sumar parada"; none by default.
  final Widget? marker;

  /// The plain debt shows only when the rental summary does not carry it,
  /// the Ruta card's rule.
  bool get _showsDebt => rentalSummary == null && customer.debtAmount > 0;

  @override
  Widget build(BuildContext context) {
    return CustomerCard(
      order: customer.order,
      name: customer.name,
      address: folderAddressLabel(customer),
      timeLabel: folderWindowLabel(customer),
      isFirst: isFirst,
      isLast: isLast,
      onTap: onTap,
      labels: [
        AddressReferenceText(reference: customer.visualReference),
        if (!customer.placed) const _UnplacedLabel(),
        if (rentalSummary case final summary?)
          RentalSummaryLabel(text: summary),
        ?marker,
      ],
      meta: [
        if (_showsDebt)
          Text(
            'Debe ${formatMoney(customer.debtAmount)}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: context.marilin.vivid(MarilinColors.destructive),
            ),
          ),
      ],
    );
  }
}

/// "Sin ubicar": the office has not placed the customer in the route order
/// yet. Sized like the Ruta card's labels.
class _UnplacedLabel extends StatelessWidget {
  const _UnplacedLabel();

  @override
  Widget build(BuildContext context) {
    final color = context.marilin.textMuted;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.location_off_outlined, size: 14, color: color),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              'Sin ubicar',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The street and neighborhood as the Ruta card shows them, or
/// "Sin dirección".
String folderAddressLabel(FolderCustomer customer) => AddressFormatter.format(
  street: customer.street,
  neighborhood: customer.neighborhood,
);

/// "09:00 – 12:00" as the Ruta card shows a window, only the start when it
/// has no end, "Hasta 12:00" when it only has an end; null without a window.
String? folderWindowLabel(FolderCustomer customer) =>
    switch ((customer.windowStart, customer.windowEnd)) {
      (final String start, final String end) => '$start – $end',
      (final String start, null) => start,
      (null, final String end) => 'Hasta $end',
      (null, null) => null,
    };
