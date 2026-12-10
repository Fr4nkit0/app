import 'package:flutter/material.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/core/utils/money_formatter.dart';

/// The customer's money in favor (S9), the counterpart of
/// `VisitDebtBanner` in CUENTA Y ENVASES: informative, so it has no tap.
class VisitCreditBanner extends StatelessWidget {
  const VisitCreditBanner({super.key, required this.creditAmount});

  /// The credit, a positive amount.
  final int creditAmount;

  @override
  Widget build(BuildContext context) {
    final success = context.marilin.success;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: success.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: success.withValues(alpha: 0.25), width: 1.5),
      ),
      child: Row(
        children: [
          Icon(Icons.savings_outlined, color: success, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Saldo a favor ${formatMoney(creditAmount)}',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w900,
                color: success,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
