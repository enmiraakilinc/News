// Özel gün sayacı ve ana sayfa sabitleme kuralları.

/// Sabitlenen öğelerin cihazdaki kaydı.
const kHomePinsKey = 'hidden_menu_pins';
const kMaxHomePins = 3;

/// Sabitliyse kaldırır, değilse sona ekler. Sınır doluysa null döner.
List<String>? togglePin(List<String> pins, String id) {
  if (pins.contains(id)) return [...pins]..remove(id);
  if (pins.length >= kMaxHomePins) return null;
  return [...pins, id];
}

/// Yaz saati geçişleri gün sayısını kaydırmasın diye UTC ile hesaplanır.
int daysBetween(DateTime from, DateTime to) => DateTime.utc(
  to.year,
  to.month,
  to.day,
).difference(DateTime.utc(from.year, from.month, from.day)).inDays;

/// Gelecekteki tarih olduğu gibi kalır; geçmiş tarih her yıl tekrar eder.
DateTime nextOccurrence(DateTime date, DateTime now) {
  if (daysBetween(now, date) >= 0) return date;
  final thisYear = DateTime(now.year, date.month, date.day);
  return daysBetween(now, thisYear) >= 0
      ? thisYear
      : DateTime(now.year + 1, date.month, date.day);
}

/// Özel gün satırında tarihin yanında görünen gün bilgisi.
String dayCountText(DateTime date, DateTime now) {
  final passed = daysBetween(date, now);
  if (passed == 0) return 'Bugün';
  if (passed < 0) return '${-passed} gün kaldı';
  final left = daysBetween(now, nextOccurrence(date, now));
  final anniversary = left == 0
      ? 'yıl dönümü bugün'
      : 'yıl dönümüne $left gün';
  return '$passed gün oldu · $anniversary';
}
