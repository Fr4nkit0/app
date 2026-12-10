import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/theme/marilin_tokens.dart';
import 'package:app/features/visits/presentation/widgets/visit_credit_banner.dart';

/// S9: a customer with credit in their favor sees it in CUENTA Y ENVASES.
void main() {
  testWidgets('shows the credit as "Saldo a favor \$X" in the success tone', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: [MarilinTokens.light]),
        home: const Scaffold(body: VisitCreditBanner(creditAmount: 1500)),
      ),
    );

    final text = tester.widget<Text>(find.text('Saldo a favor \$1.500'));
    expect(text.style?.color, MarilinTokens.light.success);
    expect(find.textContaining('-'), findsNothing);
    expect(find.textContaining('Debe'), findsNothing);
  });
}
