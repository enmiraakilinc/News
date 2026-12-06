// İlgili ekran veya kuralın otomatik sınamasıdır.
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_application_1/features/chat/delivery_status.dart';

void main() {
  test('Editing preserves both delivered and read receipts', () {
    expect(
      chatDeliveryStatus(pending: false, mine: true, edited: true, read: false),
      '✓ Gönderildi · düzenlendi',
    );
    expect(
      chatDeliveryStatus(
        pending: false,
        mine: true,
        edited: false,
        read: false,
        delivered: true,
      ),
      '✓✓ İletildi',
    );
    expect(
      chatDeliveryStatus(pending: false, mine: true, edited: true, read: true),
      '✓✓ Okundu · düzenlendi',
    );
    expect(
      chatDeliveryStatus(pending: false, mine: false, edited: true, read: true),
      'düzenlendi',
    );
    expect(
      chatDeliveryStatus(pending: true, mine: true, edited: true, read: true),
      'Gönderiliyor…',
    );
  });
}
