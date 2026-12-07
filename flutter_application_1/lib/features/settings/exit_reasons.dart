// Android'in uygulamayi neden kapattigini gosterir (Android 11 ve uzeri).
// Uygulama kendiliginden haber sayfasina donduyse sebebi buradan gorulur.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../core/utils/date_format.dart';
import '../../core/diagnostics/error_log.dart';

const _channel = MethodChannel('app/diagnostics');

/// ApplicationExitInfo.REASON_* kodlarinin sade aciklamasi.
String exitReasonText(int reason) => switch (reason) {
  1 => 'Uygulama kendi kendini kapattı',
  2 => 'Sistem sinyaliyle kapatıldı',
  3 => 'Telefonun belleği yetmedi (Android kapattı)',
  4 => 'Uygulama çöktü',
  5 => 'Uygulama çöktü (yerel kod)',
  6 => 'Uygulama yanıt vermedi (donma)',
  7 => 'Başlatılırken hata oluştu',
  8 => 'İzin değişikliği nedeniyle kapatıldı',
  9 => 'Pil/kaynak sınırı nedeniyle kapatıldı',
  10 => 'Kullanıcı kapattı (son uygulamalardan kaydırma)',
  11 => 'Kullanıcı durdurdu',
  12 => 'Uygulama güncellendi veya bağımlılığı değişti',
  13 => 'Diğer',
  14 => 'Arka planda dondurulup kapatıldı',
  _ => 'Bilinmiyor',
};

Future<List<Map<Object?, Object?>>> loadExitReasons() async {
  try {
    final rows = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'exitReasons',
    );
    return rows ?? const [];
  } catch (_) {
    return const [];
  }
}

/// Menude gorunmez (karar, 7 Aralik 2026); Ayarlar basligina uzun basinca
/// acilir. Telefon denemelerinde hata kayitlarini gormek icin korunur.
Future<void> showExitReasons(BuildContext context) =>
    ExitReasonsTile._show(context);

class ExitReasonsTile extends StatelessWidget {
  const ExitReasonsTile({super.key});

  static Future<void> _show(BuildContext context) async {
    final rows = await loadExitReasons();
    final errors = await ErrorLog.entries();
    if (!context.mounted) return;
    String when(Object? millis) => formatDisplayDateTime(
      DateTime.fromMillisecondsSinceEpoch(millis as int? ?? 0),
    );
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Son kapanma nedenleri'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(
            shrinkWrap: true,
            children: [
              if (rows.isEmpty)
                const Text('Kapanma kaydı yok (veya Android 11 öncesi).'),
              for (final row in rows)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(exitReasonText(row['reason'] as int? ?? 0)),
                  subtitle: Text(
                    [
                      when(row['time']),
                      if (row['importance'] == 100) 'ekrandayken',
                      if ((row['description'] as String? ?? '').isNotEmpty)
                        row['description'] as String,
                    ].join(' · '),
                  ),
                ),
              const Divider(),
              const Text(
                'Son hatalar',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              if (errors.isEmpty) const Text('Hata kaydı yok.'),
              for (final error in errors)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${error['error']}'),
                  subtitle: SelectableText(
                    [
                      when(error['time']),
                      if (error['where'] != null) '${error['where']}',
                      '${error['stack'] ?? ''}',
                    ].join('\n'),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Kapat'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.history_outlined),
    title: const Text('Son kapanma nedenleri'),
    subtitle: const Text(
      'Uygulama kapandıysa veya bir düğme çalışmadıysa nedenini gösterir.',
    ),
    onTap: () => _show(context),
  );
}
