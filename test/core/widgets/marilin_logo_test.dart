import 'package:app/core/widgets/marilin_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Brightness brightness) => MaterialApp(
  theme: ThemeData(brightness: brightness),
  home: const Scaffold(body: Center(child: MarilinLogo())),
);

String _assetName(WidgetTester tester) {
  final image = tester.widget<Image>(find.byType(Image));
  return (image.image as AssetImage).assetName;
}

void main() {
  testWidgets('uses the light logo on a light theme', (tester) async {
    await tester.pumpWidget(_host(Brightness.light));

    expect(_assetName(tester), MarilinLogo.lightAsset);
  });

  testWidgets('uses the dark logo on a dark theme', (tester) async {
    await tester.pumpWidget(_host(Brightness.dark));

    expect(_assetName(tester), MarilinLogo.darkAsset);
  });

  testWidgets('renders 96 logical pixels tall and announces the brand', (
    tester,
  ) async {
    await tester.pumpWidget(_host(Brightness.light));

    expect(tester.getSize(find.byType(Image)).height, 96);
    expect(
      find.bySemanticsLabel('Marilin · Soda y Agua Pura Natural de Mesa'),
      findsOneWidget,
    );
  });
}
