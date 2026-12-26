// Sohbetin üstündeki sabit mesaj şeridi.
import 'package:flutter/material.dart';

import '../media/message_content.dart';

const maxPinnedMessages = 3;

/// Sabitle/kaldır sonrası liste. [alive] silinmemiş sabit mesajlardır.
List<String> nextPins(List<String> alive, String id) {
  if (alive.contains(id)) return [...alive]..remove(id);
  if (alive.length >= maxPinnedMessages) {
    throw Exception('En fazla 3 mesaj sabitlenebilir. Önce birini kaldır.');
  }
  return [...alive, id];
}

class PinnedStrip extends StatefulWidget {
  final List<String> ids;

  /// Yüklü listedeki mesaj yazısı; yoksa [fetch] sunucudan sorar.
  final String? Function(String id) loaded;

  /// Silinmiş, benden gizlenmiş veya kilitli mesaj için null döner.
  final Future<String?> Function(String id) fetch;
  final void Function(String id, String text) onTap;
  final void Function(String id) onUnpin;
  const PinnedStrip({
    super.key,
    required this.ids,
    required this.loaded,
    required this.fetch,
    required this.onTap,
    required this.onUnpin,
  });
  @override
  State<PinnedStrip> createState() => _PinnedStripState();
}

class _PinnedStripState extends State<PinnedStrip> {
  final _fetched = <String, Future<String?>>{};

  Widget _row(String id, String text) => Material(
    color: Theme.of(context).colorScheme.surfaceContainerHigh,
    child: ListTile(
      key: ValueKey('pinned-$id'),
      dense: true,
      leading: const Icon(Icons.push_pin, size: 18),
      title: Text(
        messagePreview(text),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: () => widget.onTap(id, text),
      trailing: IconButton(
        tooltip: 'Sabitlemeyi kaldır',
        icon: const Icon(Icons.close, size: 18),
        onPressed: () => widget.onUnpin(id),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (final id in widget.ids.reversed.take(maxPinnedMessages))
        if (widget.loaded(id) case final text?)
          _row(id, text)
        else
          FutureBuilder<String?>(
            future: _fetched.putIfAbsent(
              id,
              () => widget.fetch(id).catchError((Object _) => null),
            ),
            builder: (context, snapshot) => snapshot.data == null
                ? const SizedBox.shrink()
                : _row(id, snapshot.data!),
          ),
    ],
  );
}
