// Medyanın ne kadar duracağını sorar.
import 'package:flutter/material.dart';
import '../pair/couple_service.dart';
import '../../core/utils/user_errors.dart';
import 'chat_media.dart';

/// Gönderilmiş fotoğraf/videonun indirme iznini gönderen sonradan değiştirir.
Future<void> changeChatDownloadable(
  BuildContext context,
  String message,
) async {
  try {
    final id = ChatMedia.idFrom(message);
    final data = await ChatMedia.expiryInfo(id);
    if (!context.mounted) return;
    final current = chatMediaDownloadable(data);
    final choice = await showDialog<bool>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('İndirme izni'),
        children: [
          for (final value in const [true, false])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, value),
              child: ListTile(
                leading: Icon(value ? Icons.download : Icons.block),
                title: Text(value ? 'İndirilebilir' : 'İndirilemez'),
                subtitle: Text(
                  value
                      ? 'Her indirme isteği sana sorulur.'
                      : 'Karşı taraf yalnızca izleyebilir.',
                ),
                trailing: value == current ? const Icon(Icons.check) : null,
              ),
            ),
        ],
      ),
    );
    if (choice == null || choice == current) return;
    await ChatMedia.setDownloadable(id, choice);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            choice
                ? 'Artık indirme izni istenebilir.'
                : 'Artık indirilemez. Daha önce galeriye kaydedilen kopya silinmez.',
          ),
        ),
      );
    }
  } catch (error) {
    if (context.mounted) {
      showUserError(
        context,
        error,
        fallback: 'İndirme izni değiştirilemedi. Yeniden dene.',
      );
    }
  }
}

Future<void> extendChatAttachment(BuildContext context, String message) async {
  try {
    final id = ChatMedia.idFrom(message);
    final data = await ChatMedia.expiryInfo(id);
    if (!context.mounted) return;
    if (data['owner'] != CoupleService.uid) {
      throw Exception('Süreyi yalnızca dosyayı gönderen uzatabilir.');
    }
    final expiry = chatMediaExpiresAt(data);
    final now = DateTime.now();
    if (!expiry.isAfter(now)) {
      throw Exception('Dosyanın süresi dolmuş. Silinmeden önce uzatmalısın.');
    }
    if (chatMediaUnlimited(expiry)) {
      throw Exception('Bu dosyanın süresi zaten sınırsız.');
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Erişim süresi'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'date'),
            child: const ListTile(
              leading: Icon(Icons.event_outlined),
              title: Text('Tarih ve saat seç'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 'unlimited'),
            child: const ListTile(
              leading: Icon(Icons.all_inclusive),
              title: Text('Sınırsız'),
              subtitle: Text('Sen silene kadar durur.'),
            ),
          ),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice == 'unlimited') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Süresiz saklansın mı?'),
          content: const Text(
            'Bu dosya sen silene kadar sohbette kalır ve sunucuda yer kullanır. '
            'İndirilemez olarak gönderildiyse yine indirilemez.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Sınırsız yap'),
            ),
          ],
        ),
      );
      if (ok != true) return;
      await ChatMedia.extendUntil(id, kUnlimitedMediaUntil);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Dosya artık süresiz saklanıyor.')),
        );
      }
      return;
    }
    if (!context.mounted) return;
    final day = await showDatePicker(
      context: context,
      helpText: 'Erişimi hangi tarihe kadar uzatalım?',
      initialDate: expiry,
      firstDate: DateUtils.dateOnly(now),
      lastDate: DateTime(2100, 12, 31),
    );
    if (day == null || !context.mounted) return;
    final time = await showTimePicker(
      context: context,
      helpText: 'Erişimin biteceği saat',
      initialTime: TimeOfDay.fromDateTime(expiry),
    );
    if (time == null || !context.mounted) return;
    final until = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    if (!until.isAfter(expiry)) {
      throw Exception('Mevcut süreden daha ileri bir tarih ve saat seç.');
    }
    final approved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Erişim süresini uzat'),
        content: Text(
          'Bu dosya ${MaterialLocalizations.of(ctx).formatFullDate(until)} '
          '${MaterialLocalizations.of(ctx).formatTimeOfDay(TimeOfDay.fromDateTime(until))} tarihine kadar saklanacak. '
          'İstersen süre dolmadan tekrar uzatabilirsin. Dosya bu süre boyunca sunucuda yer kullanır.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Uzat'),
          ),
        ],
      ),
    );
    if (approved != true) return;
    await ChatMedia.extendUntil(id, until);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Dosyanın erişim süresi uzatıldı.')),
      );
    }
  } catch (error) {
    if (context.mounted) {
      showUserError(
        context,
        error,
        fallback: 'Süre uzatılamadı. Yeniden dene.',
      );
    }
  }
}
