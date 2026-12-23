import 'package:flutter/material.dart';

import 'package:app/core/widgets/empty_state.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/folders/presentation/widgets/folder_customer_tile.dart';
import 'package:app/features/folders/presentation/widgets/folder_day_selector.dart';

/// The customers of one weekday folder in route order, or a friendly empty
/// state; pulling down refreshes.
class FolderDayList extends StatelessWidget {
  const FolderDayList({
    super.key,
    required this.dayOfWeek,
    required this.customers,
    required this.onCustomerTap,
    required this.onRefresh,
  });

  final int dayOfWeek;
  final List<FolderCustomer> customers;
  final ValueChanged<FolderCustomer> onCustomerTap;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final dayName = folderDayNames[dayOfWeek]!;
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: customers.isEmpty
          ? LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: EmptyState(
                    icon: Icons.folder_open_outlined,
                    title: 'Sin clientes el $dayName',
                    message: 'Tu carpeta del $dayName no tiene clientes.',
                  ),
                ),
              ),
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              // Room for the new-customer button over the last row.
              padding: const EdgeInsets.only(bottom: 96),
              itemCount: customers.length,
              itemBuilder: (context, index) {
                final customer = customers[index];
                return FolderCustomerTile(
                  customer: customer,
                  onTap: () => onCustomerTap(customer),
                );
              },
            ),
    );
  }
}

/// When the shown folders were downloaded and, when the last download
/// failed, why.
class FolderUpdateLine extends StatelessWidget {
  const FolderUpdateLine({
    super.key,
    required this.fetchedAt,
    required this.now,
    this.refreshing = false,
    this.errorMessage,
  });

  final DateTime fetchedAt;
  final DateTime now;
  final bool refreshing;
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final error = errorMessage;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          folderUpdatedLabel(fetchedAt, now),
          style: text.bodySmall?.copyWith(color: colors.onSurfaceVariant),
        ),
        if (error != null)
          Text(error, style: text.bodySmall?.copyWith(color: colors.error)),
        if (refreshing) ...[
          const SizedBox(height: 4),
          const LinearProgressIndicator(),
        ],
      ],
    );
  }
}

/// "Actualizado hoy a las 09:30", or "Actualizado el 21/12 a las 18:05"
/// for another day.
String folderUpdatedLabel(DateTime fetchedAt, DateTime now) {
  String two(int n) => n.toString().padLeft(2, '0');
  final time = '${two(fetchedAt.hour)}:${two(fetchedAt.minute)}';
  final sameDay =
      fetchedAt.year == now.year &&
      fetchedAt.month == now.month &&
      fetchedAt.day == now.day;
  return sameDay
      ? 'Actualizado hoy a las $time'
      : 'Actualizado el ${two(fetchedAt.day)}/${two(fetchedAt.month)} '
            'a las $time';
}
