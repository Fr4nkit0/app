import 'package:app/core/theme/app.theme.dart';
import 'package:app/core/theme/marilin_motion.dart';
import 'package:app/features/customers/domain/models/customer.dart';
import 'package:app/features/customers/presentation/widgets/customer_list_tile.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> pumpTile(WidgetTester tester, {required bool reduceMotion}) =>
      tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduceMotion),
              child: Scaffold(
                body: CustomerListTile(
                  customer: Customer(
                    id: 'c-1',
                    name: 'Cliente 1',
                    addresses: const [],
                    preferences: const [],
                  ),
                  selectable: true,
                ),
              ),
            ),
          ),
        ),
      );

  Duration cardDuration(WidgetTester tester) =>
      tester.widget<AnimatedContainer>(find.byType(AnimatedContainer)).duration;

  Duration checkDuration(WidgetTester tester) =>
      tester.widget<AnimatedSwitcher>(find.byType(AnimatedSwitcher)).duration;

  testWidgets('the selection animates on the short token (S1)', (tester) async {
    await pumpTile(tester, reduceMotion: false);

    expect(cardDuration(tester), MarilinMotion.short);
    expect(checkDuration(tester), MarilinMotion.short);
  });

  testWidgets('the selection changes at once under reduced motion (S1)', (
    tester,
  ) async {
    await pumpTile(tester, reduceMotion: true);

    expect(cardDuration(tester), Duration.zero);
    expect(checkDuration(tester), Duration.zero);
  });
}
