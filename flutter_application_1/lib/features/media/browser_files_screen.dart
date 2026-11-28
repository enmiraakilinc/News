// ignore_for_file: curly_braces_in_flow_control_structures

import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:video_player/video_player.dart';
import 'package:audioplayers/audioplayers.dart';

class BrowserFilesScreen extends StatefulWidget {
  const BrowserFilesScreen({super.key});
  @override
  State<BrowserFilesScreen> createState() => _BrowserFilesScreenState();
}

class _BrowserFilesScreenState extends State<BrowserFilesScreen> {
  static const _channel = MethodChannel('app/browser_files');
  List<File> _files = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<Directory> _folder() async {
    final root = await getApplicationSupportDirectory();
    return Directory('${root.path}/browser_downloads');
  }

  Future<void> _load() async {
    try {
      final dir = await _folder();
      if (await dir.exists()) {
        final listed = await dir
            .list(followLinks: false)
            .where((e) => e is File)
            .cast<File>()
            .where((file) => !file.path.endsWith('.part'))
            .toList();
        final items = <File>[];
        for (final file in listed) {
          try {
            if (await file.length() > 0) {
              items.add(file);
            } else {
              await file.delete();
            }
          } catch (_) {}
        }
        items.sort(
          (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
        );
        if (mounted) setState(() => _files = items);
      } else if (mounted) {
        setState(() => _files = const []);
      }
    } catch (_) {
      if (mounted) setState(() => _files = const []);
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _share(File file) async {
    try {
      await _channel.invokeMethod<void>('share', {'path': file.path});
    } on PlatformException catch (error) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? 'Dosya paylaşılamadı.')),
        );
    }
  }

  Future<void> _delete(File file) async {
    await file.delete();
    await _load();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Dosyalarım'),
      actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh))],
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _files.isEmpty
        ? const Center(child: Text('Tarayıcıdan kaydedilmiş dosya yok.'))
        : ListView.builder(
            itemCount: _files.length,
            itemBuilder: (context, index) {
              final file = _files[index];
              final name = file.path.split(Platform.pathSeparator).last;
              return ListTile(
                leading: const Icon(Icons.insert_drive_file_outlined),
                title: Text(
                  name.replaceFirst(RegExp(r'^\d+_'), ''),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text(
                  '${(file.lengthSync() / 1024).toStringAsFixed(0)} KB',
                ),
                onTap: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => BrowserFileViewer(file: file),
                  ),
                ),
                trailing: PopupMenuButton<String>(
                  onSelected: (value) =>
                      value == 'share' ? _share(file) : _delete(file),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'share',
                      child: Text('Dışa aktar / paylaş'),
                    ),
                    PopupMenuItem(value: 'delete', child: Text('Sil')),
                  ],
                ),
              );
            },
          ),
  );
}

class BrowserFileViewer extends StatefulWidget {
  final File file;
  const BrowserFileViewer({super.key, required this.file});
  @override
  State<BrowserFileViewer> createState() => _BrowserFileViewerState();
}

class _BrowserFileViewerState extends State<BrowserFileViewer> {
  VideoPlayerController? _video;
  final AudioPlayer _audio = AudioPlayer();
  String? _text;
  bool _playing = false;
  int _pdfPageCount = 0;
  final Map<int, Future<Uint8List?>> _pdfPages = {};
  static const _filesChannel = MethodChannel('app/browser_files');
  String get _extension => widget.file.path.split('.').last.toLowerCase();
  bool get _isImage =>
      {'png', 'jpg', 'jpeg', 'webp', 'gif', 'bmp'}.contains(_extension);
  bool get _isVideo =>
      {'mp4', 'm4v', 'webm', '3gp', 'mov', 'mkv', 'avi'}.contains(_extension);
  bool get _isAudio =>
      {'mp3', 'm4a', 'aac', 'wav', 'ogg', 'opus', 'flac'}.contains(_extension);
  bool get _isText => {
    'txt',
    'csv',
    'tsv',
    'json',
    'jsonl',
    'html',
    'htm',
    'css',
    'scss',
    'xml',
    'md',
    'markdown',
    'log',
    'py',
    'js',
    'mjs',
    'cjs',
    'ts',
    'tsx',
    'jsx',
    'kt',
    'kts',
    'java',
    'dart',
    'c',
    'cc',
    'cpp',
    'cxx',
    'h',
    'hpp',
    'cs',
    'go',
    'rs',
    'php',
    'rb',
    'swift',
    'lua',
    'fish',
    'sh',
    'bash',
    'zsh',
    'ps1',
    'psm1',
    'bat',
    'cmd',
    'sql',
    'yaml',
    'yml',
    'toml',
    'ini',
    'cfg',
    'conf',
    'env',
    'properties',
    'gradle',
    'cmake',
    'mk',
    'dockerfile',
    'tf',
    'tfvars',
    'rtf',
    'svg',
  }.contains(_extension);
  bool get _isApk => _extension == 'apk';
  bool get _isPdf => _extension == 'pdf';

