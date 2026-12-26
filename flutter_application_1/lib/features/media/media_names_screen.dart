// Gondermeden once: onizleme (buyutulebilir), isimler ve indirme secimi.
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'full_image_screen.dart';
import 'media_viewer.dart';

String _two(int value) => value.toString().padLeft(2, '0');

String datedMediaName({bool video = false, DateTime? at}) {
  final t = at ?? DateTime.now();
  return '${video ? 'Video' : 'Foto'}_${_two(t.day)}.${_two(t.month)}.${t.year}'
      '_${_two(t.hour)}-${_two(t.minute)}';
}

String datedNoteName({DateTime? at}) {
  final t = at ?? DateTime.now();
  return 'Not_${t.year}-${_two(t.month)}-${_two(t.day)}'
      '_${_two(t.hour)}-${_two(t.minute)}';
}

class MediaNamesScreen extends StatefulWidget {
  final List<String> names;
  final Uint8List? photo;
  final bool splitVideo;

  /// Onizlenecek dosyalar (fotograf veya video parcalari). Bos ise yalnizca
  /// [photo] gosterilir.
  final List<String> files;
  final bool video;

  /// Verilirse "Indirilebilir / Indirilemez" secimi bu ekranda yapilir;
  /// secim bu degere yazilir (gonderen ekran okur).
  final ValueNotifier<bool>? downloadable;

  /// Verilirse "Bir kez görüntülensin" anahtarı çıkar (yalnızca fotoğraf).
  final ValueNotifier<bool>? viewOnce;
  const MediaNamesScreen({
    super.key,
    required this.names,
    this.photo,
    this.splitVideo = true,
    this.files = const [],
    this.video = false,
    this.downloadable,
    this.viewOnce,
  });
  @override
  State<MediaNamesScreen> createState() => _MediaNamesScreenState();
}

class _MediaNamesScreenState extends State<MediaNamesScreen> {
  late final _names = widget.names
      .map((n) => TextEditingController(text: n))
      .toList();
  final _form = GlobalKey<FormState>();
  @override
  void dispose() {
    for (final c in _names) {
      c.dispose();
    }
    super.dispose();
  }

