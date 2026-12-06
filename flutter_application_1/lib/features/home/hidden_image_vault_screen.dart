// ignore_for_file: curly_braces_in_flow_control_structures

import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:gal/gal.dart';
import '../media/full_image_screen.dart';
import '../pair/couple_service.dart';

class HiddenImageVaultScreen extends StatefulWidget {
  final String coupleId, secret;
  const HiddenImageVaultScreen({
    super.key,
    required this.coupleId,
    required this.secret,
  });
  @override
  State<HiddenImageVaultScreen> createState() => _HiddenImageVaultScreenState();
}

class _HiddenImageVaultScreenState extends State<HiddenImageVaultScreen> {
  final _scroll = ScrollController();
  final List<HiddenImage> _images = [];
  DocumentSnapshot<Map<String, dynamic>>? _cursor;
  bool _hasMore = true, _loading = false;
  int _requestGeneration = 0;
  final Set<String> _decoding = {};
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_nearEnd);
    _prepareVault();
  }

  Future<void> _prepareVault() async {
    unawaited(_migrateOldPhotos());
    await _showCached();
    await _loadPage(reset: true);
  }

  /// Telefonda saklanan son resimleri sunucuyu beklemeden gosterir; her resim
  /// cozuldukce tek tek belirir.
  Future<void> _showCached() async {
    final entries = await CoupleService.cachedHiddenImages(widget.coupleId);
    if (!mounted || entries.isEmpty || _images.isNotEmpty) return;
    setState(() {
      _images.addAll([
        for (final entry in entries) CoupleService.hiddenImageFrom(entry, null),
      ]);
      _decoding.addAll(entries.map((e) => e.id));
    });
    // Cozme arka planda surer; sunucu istegi bunu beklemez.
    unawaited(() async {
      for (final entry in entries) {
        final bytes = await CoupleService.decodeHiddenImage(
          entry,
          widget.secret,
        );
        if (!mounted) return;
        final index = _images.indexWhere((image) => image.id == entry.id);
        setState(() {
          _decoding.remove(entry.id);
          if (index >= 0 && _images[index].image == null && bytes != null) {
            _images[index] = CoupleService.hiddenImageFrom(entry, bytes);
          }
        });
      }
    }());
  }

  Future<void> _migrateOldPhotos() async {
    try {
      final count = await CoupleService.migrateTimelinePhotosToVault(
        widget.coupleId,
      );
      if (count > 0 && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$count eski fotoğraf kasaya aktarıldı.')),
        );
        if (_scroll.hasClients && _scroll.position.pixels <= 0) {
          await _loadPage(reset: true);
        }
      }
    } catch (_) {
      // Migration is retryable and never removes the original timeline data.
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _nearEnd() {
    if (!_scroll.hasClients) return;
    if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 500)
      _loadPage();
  }

  Future<void> _loadPage({bool reset = false}) async {
    if ((_loading && !reset) || (!reset && !_hasMore)) return;
    final generation = reset ? ++_requestGeneration : _requestGeneration;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        // Eldeki (telefondaki) resimler yenisi gelene kadar ekranda kalir.
        _cursor = null;
        _hasMore = true;
      }
    });
    try {
      final page = await CoupleService.hiddenImagesPage(
        widget.coupleId,
        widget.secret,
        after: _cursor,
        limit: 12,
      );
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        if (reset) {
          _images.clear();
          _decoding.clear();
        }
        _images.addAll(page.items);
        _cursor = page.cursor;
        _hasMore = page.hasMore;
      });
    } catch (_) {
      if (mounted && generation == _requestGeneration)
        setState(
          () => _error = 'Kasa yüklenemedi. Bağlantını kontrol edip yenile.',
        );
    } finally {
      if (mounted && generation == _requestGeneration) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _remove(HiddenImage image) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Resmi kasadan sil'),
        content: const Text('Bu resim kalıcı olarak silinecek.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await CoupleService.deleteHiddenImage(image.id);
      if (mounted)
        setState(() => _images.removeWhere((item) => item.id == image.id));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Resim kasadan silinemedi.')),
        );
      }
    }
  }

  Future<void> _react(HiddenImage image) async {
    final c = TextEditingController(text: image.myReaction ?? '');
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Tepki'),
        content: TextField(
          controller: c,
          maxLength: 8,
          decoration: const InputDecoration(hintText: 'Bir emoji yaz'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, ''),
            child: const Text('Kaldır'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: const Text('Kaydet'),
          ),
        ],
      ),
    );
    c.dispose();
    if (value != null)
      await CoupleService.setHiddenImageReaction(
        image.id,
        value.isEmpty ? null : value,
      );
  }

  Future<void> _save(HiddenImage image) async {
    if (image.fromMe) {
      try {
        await Gal.putImageBytes(image.image as Uint8List);
      } catch (_) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Resim galeriye kaydedilemedi.')),
          );
      }
    } else {
      try {
        await CoupleService.requestDownload(
          kind: 'hiddenimage',
          itemId: image.id,
          ownerUid: image.ownerUid,
        );
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('İndirme isteği gönderildi.')),
          );
      } catch (_) {
        if (mounted)
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('İndirme isteği gönderilemedi.')),
          );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Gizli resimler kasası'),
      actions: [
        IconButton(
          onPressed: () => _loadPage(reset: true),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),
    body: _images.isEmpty && _loading
        ? const Center(child: CircularProgressIndicator())
        : _images.isEmpty && _error != null
        ? Center(
            child: TextButton.icon(
              onPressed: () => _loadPage(reset: true),
              icon: const Icon(Icons.refresh),
              label: Text(_error!),
            ),
          )
        : _images.isEmpty
        ? const Center(child: Text('Kasada henüz resim yok.'))
        : RefreshIndicator(
            onRefresh: () => _loadPage(reset: true),
            child: GridView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: 10,
                mainAxisSpacing: 10,
              ),
              itemCount: _images.length + (_loading || _hasMore ? 1 : 0),
              itemBuilder: (context, index) {
                if (index >= _images.length)
                  return const Center(child: CircularProgressIndicator());
                final image = _images[index];
                return Card(
                  clipBehavior: Clip.antiAlias,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (image.image != null)
                        GestureDetector(
                          onTap: () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                              builder: (_) => FullImageScreen(
                                bytes: image.image,
                                onDelete: () =>
                                    CoupleService.deleteHiddenImage(image.id),
                              ),
                            ),
                          ),
                          child: Image.memory(
                            image.image!,
                            fit: BoxFit.cover,
                            cacheWidth: 480,
                          ),
                        )
                      else if (_decoding.contains(image.id))
                        const Center(
                          child: SizedBox.square(
                            dimension: 22,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      else
                        const Center(child: Icon(Icons.lock_outline)),
                      Positioned(
                        top: 4,
                        right: 4,
                        child: IconButton.filledTonal(
                          onPressed: () => _remove(image),
                          icon: const Icon(Icons.delete_outline),
                        ),
                      ),
                      Positioned(
                        bottom: 4,
                        left: 4,
                        child: IconButton.filledTonal(
                          onPressed: () => _react(image),
                          icon: Text(image.myReaction ?? '☺'),
                        ),
                      ),
                      Positioned(
                        bottom: 4,
                        right: 4,
                        child: IconButton.filledTonal(
                          onPressed: image.fromMe && image.image == null
                              ? null
                              : () => _save(image),
                          icon: const Icon(Icons.download),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
  );
}
