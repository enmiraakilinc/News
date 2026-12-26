// Gerçekleşen dileklerin anı defteri.
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../app/app_runtime.dart';
import '../pair/couple_service.dart';

class MemoryBook extends StatefulWidget {
  final List<Wish> wishes;
  final Future<Uint8List?> Function(String photoId) loadPhoto;
  final void Function(Wish wish) onDate;
  final void Function(Wish wish) onPhoto;

  const MemoryBook({
    super.key,
    required this.wishes,
    required this.loadPhoto,
    required this.onDate,
    required this.onPhoto,
  });

  @override
  State<MemoryBook> createState() => _MemoryBookState();
}

class _MemoryBookState extends State<MemoryBook> {
  // Liste her yenilendiğinde fotoğraf yeniden indirilmesin.
  final _photos = <String, Future<Uint8List?>>{};

  @override
  Widget build(BuildContext context) {
    final done = widget.wishes.where((w) => w.done).toList();
    if (done.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Henüz anı yok. Bir dileği gerçekleşti olarak işaretleyince '
            'burada görünür.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: done.length,
      itemBuilder: (context, i) => _page(context, done[i]),
    );
  }

  Widget _page(BuildContext context, Wish w) {
    final theme = Theme.of(context);
    final photoId = w.photoId;
    return Card(
      key: ValueKey(w.id),
      margin: const EdgeInsets.only(bottom: 16),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      color: theme.colorScheme.surfaceContainer,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (photoId != null)
            FutureBuilder<Uint8List?>(
              future: _photos.putIfAbsent(
                photoId,
                () => widget.loadPhoto(photoId),
              ),
              builder: (context, snap) {
                if (snap.connectionState != ConnectionState.done) {
                  return const SizedBox(
                    height: 220,
                    child: Center(child: CircularProgressIndicator()),
                  );
                }
                final bytes = snap.data;
                if (bytes == null) {
                  return const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text('Fotoğraf yüklenemedi veya silinmiş.'),
                  );
                }
                return Image.memory(
                  bytes,
                  height: 220,
                  fit: BoxFit.contain,
                  cacheWidth: 1080,
                );
              },
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(w.text, style: theme.textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              children: [
                TextButton.icon(
                  onPressed: () => widget.onDate(w),
                  icon: const Icon(Icons.event, size: 18),
                  label: Text(
                    w.doneAt == null
                        ? 'Tarih ekle'
                        : formatDisplayDate(w.doneAt!),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => widget.onPhoto(w),
                  icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                  label: Text(
                    photoId == null ? 'Fotoğraf ekle' : 'Fotoğrafı değiştir',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
