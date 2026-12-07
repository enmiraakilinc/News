// Mesajın durum yazısı: Gönderiliyor → ✓ Gönderildi → ✓✓ İletildi → ✓✓ Okundu.
// [delivered]: tüm alıcıların cihazına ulaştı (deliveredAt), [read]: hepsi okudu.
String? chatDeliveryStatus({
  required bool pending,
  required bool mine,
  required bool edited,
  required bool read,
  bool delivered = false,
}) {
  if (pending) return 'Gönderiliyor…';
  if (!mine) return edited ? 'düzenlendi' : null;
  final state = read
      ? chatReadLabel
      : delivered
      ? '✓✓ İletildi'
      : '✓ Gönderildi';
  return '$state${edited ? ' · düzenlendi' : ''}';
}

const chatReadLabel = '✓✓ Okundu';

/// Durum yazısı "okundu" ile mi başlıyor? (Balonda ayrı renkle gösterilir.)
bool chatStatusIsRead(String? status) =>
    status != null && status.startsWith(chatReadLabel);
