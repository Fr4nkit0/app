import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/address_formatter.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/presentation/widgets/customer_name_text.dart';

/// A customer offered by "Sumar parada" (S4): its name, number and main
/// address, marked when it already has a stop on today's route.
class AddStopCustomerTile extends StatelessWidget {
  const AddStopCustomerTile({
    super.key,
    required this.customer,
    required this.onRouteToday,
    required this.onTap,
  });

  /// Marks a customer that already has a stop today.
  static const onRouteTodayLabel = 'En la ruta de hoy';

  final Customer customer;
  final bool onRouteToday;
  final VoidCallback? onTap;

  String get _address {
    final address =
        customer.addresses.where((a) => a.isPrimary).firstOrNull ??
        customer.addresses.firstOrNull;
    if (address == null) return '';
    return AddressFormatter.format(
      street: address.street,
      neighborhood: address.neighborhood,
      floor: address.floor,
      apartment: address.apartment,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.marilin;
    final address = _address;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Material(
        color: tokens.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: tokens.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CustomerNameText(
                        name: customer.name,
                        number: customer.number,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: tokens.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        address.isNotEmpty ? address : 'Sin dirección',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: tokens.textMuted),
                      ),
                      if (onRouteToday) ...[
                        const SizedBox(height: 4),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.route_rounded,
                              size: 14,
                              color: MarilinColors.brandBlue,
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                onRouteTodayLabel,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: tokens.vivid(MarilinColors.brandBlue),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.arrow_forward_ios_rounded,
                  size: 14,
                  color: tokens.inkHint,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
