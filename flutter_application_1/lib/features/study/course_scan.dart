// Kamerayla art arda sayfa çekip tek PDF yapar.
import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../../core/utils/user_errors.dart';
import '../media/camera_capture_screen.dart';

/// JPEG'in genişlik, yükseklik ve renk kanalı sayısı (SOF başlığından).
(int, int, int) jpegInfo(Uint8List b) {
  if (b.length < 4 || b[0] != 0xff || b[1] != 0xd8) {
    throw const FormatException('Sayfa görseli okunamadı.');
  }
  var i = 2;
  while (i + 9 < b.length) {
    if (b[i] != 0xff) break;
    final marker = b[i + 1];
    if (marker == 0xff) {
      i++;
      continue;
    }
    // C4, C8 ve CC çerçeve başlığı değildir.
    if (marker >= 0xc0 &&
        marker <= 0xcf &&
        marker != 0xc4 &&
        marker != 0xc8 &&
        marker != 0xcc) {
      return ((b[i + 7] << 8) | b[i + 8], (b[i + 5] << 8) | b[i + 6], b[i + 9]);
    }
    i += 2 + ((b[i + 2] << 8) | b[i + 3]);
  }
  throw const FormatException('Sayfa görseli okunamadı.');
}

/// Her JPEG bir sayfa olur. Görsel yeniden sıkıştırılmadan PDF'e gömülür.
Uint8List buildScanPdf(List<Uint8List> pages) {
  if (pages.isEmpty) throw ArgumentError('Sayfa yok');
  final out = BytesBuilder();
  final offsets = <int>[];
  void text(String s) => out.add(s.codeUnits);
  void begin() {
    offsets.add(out.length);
    text('${offsets.length} 0 obj\n');
  }

  text('%PDF-1.4\n');
  begin();
  text('<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');
  begin();
  final kids = [for (var i = 0; i < pages.length; i++) '${3 + i * 3} 0 R'];
  text(
    '<< /Type /Pages /Count ${pages.length} /Kids [${kids.join(' ')}] >>\n'
    'endobj\n',
  );
  for (var i = 0; i < pages.length; i++) {
    final jpeg = pages[i];
    final (width, height, channels) = jpegInfo(jpeg);
    // Kısa kenar A4 genişliği (595 pt); sayfa görselin oranını alır.
    final scale = 595 / (width < height ? width : height);
    final w = (width * scale).toStringAsFixed(2);
    final h = (height * scale).toStringAsFixed(2);
    final base = 3 + i * 3;
    begin();
    text(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 $w $h] '
      '/Resources << /XObject << /P ${base + 2} 0 R >> >> '
      '/Contents ${base + 1} 0 R >>\nendobj\n',
    );
    final draw = 'q $w 0 0 $h 0 0 cm /P Do Q';
    begin();
    text('<< /Length ${draw.length} >>\nstream\n$draw\nendstream\nendobj\n');
    final color = switch (channels) {
      1 => '/DeviceGray',
      4 => '/DeviceCMYK',
      _ => '/DeviceRGB',
    };
    begin();
    text(
      '<< /Type /XObject /Subtype /Image /Width $width /Height $height '
      '/ColorSpace $color /BitsPerComponent 8 /Filter /DCTDecode '
      '/Length ${jpeg.length} >>\nstream\n',
    );
    out.add(jpeg);
    text('\nendstream\nendobj\n');
  }
  final xref = out.length;
  text('xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n');
  for (final offset in offsets) {
    text('${offset.toString().padLeft(10, '0')} 00000 n \n');
  }
  text(
    'trailer\n<< /Size ${offsets.length + 1} /Root 1 0 R >>\n'
    'startxref\n$xref\n%%EOF\n',
  );
  return out.takeBytes();
}

