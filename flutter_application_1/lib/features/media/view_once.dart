// Bir kez açılan fotoğrafın balonu ve tam ekranı.
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../core/security/secure_screen.dart';
import '../../core/utils/user_errors.dart';
import '../pair/couple_service.dart';
import 'chat_media.dart';

const viewOnceLabel = 'Bir kez görüntülenen fotoğraf';

/// Balonda gösterilen yazı; [data] sunucudaki medya kaydıdır.
String viewOnceStatus(Map<String, dynamic>? data, String? uid) {
  if (data == null) return 'Fotoğraf artık yok';
  final opened = data['opened'] as Map? ?? const {};
  final done = data['owner'] == uid ? opened.isNotEmpty : opened[uid] != null;
  return done ? 'Açıldı' : viewOnceLabel;
}

class ViewOnceContent extends StatefulWidget {
  final String id;
  final String? uid;
  final Stream<Map<String, dynamic>?>? state;
  const ViewOnceContent({super.key, required this.id, this.uid, this.state});
  @override
  State<ViewOnceContent> createState() => _ViewOnceContentState();
}

class _ViewOnceContentState extends State<ViewOnceContent> {
  late final _state = widget.state ?? ChatMedia.watch(widget.id);
  bool _opened = false;

  @override
  Widget build(BuildContext context) => StreamBuilder<Map<String, dynamic>?>(
    stream: _state,
    builder: (context, snapshot) {
      final uid = widget.uid ?? CoupleService.uid;
      final loaded =
          snapshot.connectionState == ConnectionState.active ||
          snapshot.hasData;
      final label = _opened
          ? 'Açıldı'
          : loaded
          ? viewOnceStatus(snapshot.data, uid)
          : viewOnceLabel;
      final canOpen =
          !_opened &&
          label == viewOnceLabel &&
          snapshot.data != null &&
          snapshot.data!['owner'] != uid;
      return TextButton.icon(
        onPressed: canOpen
            ? () {
                setState(() => _opened = true);
                Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ViewOnceScreen(id: widget.id),
                  ),
                );
              }
            : null,
        icon: Icon(
          label == 'Açıldı' ? Icons.drafts_outlined : Icons.looks_one_outlined,
        ),
        label: Text(label),
      );
    },
  );
}

class ViewOnceScreen extends StatefulWidget {
  final String id;
  final Future<void> Function(String id)? claim;
  final Future<Uint8List> Function(String id)? load;
  const ViewOnceScreen({super.key, required this.id, this.claim, this.load});
  @override
  State<ViewOnceScreen> createState() => _ViewOnceScreenState();
}

class _ViewOnceScreenState extends State<ViewOnceScreen> {
  Uint8List? _bytes;
  Object? _error;
  bool _claimed = false;

  @override
  void initState() {
    super.initState();
    SecureScreen.enable();
    _open();
  }

  Future<void> _open() async {
    setState(() => _error = null);
    try {
      if (!_claimed) {
        await (widget.claim ?? ChatMedia.claimViewOnce)(widget.id);
        _claimed = true;
      }
      final bytes = await (widget.load ?? ChatMedia.downloadViewOnce)(
        widget.id,
      );
      if (mounted) setState(() => _bytes = bytes);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    }
  }

  @override
  void dispose() {
    final bytes = _bytes;
    // Çözülen resim Flutter'ın resim önbelleğinde de kalmasın.
    if (bytes != null) MemoryImage(bytes).evict();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
    ),
    body: Center(
      child: _bytes != null
          ? InteractiveViewer(maxScale: 6, child: Image.memory(_bytes!))
          : _error != null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    userError(_error!, fallback: 'Fotoğraf açılamadı.'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                FilledButton(
                  onPressed: _open,
                  child: const Text('Yeniden dene'),
                ),
              ],
            )
          : const CircularProgressIndicator(),
    ),
  );
}