  void _openPhoto({Uint8List? bytes, String? path}) => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => FullImageScreen(bytes: bytes, imagePath: path),
    ),
  );

  void _openVideo(String path) => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => PrivateVideoScreen(file: File(path))),
  );

  Widget _preview() {
    final files = widget.files;
    if (files.isEmpty && widget.photo == null) return const SizedBox.shrink();
    // Tek oge buyuk, birden fazla oge yana kayan serit olarak gosterilir.
    final single = files.length <= 1;
    final height = single ? 260.0 : 150.0;
    Widget tile(int index) {
      final path = files.isEmpty ? null : files[index];
      final child = widget.video && path != null
          ? _VideoFrame(path: path, onOpen: () => _openVideo(path))
          : GestureDetector(
              key: Key('media-preview-$index'),
              onTap: () => _openPhoto(
                bytes: path == null ? widget.photo : null,
                path: path,
              ),
              child: path == null
                  ? Image.memory(
                      widget.photo!,
                      fit: BoxFit.contain,
                      cacheWidth: 1080,
                    )
                  : Image.file(
                      File(path),
                      fit: BoxFit.cover,
                      cacheWidth: single ? 1080 : 400,
                      errorBuilder: (_, _, _) =>
                          const Center(child: Icon(Icons.broken_image)),
                    ),
            );
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: Colors.black, child: child),
            const Positioned(
              right: 6,
              bottom: 6,
              child: IgnorePointer(
                child: CircleAvatar(
                  radius: 14,
                  backgroundColor: Colors.black54,
                  child: Icon(Icons.zoom_in, size: 18, color: Colors.white),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            height: height,
            child: single
                ? tile(0)
                : ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: files.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) =>
                        SizedBox(width: height * .8, child: tile(i)),
                  ),
          ),
          const SizedBox(height: 4),
          Text(
            widget.video
                ? 'Dokun: tam ekran izle, iki parmakla büyüt.'
                : 'Dokun: tam ekran aç, iki parmakla büyüt.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Göndermeden önce')),
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _preview(),
          if (widget.viewOnce != null)
            ValueListenableBuilder<bool>(
              valueListenable: widget.viewOnce!,
              builder: (context, value, _) => SwitchListTile(
                key: const Key('media-view-once'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Bir kez görüntülensin'),
                subtitle: const Text(
                  'Karşı taraf bir kez açar; indiremez ve yeniden açamaz.',
                ),
                value: value,
                onChanged: (on) => widget.viewOnce!.value = on,
              ),
            ),
          if (widget.downloadable != null)
            ValueListenableBuilder<bool>(
              valueListenable: widget.downloadable!,
              builder: (context, value, _) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: SegmentedButton<bool>(
                  key: const Key('media-downloadable'),
                  segments: const [
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.download_outlined),
                      label: Text('İndirilebilir'),
                    ),
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.visibility_outlined),
                      label: Text('İndirilemez'),
                    ),
                  ],
                  selected: {value},
                  onSelectionChanged: (choice) =>
                      widget.downloadable!.value = choice.first,
                ),
              ),
            ),
          if (widget.downloadable != null)
            ValueListenableBuilder<bool>(
              valueListenable: widget.downloadable!,
              builder: (context, value, _) => Text(
                value
                    ? 'Karşı taraf indirmek isterse her seferinde sana sorulur.'
                    : 'Karşı taraf yalnızca izleyebilir, indiremez.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          if (_names.length > 1)
            Text(
              widget.splitVideo
                  ? 'Video ${_names.length} parçaya ayrıldı. Her parçaya ayrı isim verebilirsin.'
                  : '${_names.length} ek seçildi. Tek onayla sırayla gönderilecek.',
            ),
          ExpansionTile(
            initiallyExpanded: _names.length > 1,
            title: const Text('İsim ekle veya değiştir'),
            children: [
              for (var i = 0; i < _names.length; i++)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: TextFormField(
                    controller: _names[i],
                    maxLength: 120,
                    decoration: InputDecoration(
                      labelText: _names.length == 1
                          ? 'İsim'
                          : widget.splitVideo
                          ? '${i + 1}. parçanın ismi'
                          : '${i + 1}. ekin ismi',
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Bir isim yaz.'
                        : null,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () {
              if (_form.currentState!.validate()) {
                Navigator.pop(
                  context,
                  _names.map((c) => c.text.trim()).toList(),
                );
              }
            },
            child: const Text('Gönder'),
          ),
        ],
      ),
    ),
  );
}

/// Videonun ilk karesi; dokununca tam ekran oynatici acilir. Oynatici yalnizca
/// ilk kare icin kurulur ve sessiz/duraklatilmis kalir (pil ve bellek dostu).
class _VideoFrame extends StatefulWidget {
  final String path;
  final VoidCallback onOpen;
  const _VideoFrame({required this.path, required this.onOpen});
  @override
  State<_VideoFrame> createState() => _VideoFrameState();
}

class _VideoFrameState extends State<_VideoFrame> {
  VideoPlayerController? _controller;
  bool _ready = false;
  @override
  void initState() {
    super.initState();
    final controller = VideoPlayerController.file(File(widget.path));
    _controller = controller;
    controller
        .initialize()
        .then((_) async {
          await controller.setVolume(0);
          if (mounted) setState(() => _ready = true);
        })
        .catchError((Object _) {});
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: const Key('media-preview-video'),
    onTap: () {
      _controller?.pause();
      widget.onOpen();
    },
    child: Stack(
      fit: StackFit.expand,
      children: [
        if (_ready)
          FittedBox(
            fit: BoxFit.contain,
            child: SizedBox(
              width: _controller!.value.size.width,
              height: _controller!.value.size.height,
              child: VideoPlayer(_controller!),
            ),
          ),
        const Center(
          child: CircleAvatar(
            radius: 26,
            backgroundColor: Colors.black54,
            child: Icon(Icons.play_arrow, size: 34, color: Colors.white),
          ),
        ),
      ],
    ),
  );
}
