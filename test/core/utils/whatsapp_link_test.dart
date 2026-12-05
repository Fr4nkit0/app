import 'package:flutter_test/flutter_test.dart';

import 'package:app/core/utils/whatsapp_link.dart';

void main() {
  test('a Salta number opens the chat with the Argentine mobile prefix', () {
    expect(
      whatsAppUri('387 587-4823').toString(),
      'https://wa.me/5493875874823',
    );
    expect(whatsAppUri('3875874823').toString(), 'https://wa.me/5493875874823');
    expect(
      whatsAppUri('0387 587-4823').toString(),
      'https://wa.me/5493875874823',
    );
  });

  test('a number already with the country code keeps it once', () {
    expect(
      whatsAppUri('+54 9 387 587-4823').toString(),
      'https://wa.me/5493875874823',
    );
    expect(
      whatsAppUri('54 387 5874823').toString(),
      'https://wa.me/5493875874823',
    );
  });

  test('no phone or no digits gives no link', () {
    expect(whatsAppUri(null), isNull);
    expect(whatsAppUri(''), isNull);
    expect(whatsAppUri('sin teléfono'), isNull);
  });
}
