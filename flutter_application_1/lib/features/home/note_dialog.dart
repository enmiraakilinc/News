// Özel gün / not ekleme ve düzenleme penceresi.
import 'package:flutter/material.dart';
import '../../app/app_runtime.dart';

typedef NoteDraft = ({String text, String emoji, String? date});

/// [initial] verilirse kayıt düzenlenir. Vazgeçilirse veya yazı boşsa null döner.
Future<NoteDraft?> showNoteDialog(
  BuildContext context, {
  NoteDraft? initial,
}) async {
  final c = TextEditingController(text: initial?.text ?? '');
  String emoji = initial?.emoji ?? kNotEmojileri.first;
  DateTime? tarih = DateTime.tryParse(initial?.date ?? '');

  final bool? kaydet = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: Text(initial == null ? "Yeni Kayıt" : "Kaydı Düzenle"),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                key: const Key('note-text'),
                controller: c,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: "Örn: Sevgili olduğumuz gün",
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                "SİMGE",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: kNotEmojileri.map((e) {
                  final secili = emoji == e;
                  return GestureDetector(
                    onTap: () => setLocal(() => emoji = e),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: secili
                            ? Theme.of(context).colorScheme.outlineVariant
                            : null,
                        border: Border.all(
                          color: secili
                              ? Theme.of(context).colorScheme.primary
                              : Colors.grey.shade300,
                          width: secili ? 2 : 1,
                        ),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(e, style: const TextStyle(fontSize: 22)),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              const Text(
                "ÖZEL GÜN",
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
              ),
              const SizedBox(height: 2),
              Text(
                tarih == null
                    ? "Tarih seçersen gün sayacı tutulur."
                    : formatDisplayDate(tarih!),
                style: TextStyle(
                  fontSize: 12,
                  color: tarih == null
                      ? Colors.grey
                      : Theme.of(context).colorScheme.onSurface,
                  fontWeight: tarih == null
                      ? FontWeight.normal
                      : FontWeight.bold,
                ),
              ),
              Row(
                children: [
                  TextButton.icon(
                    icon: const Icon(Icons.event, size: 18),
                    label: Text(tarih == null ? "Tarih seç" : "Değiştir"),
                    onPressed: () async {
                      final secilen = await showDatePicker(
                        context: ctx,
                        initialDate: tarih ?? DateTime.now(),
                        firstDate: DateTime(2000),
                        lastDate: DateTime(2100),
                      );
                      if (secilen != null) setLocal(() => tarih = secilen);
                    },
                  ),
                  if (tarih != null)
                    TextButton(
                      onPressed: () => setLocal(() => tarih = null),
                      child: const Text("Kaldır"),
                    ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("İptal"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Kaydet"),
          ),
        ],
      ),
    ),
  );

  final text = c.text.trim();
  if (kaydet != true || text.isEmpty) return null;
  return (
    text: text,
    emoji: emoji,
    date: tarih == null ? null : formatIsoDate(tarih!),
  );
}
