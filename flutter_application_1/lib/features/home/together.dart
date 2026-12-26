// "Birlikte N. gün" kartı ve ana sayfa sabitleme kuralları.
import 'package:flutter/material.dart';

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

/// Ortak kayıttaki tarih varsa o geçerlidir. Yoksa telefondaki tarih gösterilir
/// ve [upload] ile ortak kayda taşınması istenir.
({DateTime? start, DateTime? upload}) resolveTogetherStart(
  Object? shared,
  String? local,
) {
  final remote = shared is String ? DateTime.tryParse(shared) : null;
  if (remote != null) return (start: remote, upload: null);
  final mine = DateTime.tryParse(local ?? '');
  return (start: mine, upload: mine);
}

typedef SpecialDay = ({String title, String emoji, String date});

class TogetherCard extends StatelessWidget {
  final DateTime? start;
  final List<SpecialDay> days;
  final bool disguised;

  /// Gizleme modunda ekranda görünen yazı; "{gun}" gün sayısıdır.
  final String disguisedTemplate;
  final VoidCallback onPick;
  final DateTime? now;

  const TogetherCard({
    super.key,
    required this.start,
    required this.days,
    required this.disguised,
    required this.disguisedTemplate,
    required this.onPick,
    this.now,
  });

  @override
  Widget build(BuildContext context) {
    final today = now ?? DateTime.now();
    final colors = Theme.of(context).colorScheme;

    ({SpecialDay day, int left})? next;
    for (final day in days) {
      final date = DateTime.tryParse(day.date);
      if (date == null) continue;
      final left = daysBetween(today, nextOccurrence(date, today));
      if (next == null || left < next.left) next = (day: day, left: left);
    }

    final String title;
    if (start == null) {
      title = disguised ? 'Tarih seç' : 'Başladığınız günü seç';
    } else if (disguised) {
      // Bildirimdeki gizleme yazısıyla aynı sayı: geçen gün.
      title = disguisedTemplate.replaceAll(
        '{gun}',
        '${daysBetween(start!, today)}',
      );
    } else {
      // Başlangıç günü 1. gündür.
      title = 'Birlikte ${daysBetween(start!, today) + 1}. gün';
    }

    String? countdown;
    if (next != null) {
      final left = next.left == 0 ? 'Bugün' : '${next.left} gün kaldı';
      countdown = disguised
          ? left
          : '${next.day.emoji} ${next.day.title} · $left';
    }

    return Material(
      color: colors.secondaryContainer,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const Key('together-card'),
        onTap: onPick,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Text(
                disguised ? '📳' : '💞',
                style: const TextStyle(fontSize: 26),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: colors.onSecondaryContainer,
                      ),
                    ),
                    if (countdown != null)
                      Text(
                        countdown,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12,
                          color: colors.onSecondaryContainer,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                Icons.edit_calendar_outlined,
                size: 18,
                color: colors.onSecondaryContainer,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
