import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/customers/domain/models/customer_number.dart';

class VisitCustomerCard extends StatelessWidget {
  const VisitCustomerCard({
    super.key,
    required this.customerName,
    required this.formattedAddress,
    this.phone,
    this.onWhatsAppTap,
    this.onEdit,
    this.customerNumber,
    this.onOpenProfile,
    this.lastVisit,
  });

  final String customerName;

  /// The number drivers know the customer by, shown as "#152"; hidden
  /// while the customer has none (created on the device, not pushed yet).
  final int? customerNumber;
  final String formattedAddress;
  final String? phone;

  /// Opens a WhatsApp chat with [phone] when the phone row is tapped (S3).
  final VoidCallback? onWhatsAppTap;

  /// Opens the edit of this customer; no edit button when null.
  final VoidCallback? onEdit;

  /// Opens the customer profile when the name or number is tapped; the
  /// name is plain text when null.
  final VoidCallback? onOpenProfile;

  /// The customer's previous visit, shown last (S5); nothing when null.
  final Widget? lastVisit;

  static const _editButtonSize = 48.0;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: context.marilin.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: context.marilin.border, width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: context.marilin.isDark ? 0.3 : 0.04,
            ),
            blurRadius: 16,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Mirrors the edit button so the name stays centered.
              if (onEdit != null) const SizedBox(width: _editButtonSize),
              Expanded(
                child: _ProfileLink(
                  onTap: onOpenProfile,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        'CLIENTE ACTUAL',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                          color: context.marilin.textMuted.withValues(
                            alpha: 0.9,
                          ),
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        customerName,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: context.marilin.ink,
                          letterSpacing: -0.5,
                        ),
                      ),
                      if (customerNumber case final number?) ...[
                        const SizedBox(height: 2),
                        Text(
                          CustomerNumber.format(number),
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: context.marilin.textMuted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              if (onEdit != null)
                SizedBox.square(
                  dimension: _editButtonSize,
                  child: IconButton.filledTonal(
                    tooltip: 'Editar cliente',
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 20),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(
            height: 1,
            color: context.marilin.border.withValues(
              alpha: context.marilin.border.a * 0.6,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: MarilinColors.brandBlue.withValues(alpha: 0.06),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.location_on,
                  size: 16,
                  color: MarilinColors.brandBlue,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  formattedAddress,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: context.marilin.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
          if (phone != null && phone!.isNotEmpty) ...[
            const SizedBox(height: 12),
            Semantics(
              button: onWhatsAppTap != null,
              label: 'Abrir WhatsApp',
              excludeSemantics: false,
              child: InkWell(
                onTap: onWhatsAppTap,
                borderRadius: BorderRadius.circular(12),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: const BoxDecoration(
                          color: MarilinColors.success,
                          shape: BoxShape.circle,
                        ),
                        child: const FaIcon(
                          FontAwesomeIcons.whatsapp,
                          color: Colors.white,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          phone!,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: onWhatsAppTap != null
                                ? MarilinColors.success
                                : context.marilin.inkSecondary,
                            decoration: onWhatsAppTap != null
                                ? TextDecoration.underline
                                : null,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
          if (lastVisit case final lastVisit?) ...[
            const SizedBox(height: 12),
            lastVisit,
          ],
        ],
      ),
    );
  }
}

/// Makes the customer's name a link to the profile when [onTap] is set.
class _ProfileLink extends StatelessWidget {
  const _ProfileLink({required this.onTap, required this.child});

  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tap = onTap;
    if (tap == null) return child;
    return Semantics(
      button: true,
      label: 'Ver perfil del cliente',
      child: InkWell(
        onTap: tap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: child,
        ),
      ),
    );
  }
}
