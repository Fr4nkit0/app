import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/widgets/empty_state.dart';
import 'package:app/core/widgets/motion/appear.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/folders/presentation/widgets/folder_customer_tile.dart';
import 'package:app/features/folders/presentation/widgets/folder_day_selector.dart';

/// The customers of one weekday folder in route order, each on the Ruta
/// card (S11), or a friendly empty state; pulling down refreshes. While
/// [filtering], an empty list means nothing matched and offers to clear
/// the filters (S12).
///
/// The cards shown first enter staggered; cards built later (scrolled into
/// view, another day) show at once.
class FolderDayList extends StatefulWidget {
  const FolderDayList({
    super.key,
    required this.dayOfWeek,
    required this.customers,
    required this.onCustomerTap,
    required this.onRefresh,
    this.filtering = false,
    this.onClearFilters,
    this.rentalSummaryOf,
    this.markerOf,
  });

  final int dayOfWeek;
  final List<FolderCustomer> customers;
  final ValueChanged<FolderCustomer> onCustomerTap;
  final Future<void> Function() onRefresh;
  final bool filtering;
  final VoidCallback? onClearFilters;

  /// The rental summary of a customer for its card (S13); none by default.
  final String? Function(FolderCustomer)? rentalSummaryOf;

  /// An extra label for a customer's card; none by default.
  final Widget? Function(FolderCustomer)? markerOf;

  @override
  State<FolderDayList> createState() => _FolderDayListState();
}

class _FolderDayListState extends State<FolderDayList> {
  /// True once the first cards were built: later ones skip the entrance.
  bool _entranceDone = false;

  @override
  Widget build(BuildContext context) {
    final FolderDayList(
      :dayOfWeek,
      :customers,
      :onCustomerTap,
      :onRefresh,
      :filtering,
      :onClearFilters,
      :rentalSummaryOf,
      :markerOf,
    ) = widget;
    final dayName = folderDayNames[dayOfWeek]!;
    if (!_entranceDone && customers.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _entranceDone = true);
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: customers.isEmpty
          ? LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: filtering
                      ? EmptyState(
                          icon: Icons.search_off_outlined,
                          title: 'Ningún cliente coincide',
                          message: 'Probá con otro nombre u otro barrio.',
                          actionLabel: 'Limpiar filtros',
                          onAction: onClearFilters,
                        )
                      : EmptyState(
                          icon: Icons.folder_open_outlined,
                          title: 'Sin clientes el $dayName',
                          message: 'Tu carpeta del $dayName no tiene clientes.',
                        ),
                ),
              ),
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              // Room for the new-customer button over the last card.
              padding: const EdgeInsets.only(top: 4, bottom: 104),
              itemCount: customers.length,
              itemBuilder: (context, index) => Appear(
                index: index,
                // Read when each card is built, not when the list is: cards
                // scrolled in after the first frame show at once.
                enabled: !_entranceDone,
                child: FolderCustomerTile(
                  customer: customers[index],
                  isFirst: index == 0,
                  isLast: index == customers.length - 1,
                  rentalSummary: rentalSummaryOf?.call(customers[index]),
                  marker: markerOf?.call(customers[index]),
                  onTap: () => onCustomerTap(customers[index]),
                ),
              ),
            ),
    );
  }
}

/// The folders download under the day strip (S14): a thin progress bar
/// while it runs and, when the last one failed, its short reason.
class FolderRefreshStatus extends StatelessWidget {
  const FolderRefreshStatus({
    super.key,
    this.refreshing = false,
    this.errorMessage,
  });

  final bool refreshing;
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    final error = errorMessage;
    if (!refreshing && error == null) return const SizedBox.shrink();
    final tokens = context.marilin;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (refreshing) const LinearProgressIndicator(minHeight: 2),
          if (error != null)
            Text(
              error,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: tokens.vivid(MarilinColors.destructive),
              ),
            ),
        ],
      ),
    );
  }
}