class CourseScanScreen extends StatefulWidget {
  /// PDF derse eklendiyse true döner; false ise sayfalar ekranda kalır.
  final Future<bool> Function(File pdf, String name) onSave;
  const CourseScanScreen({super.key, required this.onSave});
  @override
  State<CourseScanScreen> createState() => _CourseScanScreenState();
}

class _CourseScanScreenState extends State<CourseScanScreen> {
  final _pages = <String>[];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _capture());
  }

  @override
  void dispose() {
    for (final path in _pages) {
      _discard(path);
    }
    super.dispose();
  }

  void _discard(String path) =>
      File(path).delete().then((_) {}).catchError((_) {});

  Future<void> _capture() async {
    if (!mounted || _busy) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => CameraCaptureScreen(
          video: false,
          onShot: (XFile shot) {
            if (mounted) {
              setState(() => _pages.add(shot.path));
            } else {
              _discard(shot.path);
            }
          },
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (_busy || _pages.isEmpty) return;
    setState(() => _busy = true);
    File? pdf;
    try {
      final images = <Uint8List>[];
      for (final path in _pages) {
        final jpeg = await FlutterImageCompress.compressWithFile(
          path,
          minWidth: 1600,
          minHeight: 1600,
          quality: 80,
        );
        if (jpeg == null) throw Exception('Bir sayfa okunamadı.');
        images.add(jpeg);
      }
      final bytes = await compute(buildScanPdf, images);
      pdf = File('${(await getTemporaryDirectory()).path}/${const Uuid().v4()}');
      await pdf.writeAsBytes(bytes, flush: true);
      final now = DateTime.now();
      String two(int value) => value.toString().padLeft(2, '0');
      final name =
          'Tarama ${now.year}-${two(now.month)}-${two(now.day)} '
          '${two(now.hour)}.${two(now.minute)}.pdf';
      if (await widget.onSave(pdf, name) && mounted) {
        for (final path in _pages) {
          _discard(path);
        }
        setState(_pages.clear);
        // PopScope boş listeyi gördükten sonra kapan.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) Navigator.pop(context);
        });
      }
    } catch (error) {
      if (mounted) showUserError(context, error);
    } finally {
      if (pdf != null && await pdf.exists()) await pdf.delete();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _leave() async {
    if (_busy) return;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Taranan sayfalar atılsın mı?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('At'),
          ),
        ],
      ),
    );
    if (leave == true && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _pages.isEmpty && !_busy,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _leave();
    },
    child: Scaffold(
      appBar: AppBar(title: Text('Not tara · ${_pages.length} sayfa')),
      body: _pages.isEmpty
          ? const Center(child: Text('İlk sayfayı çek.'))
          : ReorderableListView.builder(
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: _pages.length,
              // Sıra, satır basılı tutulup sürüklenerek değişir.
              onReorder: (from, to) {
                if (_busy) return;
                setState(() {
                  final page = _pages.removeAt(from);
                  _pages.insert(to > from ? to - 1 : to, page);
                });
              },
              itemBuilder: (context, index) => ListTile(
                key: ValueKey(_pages[index]),
                leading: SizedBox(
                  width: 56,
                  height: 72,
                  child: Image.file(
                    File(_pages[index]),
                    fit: BoxFit.cover,
                    cacheWidth: 160,
                    errorBuilder: (_, _, _) => const Icon(Icons.broken_image),
                  ),
                ),
                title: Text('Sayfa ${index + 1}'),
                trailing: IconButton(
                  tooltip: 'Sayfayı sil',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: _busy
                      ? null
                      : () {
                          _discard(_pages[index]);
                          setState(() => _pages.removeAt(index));
                        },
                ),
              ),
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Wrap(
            alignment: WrapAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              OutlinedButton.icon(
                onPressed: _busy ? null : _capture,
                icon: const Icon(Icons.add_a_photo_outlined),
                label: const Text('Sayfa çek'),
              ),
              FilledButton.icon(
                onPressed: _busy || _pages.isEmpty ? null : _save,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('PDF olarak ekle'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