  @override
  void initState() {
    super.initState();
    if (_isVideo) {
      _video = VideoPlayerController.file(widget.file)
        ..initialize().then((_) {
          if (mounted) setState(() {});
        });
    } else if (_isText) {
      widget.file
          .readAsString()
          .then((value) {
            if (mounted) setState(() => _text = value);
          })
          .catchError((_) {
            if (mounted) setState(() => _text = 'Bu metin dosyası açılamadı.');
          });
    } else if (_isPdf && Platform.isAndroid) {
      _loadPdfPageCount();
    }
    _audio.onPlayerStateChanged.listen((state) {
      if (mounted) setState(() => _playing = state == PlayerState.playing);
    });
  }

  Future<void> _loadPdfPageCount() async {
    try {
      final count = await _filesChannel.invokeMethod<int>('pdfPageCount', {
        'path': widget.file.path,
      });
      if (mounted) setState(() => _pdfPageCount = count ?? 0);
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? 'PDF açılamadı.')),
        );
      }
    }
  }

  Future<Uint8List?> _loadPdfPage(int page) async {
    try {
      return await _filesChannel.invokeMethod<Uint8List>('renderPdfPage', {
        'path': widget.file.path,
        'page': page,
      });
    } on PlatformException {
      return null;
    }
  }

  Future<Uint8List?> _pdfPage(int page) =>
      _pdfPages.putIfAbsent(page, () => _loadPdfPage(page));

  Future<void> _installApk() async {
    try {
      await _filesChannel.invokeMethod<void>('installApk', {
        'path': widget.file.path,
      });
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error.message ?? 'Android Paket Yükleyici açılamadı.',
            ),
            duration: const Duration(seconds: 5),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _video?.dispose();
    _audio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget.file.path.split(Platform.pathSeparator).last,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    ),
    body: Center(
      child: _isImage
          ? InteractiveViewer(child: Image.file(widget.file))
          : _isVideo
          ? _video?.value.isInitialized == true
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AspectRatio(
                        aspectRatio: _video!.value.aspectRatio,
                        child: VideoPlayer(_video!),
                      ),
                      IconButton(
                        onPressed: () {
                          setState(() {
                            _video!.value.isPlaying
                                ? _video!.pause()
                                : _video!.play();
                          });
                        },
                        icon: Icon(
                          _video!.value.isPlaying
                              ? Icons.pause
                              : Icons.play_arrow,
                        ),
                      ),
                    ],
                  )
                : const CircularProgressIndicator()
          : _isAudio
          ? IconButton(
              onPressed: () async {
                if (_playing) {
                  await _audio.pause();
                } else {
                  await _audio.play(DeviceFileSource(widget.file.path));
                }
              },
              iconSize: 56,
              icon: Icon(_playing ? Icons.pause_circle : Icons.play_circle),
            )
          : _isPdf && Platform.isAndroid
          ? _pdfPageCount == 0
                ? const CircularProgressIndicator()
                : PageView.builder(
                    itemCount: _pdfPageCount,
                    itemBuilder: (context, index) => FutureBuilder<Uint8List?>(
                      future: _pdfPage(index),
                      builder: (context, snapshot) => snapshot.hasData
                          ? InteractiveViewer(
                              child: Image.memory(snapshot.data!),
                            )
                          : snapshot.hasError
                          ? const Text('PDF sayfası açılamadı.')
                          : const Center(child: CircularProgressIndicator()),
                    ),
                  )
          : _isText
          ? _text == null
                ? const CircularProgressIndicator()
                : SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: SelectableText(_text!),
                  )
          : Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _isApk
                      ? 'APK paketi indirildi. Açmak için Android’in uygulama yükleme izni gerekebilir.'
                      : 'Bu dosyanın önizlemesi uygulama içinde desteklenmiyor.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                if (_isApk && Platform.isAndroid)
                  FilledButton.icon(
                    onPressed: _installApk,
                    icon: const Icon(Icons.install_mobile),
                    label: const Text('Android Paket Yükleyici ile kur'),
                  )
                else
                  FilledButton.icon(
                    onPressed: () => OpenFilex.open(widget.file.path),
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Uygun uygulamayla aç'),
                  ),
              ],
            ),
    ),
  );
}
