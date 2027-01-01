import 'package:app/core/theme/app.theme.dart';
import 'package:app/features/folders/domain/models/folder.dart';
import 'package:app/features/folders/presentation/widgets/folder_day_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

double _opacity(WidgetTester t, String text) => t
    .widget<FadeTransition>(
      find
          .ancestor(of: find.text(text), matching: find.byType(FadeTransition))
          .first,
    )
    .opacity
    .value;

void main() {
  testWidgets('cards scrolled into view after the first entrance show at '
      'once (S4)', (t) async {
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: Scaffold(
          body: FolderDayList(
            dayOfWeek: 1,
            customers: [
              for (var i = 1; i <= 40; i++)
                FolderCustomer(
                  serverCustomerId: i,
                  order: i,
                  placed: true,
                  name: 'Cliente $i',
                ),
            ],
            onCustomerTap: (_) {},
            onRefresh: () async {},
          ),
        ),
      ),
    );
    // The first cards enter.
    expect(_opacity(t, 'Cliente 1'), lessThan(1));
    await t.pumpAndSettle();
    await t.drag(find.byType(ListView), const Offset(0, -2500));
    await t.pump();
    final shown = [
      for (var i = 1; i <= 40; i++)
        if (find.text('Cliente $i').evaluate().isNotEmpty) i,
    ];
    expect(_opacity(t, 'Cliente ${shown.last}'), 1);
    await t.pumpAndSettle();
  });
}
