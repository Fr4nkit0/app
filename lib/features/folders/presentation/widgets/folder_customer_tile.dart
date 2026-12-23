import 'package:flutter/material.dart';

import 'package:app/features/folders/domain/models/folder.dart';

/// One customer of a weekday folder: its order, name, address and time
/// window; an unplaced one says so.
class FolderCustomerTile extends StatelessWidget {
  const FolderCustomerTile({
    super.key,
    required this.customer,
    required this.onTap,
  });

  final FolderCustomer customer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final address = folderAddressLine(customer);
    final window = folderWindowLabel(customer);
    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: colors.secondaryContainer,
        foregroundColor: colors.onSecondaryContainer,
        child: Text('${customer.order}'),
      ),
      title: Text(customer.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (address != null)
            Text(address, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (!customer.placed)
            Text(
              'Sin ubicar',
              style: text.labelMedium?.copyWith(color: colors.outline),
            ),
        ],
      ),
      trailing: window == null
          ? null
          : Text(
              window,
              style: text.labelLarge?.copyWith(color: colors.primary),
            ),
    );
  }
}

/// "Street, neighborhood", whichever the customer has; null without both.
String? folderAddressLine(FolderCustomer customer) {
  final parts = [
    customer.street,
    customer.neighborhood,
  ].whereType<String>().where((p) => p.trim().isNotEmpty);
  return parts.isEmpty ? null : parts.join(', ');
}

/// "09:00–12:00", only the start when it has no end, "Hasta 12:00" when it
/// only has an end; null without a window.
String? folderWindowLabel(FolderCustomer customer) =>
    switch ((customer.windowStart, customer.windowEnd)) {
      (final String start, final String end) => '$start–$end',
      (final String start, null) => start,
      (null, final String end) => 'Hasta $end',
      (null, null) => null,
    };
