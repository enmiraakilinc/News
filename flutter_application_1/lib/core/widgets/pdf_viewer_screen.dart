// Tarayicidan indirilen PDF dosyasini uygulama icinde gosterir.
// Sayfalar Android'in PdfRenderer'i ile (BrowserFilesBridge.kt) gerektikce
// tek tek cizilir; dosya baska uygulamaya verilmez.
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../security/secure_screen.dart';

class PdfPageSource {
  const PdfPageSource({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('app/browser_files');
  final MethodChannel _channel;

  Future<int> pageCount(String path) async =>
      await _channel.invokeMethod<int>('pdfPageCount', {'path': path}) ?? 0;

  Future<Uint8List> page(String path, int index) async {
    final bytes = await _channel.invokeMethod<Uint8List>('renderPdfPage', {
      'path': path,
      'page': index,
    });
    if (bytes == null) throw const FormatException('PDF sayfası çizilemedi.');
    return bytes;
  }
}

class PdfViewerScreen extends StatefulWidget {
  const PdfViewerScreen({
    super.key,
    required this.file,
    this.source = const PdfPageSource(),
  });
  final File file;
  final PdfPageSource source;

  @override
  State<PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<PdfViewerScreen> {
  late final Future<int> _count;
  final _pages = <int, Future<Uint8List>>{};

  @override
  void initState() {
    super.initState();
    unawaited(SecureScreen.enable());
    _count = widget.source.pageCount(widget.file.path);
  }

  Future<Uint8List> _page(int index) =>
      _pages[index] ??= widget.source.page(widget.file.path, index);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.file.uri.pathSegments.last.replaceFirst(RegExp(r'^\d+_'), ''),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ),
    backgroundColor: Colors.grey.shade300,
    body: FutureBuilder<int>(
      future: _count,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'PDF açılamadı. Dosya bozuk veya şifreli olabilir.',
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        final count = snapshot.data;
        if (count == null) {
          return const Center(child: CircularProgressIndicator());
        }
        if (count == 0) {
          return const Center(child: Text('Bu PDF boş.'));
        }
        return InteractiveViewer(
          maxScale: 5,
          child: ListView.builder(
            padding: const EdgeInsets.all(8),
            itemCount: count,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AspectRatio(
                aspectRatio: 1 / 1.414,
                child: FutureBuilder<Uint8List>(
                  future: _page(index),
                  builder: (context, page) {
                    if (page.hasError) {
                      return Center(
                        child: Text('Sayfa ${index + 1} çizilemedi.'),
                      );
                    }
                    final bytes = page.data;
                    if (bytes == null) {
                      return Container(
                        color: Colors.white,
                        alignment: Alignment.center,
                        child: Text('Sayfa ${index + 1} / $count'),
                      );
                    }
                    return Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      semanticLabel: 'Sayfa ${index + 1}',
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}
