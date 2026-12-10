import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const drawablePath = 'android/app/src/main/res/drawable/ic_stat_marilin.xml';

  test('the status-bar icon is a white-only 24dp vector', () {
    final drawable = File(drawablePath).readAsStringSync();

    expect(drawable, contains('<vector'));
    expect(drawable, contains('android:viewportWidth="24"'));
    expect(drawable, contains('android:viewportHeight="24"'));
    expect(drawable, isNot(contains('gradient')));
    final colors = RegExp(
      r'android:(?:fillColor|strokeColor|tint)="([^"]*)"',
    ).allMatches(drawable).map((m) => m.group(1)!.toUpperCase()).toList();
    expect(colors, isNotEmpty);
    expect(colors, everyElement(anyOf('#FFFFFF', '#FFFFFFFF')));
  });

  test('release resource shrinking keeps the status-bar icon', () {
    final keep = File(
      'android/app/src/main/res/raw/keep.xml',
    ).readAsStringSync();

    expect(keep, contains('xmlns:tools="http://schemas.android.com/tools"'));
    expect(keep, contains('tools:keep="@drawable/ic_stat_marilin"'));
  });
}
