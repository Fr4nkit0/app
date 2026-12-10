import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the Android app may post notifications', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();

    expect(manifest, contains('android.permission.POST_NOTIFICATIONS'));
  });

  test('the Android build enables core library desugaring', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();

    expect(gradle, contains('isCoreLibraryDesugaringEnabled = true'));
    expect(gradle, contains('com.android.tools:desugar_jdk_libs'));
  });
}
