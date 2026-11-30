import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/providers/feature_flags_provider.dart';

/// RENTAL_DELIVERIES on in development builds, off in tests (S10).
void main() {
  group('rentalDeliveriesOn', () {
    test('the define turns them on in every build', () {
      for (final release in [true, false]) {
        for (final underTest in [true, false]) {
          expect(
            rentalDeliveriesOn(
              define: true,
              release: release,
              underTest: underTest,
            ),
            isTrue,
            reason: 'release: $release, underTest: $underTest',
          );
        }
      }
    });

    test('without the define a debug or profile app run has them on', () {
      expect(
        rentalDeliveriesOn(define: false, release: false, underTest: false),
        isTrue,
      );
    });

    test('without the define a release build has them off', () {
      expect(
        rentalDeliveriesOn(define: false, release: true, underTest: false),
        isFalse,
      );
    });

    test('without the define flutter test has them off', () {
      expect(
        rentalDeliveriesOn(define: false, release: false, underTest: true),
        isFalse,
      );
    });
  });

  test('under flutter test the provider is off unless a test overrides '
      'it', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    expect(container.read(rentalDeliveriesEnabledProvider), isFalse);

    final overridden = ProviderContainer(
      overrides: [rentalDeliveriesEnabledProvider.overrideWithValue(true)],
    );
    addTearDown(overridden.dispose);
    expect(overridden.read(rentalDeliveriesEnabledProvider), isTrue);
  });
}
