// Şikâyet penceresi ve ardından engelleme önerisi.
import 'package:flutter/material.dart';

import '../account/blocked.dart';
import '../account/chat_account.dart';

const reportReasons = [
  'Spam',
  'Taciz / hakaret',
  'Nefret söylemi',
  'Cinsel içerik',
  'Yasa dışı içerik',
  'Uygunsuz profil fotoğrafı',
  'Diğer',
];

/// Şikâyeti yöneticiye iletir. Kullanıcı ardından "Engelle" derse true döner;
/// engelleme işini çağıran yapar. Grup sohbetinde engelleme önerilmez.
Future<bool> reportChat(
  BuildContext context, {
  required String chatId,
  required bool group,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  String? reason;
  var details = '';
  final send = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) => AlertDialog(
        scrollable: true,
        title: const Text('Şikâyet et'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Gönderdiğinde bu sohbetteki son mesajlar, incelenmesi için '
              'yöneticiye gönderilir.',
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final option in reportReasons)
                  ChoiceChip(
                    label: Text(option),
                    selected: reason == option,
                    onSelected: (_) => setState(() => reason = option),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              // Sebep başlığıyla birlikte toplam 500 karakteri aşmasın.
              maxLength: 400,
              minLines: 2,
              maxLines: 4,
              onChanged: (value) => details = value,
              decoration: const InputDecoration(
                labelText: 'Açıklama (isteğe bağlı)',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: reason == null ? null : () => Navigator.pop(ctx, true),
            child: const Text('Gönder'),
          ),
        ],
      ),
    ),
  );
  if (send != true) return false;
  final note = details.trim();
  try {
    await ChatAccount.report(chatId, note.isEmpty ? reason! : '$reason: $note');
  } catch (error) {
    messenger.showSnackBar(
      SnackBar(content: Text(ChatAccount.errorMessage(error))),
    );
    return false;
  }
  messenger.showSnackBar(const SnackBar(content: Text('Şikâyetin iletildi.')));
  if (group || !context.mounted) return false;
  final block = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Bu kişi engellensin mi?'),
      content: const Text(
        'Engellersen kişi her iki taraftan da silinir. Yeniden konuşmak için '
        'engeli profilinden kaldırman ve yeni bir davet kodu gerekir.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Şimdi değil'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Engelle'),
        ),
      ],
    ),
  );
  if (block != true) return false;
  try {
    await BlockList.blockChat(chatId);
  } catch (_) {
    // Liste yazılamasa da kişi silinir; kullanıcı bunu bilmeli.
    messenger.showSnackBar(
      const SnackBar(content: Text('Kişi engel listesine eklenemedi.')),
    );
  }
  return true;
}
