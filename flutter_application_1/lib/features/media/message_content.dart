// Mesajın metin veya medya gövdesini çizer.
import 'dart:convert';
import 'dart:async';
import 'chat_media.dart';
import 'view_once.dart';
import 'dart:typed_data';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';
import 'audio_file_types.dart';
import '../location/location_share.dart';
import 'media_viewer.dart';
import 'photo_gallery.dart';
import 'photo_reminder.dart';
import '../../core/utils/user_errors.dart';
import '../../core/utils/search_text.dart';
import 'chat_audio_player.dart';
import 'private_media_stream.dart';
import '../chat/chat_downloads.dart';
import '../../core/widgets/in_app_browser.dart';

const attachmentPrefix = 'NEURAL_FILE:';

Future<void> openChatPhoto(
  BuildContext context,
  String current,
  Uint8List bytes,
  List<String> messages, {
  Future<Uint8List> Function(String)? mediaLoader,
}) async {
  final photos = <String>[];
  for (final text in [...messages, if (!messages.contains(current)) current]) {
    if (photos.contains(text) || isViewOnce(text)) continue;
    try {
      if (!text.startsWith(mediaPrefix) && !text.startsWith(attachmentPrefix)) {
        continue;
      }
      final data = jsonDecode(text.substring(text.indexOf(':') + 1)) as Map;
      if (text == current || attachmentViewKind(data) == 'photo') {
        photos.add(text);
      }
    } catch (_) {
      /* Other messages are not gallery entries. */
    }
  }
  VoidCallback? save(String text) => text.startsWith(mediaPrefix)
      ? () => ChatDownloads.saveOrRequest(context, ChatMedia.idFrom(text))
      : null;
  void Function(BuildContext)? options(String text) =>
      text.startsWith(mediaPrefix)
      ? (viewer) => showPhotoOptions(viewer, text)
      : null;
  if (photos.length <= 1) {
    await showPrivatePhoto(
      context,
      bytes,
      onSave: save(current),
      onOptions: options(current),
    );
    return;
  }
  final items = [
    for (final text in photos)
      PrivatePhotoItem(
        load: () async {
          if (text.startsWith(mediaPrefix)) {
            return (mediaLoader ?? ChatMedia.download)(ChatMedia.idFrom(text));
          }
          final data =
              jsonDecode(text.substring(attachmentPrefix.length)) as Map;
          final raw = base64Decode(data['bytes'] as String);
          if (raw.length >
              chatAttachmentLimit(data['kind'] as String? ?? 'file')) {
            throw Exception('Fotoğraf çok büyük.');
          }
          return raw;
        },
        onSave: save(text),
        onOptions: options(text),
      ),
  ];
  if (context.mounted) {
    await showPrivateGallery(context, items, photos.indexOf(current), bytes);
  }
}

Future<bool> attachmentIsPhoto(Map data, Uint8List bytes) async {
  final kind = attachmentViewKind(data, bytes: bytes);
  if (kind == 'photo') return true;
  if (kind != 'file' || bytes.isEmpty) return false;
  // File metadata can be missing or changed by the sender. Ask Flutter's
  // actual image decoder before handing any unknown attachment to Android.
  try {
    final codec = await ui.instantiateImageCodec(bytes, targetWidth: 1);
    codec.dispose();
    return true;
  } catch (_) {
    return false;
  }
}

String attachmentViewKind(Map data, {Uint8List? bytes}) {
  // Some file pickers preserve an inaccurate name/type. Recognize supported
  // image signatures before choosing an external file application.
  if (bytes != null &&
      ((bytes.length >= 3 &&
              bytes[0] == 0xff &&
              bytes[1] == 0xd8 &&
              bytes[2] == 0xff) ||
          (bytes.length >= 8 &&
              bytes[0] == 0x89 &&
              bytes[1] == 0x50 &&
              bytes[2] == 0x4e &&
              bytes[3] == 0x47 &&
              bytes[4] == 13 &&
              bytes[5] == 10 &&
              bytes[6] == 26 &&
              bytes[7] == 10) ||
          (bytes.length >= 6 &&
              ascii
                  .decode(bytes.sublist(0, 6), allowInvalid: true)
                  .startsWith('GIF8')) ||
          (bytes.length >= 12 &&
              ascii.decode(bytes.sublist(0, 4), allowInvalid: true) == 'RIFF' &&
              ascii.decode(bytes.sublist(8, 12), allowInvalid: true) ==
                  'WEBP'))) {
    return 'photo';
  }
  final kind = data['kind'];
  if (kind == 'photo' || kind == 'video') return kind as String;
  final extension = (data['name'] as String? ?? '')
      .trim()
      .split('.')
      .last
      .toLowerCase();
  if (['mp4', 'mov', 'm4v', 'webm', 'mkv', '3gp', 'avi'].contains(extension)) {
    return 'video';
  }
  if ([
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'bmp',
    'heic',
    'heif',
  ].contains(extension)) {
    return 'photo';
  }
  return 'file';
}

String messagePreview(String text) {
  if (text.startsWith(locationPrefix)) return '📍 Konum paylaşımı';
  if (isViewOnce(text)) return '📷 $viewOnceLabel';
  if (text.startsWith(mediaPrefix)) {
    try {
      return '📎 ${jsonDecode(text.substring(mediaPrefix.length))["name"]}';
    } catch (_) {
      return '📎 Dosya';
    }
  }
  if (!text.startsWith(attachmentPrefix)) return text;
  try {
    return '📎 ${jsonDecode(text.substring(attachmentPrefix.length))['name']}';
  } catch (_) {
    return '📎 Dosya';
  }
}

class MessageContent extends StatelessWidget {
  final String text;
  final DateTime? sentAt;
  final List<String> photoMessages;
  final Future<MediaPreview?> Function(String)? previewLoader;
  final Future<Uint8List> Function(String)? mediaLoader;
  const MessageContent({
    super.key,
    required this.text,
    this.sentAt,
    this.photoMessages = const [],
    this.previewLoader,
    this.mediaLoader,
  });
  Future<void> _openFile(BuildContext context) async {
    try {
      final data =
          jsonDecode(text.substring(attachmentPrefix.length))
              as Map<String, dynamic>;
      final bytes = base64Decode(data['bytes'] as String);
      if (bytes.length >
          chatAttachmentLimit(data['kind'] as String? ?? 'file')) {
        throw Exception('Dosya sınırı');
      }
      if (await attachmentIsPhoto(data, bytes)) {
        if (context.mounted) {
          await openChatPhoto(
            context,
            text,
            bytes,
            photoMessages,
            mediaLoader: mediaLoader,
          );
        }
        return;
      }
      final name = (data['name'] as String).replaceAll(
        RegExp(r'[^a-zA-Z0-9._-]'),
        '_',
      );
      final folder = await getTemporaryDirectory();
      final file = File(
        '${folder.path}/neural_${DateTime.now().microsecondsSinceEpoch}_$name',
      );
      await file.writeAsBytes(bytes);
      if (attachmentViewKind(data) == 'video') {
        try {
          if (context.mounted) {
            await Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => PrivateVideoScreen(file: file)),
            );
          }
        } finally {
          if (await file.exists()) await file.delete();
        }
        return;
      }
      final result = await OpenFilex.open(
        file.path,
        type: AudioFileTypes.mimeTypes[file.path.split('.').last.toLowerCase()],
      );
      if (result.type != ResultType.done) {
        throw Exception('Bu dosyayı açabilecek bir uygulama bulunamadı.');
      }
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is FormatException
                  ? 'Ek dosyanın verisi okunamadı. Gönderen kişiden fotoğrafı yeniden göndermesini iste.'
                  : userError(
                      error,
                      fallback:
                          'Ek okunamadı. Fotoğrafı yeniden göndermeyi dene. Başka bir uygulama yüklemen gerekmiyor.',
                    ),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (text.startsWith(locationPrefix)) {
      final id = text.substring(locationPrefix.length);
      if (!RegExp(r'^[a-zA-Z0-9]{20}$').hasMatch(id)) {
        return const Text('📍 Geçersiz konum');
      }
      return LocationShareCard(key: ValueKey(id), id: id);
    }
    if (text.startsWith(mediaPrefix)) {
      try {
        final data = jsonDecode(text.substring(mediaPrefix.length)) as Map;
        if (data['once'] == true) {
          return ViewOnceContent(
            key: ValueKey(text),
            id: ChatMedia.idFrom(text),
          );
        }
        if (data['kind'] == 'audio') {
          return ChatAudioPlayer(
            id: ChatMedia.idFrom(text),
            name: data['name'] as String,
            size: data['size'] is int ? data['size'] as int : null,
          );
        }
      } catch (_) {}
      return _RemoteMedia(
        key: ValueKey(text),
        text: text,
        previewLoader: previewLoader,
        mediaLoader: mediaLoader,
        photoMessages: photoMessages,
      );
    }
    if (text.startsWith(attachmentPrefix)) {
      return _InlineAttachment(
        key: ValueKey(text),
        text: text,
        onOpen: () => _openFile(context),
      );
    }
    final reel = RegExp(
      r'https?://(?:www\.)?instagram\.com/(?:reel|reels)/[A-Za-z0-9_-]+',
      caseSensitive: false,
    ).firstMatch(text);
    if (reel != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (reel.start > 0 || reel.end < text.length)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: HighlightedText(
                '${text.substring(0, reel.start)}${text.substring(reel.end)}',
              ),
            ),
          _InstagramReelPreview(url: reel.group(0)!, sentAt: sentAt),
        ],
      );
    }
    final spans = <Widget>[];
    final matches = RegExp(
      r'https?://[^\s<>]+',
      caseSensitive: false,
    ).allMatches(text);
    var offset = 0;
    for (final match in matches) {
      if (match.start > offset) {
        spans.add(
          HighlightedText(
            text.substring(offset, match.start),
            style: const TextStyle(fontSize: 16, height: 1.4),
          ),
        );
      }
      final url = match.group(0)!;
      spans.add(
        InkWell(
          onTap: () async {
            try {
              final uri = Uri.tryParse(url);
              if (uri == null || !await openInAppBrowser(context, uri)) {
                throw const FormatException('Invalid link');
              }
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Link açılamadı.')),
                );
              }
            }
          },
          child: HighlightedText(
            url,
            style: TextStyle(
              fontSize: 16,
              color: Theme.of(context).colorScheme.primary,
              decoration: TextDecoration.underline,
            ),
          ),
        ),
      );
      offset = match.end;
    }
    if (offset < text.length) {
      spans.add(
        HighlightedText(
          text.substring(offset),
          style: const TextStyle(fontSize: 16, height: 1.4),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: spans,
    );
  }
}

/// Mesajın içine gömülü eski tip ek. Fotoğraf bir kez çözülür; her çizimde
/// yeni bayt dizisi üretilirse Flutter resmi baştan decode ediyor.
class _InlineAttachment extends StatefulWidget {
  final String text;
  final VoidCallback onOpen;
  const _InlineAttachment({
    super.key,
    required this.text,
    required this.onOpen,
  });
  @override
  State<_InlineAttachment> createState() => _InlineAttachmentState();
}

class _InlineAttachmentState extends State<_InlineAttachment> {
  // Anahtar metin olduğundan metin değişirse durum da yenilenir.
  late final Uint8List? _photo = _decode();

  Uint8List? _decode() {
    try {
      final data =
          jsonDecode(widget.text.substring(attachmentPrefix.length))
              as Map<String, dynamic>;
      if (attachmentViewKind(data) != 'photo') return null;
      final bytes = base64Decode(data['bytes'] as String);
      return bytes.length <= 409600 ? bytes : null;
    } catch (_) {
      return null; // Eski veya bozuk ek dosya düğmesiyle açılır.
    }
  }

  @override
  Widget build(BuildContext context) {
    final photo = _photo;
    if (photo == null) {
      return TextButton.icon(
        onPressed: widget.onOpen,
        icon: const Icon(Icons.attach_file),
        label: HighlightedText(messagePreview(widget.text)),
      );
    }
    return InkWell(
      onTap: widget.onOpen,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Image.memory(
          photo,
          height: 200,
          fit: BoxFit.contain,
          errorBuilder: (_, error, stack) => Text(messagePreview(widget.text)),
        ),
      ),
    );
  }
}

class _InstagramReelPreview extends StatefulWidget {
  final String url;
  final DateTime? sentAt;
  const _InstagramReelPreview({required this.url, required this.sentAt});

  @override
  State<_InstagramReelPreview> createState() => _InstagramReelPreviewState();
}

class _InstagramReelPreviewState extends State<_InstagramReelPreview> {
  Timer? _expiry;
  bool _expired = false;

  @override
  void initState() {
    super.initState();
    final expiry = widget.sentAt?.add(const Duration(days: 5));
    if (expiry == null) {
      _expired = true;
    } else {
      final remaining = expiry.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        _expired = true;
      } else {
        _expiry = Timer(remaining, () {
          if (mounted) setState(() => _expired = true);
        });
      }
    }
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_expired) {
      return InkWell(
        onTap: () async {
          final uri = Uri.tryParse(widget.url);
          if (uri != null) await openInAppBrowser(context, uri);
        },
        child: Text(
          widget.url,
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            decoration: TextDecoration.underline,
          ),
        ),
      );
    }

    return InkWell(
      onTap: () async {
        final uri = Uri.tryParse(widget.url);
        if (uri != null) await openInAppBrowser(context, uri);
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 300),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Icon(Icons.play_circle_fill, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Instagram Reel',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const Text('Uygulama içinde açmak için dokun', maxLines: 2),
                  if (widget.sentAt != null)
                    Text(
                      'Önizleme 5 gün tutulur',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RemoteMedia extends StatefulWidget {
  final String text;
  final List<String> photoMessages;
  final Future<MediaPreview?> Function(String)? previewLoader;
  final Future<Uint8List> Function(String)? mediaLoader;
  const _RemoteMedia({
    super.key,
    required this.text,
    this.photoMessages = const [],
    this.previewLoader,
    this.mediaLoader,
  });
  @override
  State<_RemoteMedia> createState() => _RemoteMediaState();
}

class _RemoteMediaState extends State<_RemoteMedia> {
  bool _busy = false;
  double _progress = 0;
  File? _videoFile;
  String? _videoScope;
  Uint8List? _photo;
  bool _expired = false;
  Timer? _expiry;
  String? _id;
  String _kind = 'file';
  String _size = '';
  bool _local = false;
  @override
  void initState() {
    super.initState();
    try {
      final data = jsonDecode(widget.text.substring(mediaPrefix.length)) as Map;
      _kind = attachmentViewKind(data);
      _size = mediaSizeLabel(data['size']);
      _id = ChatMedia.idFrom(widget.text);
      _refreshLocal();
    } catch (_) {}
  }

  // Yalnizca telefondaki kopyaya bakar; indirme dokununca baslar.
  Future<void> _refreshLocal() async {
    final id = _id;
    if (id == null) return;
    if (_kind == 'photo') {
      if (_photo == null) await _loadPreview();
    } else if (_kind == 'file') {
      final local = await ChatMedia.hasLocalCopy(id);
      if (mounted && local != _local) setState(() => _local = local);
    }
  }

  Future<void> _loadPreview() async {
    try {
      final preview = await (widget.previewLoader ?? ChatMedia.localPreview)(
        ChatMedia.idFrom(widget.text),
      );
      if (!mounted ||
          preview == null ||
          !preview.expiresAt.isAfter(DateTime.now())) {
        return;
      }
      setState(() => _photo = preview.bytes);
      final remaining = preview.expiresAt.difference(DateTime.now());
      // Suresiz eklerde zamanlayici kurulmaz.
      if (remaining > const Duration(days: 30)) return;
      _expiry = Timer(remaining, () {
        if (mounted) {
          setState(() {
            _photo = null;
            _expired = true;
          });
        }
      });
    } catch (_) {
      /* Expired or offline previews retain the open button. */
    }
  }

  @override
  void dispose() {
    _expiry?.cancel();
    final file = _videoFile;
    if (file != null) unawaited(file.delete().catchError((_) => file));
    super.dispose();
  }

  Future<void> _viewVideo(File file) async {
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => PrivateVideoScreen(
          file: file,
          onSave: () => ChatDownloads.saveOrRequest(
            context,
            ChatMedia.idFrom(widget.text),
          ),
        ),
      ),
    );
  }

  Future<void> _open() async {
    if (_busy) return;
    try {
      final data = jsonDecode(widget.text.substring(mediaPrefix.length)) as Map;
      if (attachmentViewKind(data) == 'photo' && widget.mediaLoader == null) {
        final cached = await ChatMedia.cachedDownload(
          ChatMedia.idFrom(widget.text),
        );
        if (cached != null && mounted) {
          await openChatPhoto(
            context,
            widget.text,
            cached,
            widget.photoMessages,
            mediaLoader: widget.mediaLoader,
          );
          return;
        }
      }
    } catch (_) {}
    setState(() {
      _busy = true;
      _progress = 0;
    });
    try {
      final data = jsonDecode(widget.text.substring(mediaPrefix.length)) as Map;
      if (widget.mediaLoader == null && attachmentViewKind(data) == 'video') {
        final stream = await PrivateMediaStream.open(
          ChatMedia.idFrom(widget.text),
        );
        if (!mounted) {
          await stream.close();
          return;
        }
        try {
          await Navigator.push<void>(
            context,
            MaterialPageRoute(
              builder: (_) => PrivateVideoScreen.stream(
                uri: stream.uri,
                onClose: stream.close,
                onSave: () => ChatDownloads.saveOrRequest(
                  context,
                  ChatMedia.idFrom(widget.text),
                ),
              ),
            ),
          );
        } finally {
          await stream.close();
        }
        return;
      }
      final initialScope = widget.mediaLoader == null
          ? await ChatMedia.accessScope()
          : null;
      if (_videoFile != null && await _videoFile!.exists()) {
        if (initialScope != _videoScope) {
          try {
            await _videoFile!.delete();
          } catch (_) {}
          _videoFile = null;
          throw Exception(
            'Hesap veya sohbet bağlantısı değişti. Yeniden açmayı dene.',
          );
        }
        await ChatMedia.checkAccess(ChatMedia.idFrom(widget.text));
        if (await ChatMedia.accessScope() != initialScope) {
          throw Exception('Sohbet bağlantısı değişti. Yeniden aç.');
        }
        await _viewVideo(_videoFile!);
        return;
      }
      final bytes = widget.mediaLoader != null
          ? await widget.mediaLoader!(ChatMedia.idFrom(widget.text))
          : await ChatMedia.download(
              ChatMedia.idFrom(widget.text),
              onProgress: (value) {
                if (mounted) setState(() => _progress = value);
              },
            );
      final scope = widget.mediaLoader == null
          ? await ChatMedia.accessScope()
          : null;
      if (scope != initialScope) {
        throw Exception('Sohbet bağlantısı değişti. Yeniden aç.');
      }
      if (!mounted) return;
      if (await attachmentIsPhoto(data, bytes)) {
        if (!mounted) return;
        await openChatPhoto(
          context,
          widget.text,
          bytes,
          widget.photoMessages,
          mediaLoader: widget.mediaLoader,
        );
      } else {
        final name = (data['name'] as String).replaceAll(
          RegExp(r'[^a-zA-Z0-9._-]'),
          '_',
        );
        final folder = await getTemporaryDirectory();
        final file = File(
          '${folder.path}/neural_media_${ChatMedia.idFrom(widget.text)}_$name',
        );
        await file.writeAsBytes(bytes);
        if (attachmentViewKind(data) == 'video') {
          if (!mounted) {
            await file.delete();
            return;
          }
          _videoFile = file;
          _videoScope = scope;
          await _viewVideo(file);
          return;
        }
        if ((await OpenFilex.open(
              file.path,
              type: AudioFileTypes
                  .mimeTypes[file.path.split('.').last.toLowerCase()],
            )).type !=
            ResultType.done) {
          throw Exception('Dosya açılamadı.');
        }
      }
    } catch (error) {
      if (error.toString().contains('süresi dolmuş') && mounted) {
        setState(() => _expired = true);
      }
      if (mounted) {
        showUserError(
          context,
          error,
          fallback: 'Ek açılamadı. İnternetini kontrol edip yeniden dene.',
        );
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        unawaited(_refreshLocal());
      }
    }
  }

  Widget _downloadStatus() => ValueListenableBuilder(
    valueListenable: MediaDownload.active,
    builder: (context, downloads, _) {
      final download = downloads[_id];
      if (download == null) return const SizedBox.shrink();
      return ValueListenableBuilder(
        valueListenable: download.progress,
        builder: (context, value, _) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(width: 100, child: LinearProgressIndicator(value: value)),
            const SizedBox(width: 8),
            Text('%${(value * 100).round()}'),
            IconButton(
              tooltip: 'İndirmeyi iptal et',
              onPressed: download.cancel,
              icon: const Icon(Icons.close),
            ),
          ],
        ),
      );
    },
  );

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (_busy)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Text(
            _progress >= 1
                ? 'Hazırlanıyor…'
                : 'Yükleniyor · %${(_progress * 100).round()}',
          ),
        ),
      if (_photo != null)
        InkWell(
          onTap: _busy ? null : _open,
          child: Image.memory(
            _photo!,
            width: 160,
            height: 120,
            cacheWidth: 512,
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Icon(Icons.insert_drive_file),
          ),
        )
      else if (_kind == 'photo' && !_expired)
        Semantics(
          button: true,
          label: 'Fotoğrafı indir',
          child: InkWell(
            onTap: _busy ? null : _open,
            child: Container(
              width: 160,
              height: 120,
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.image_outlined, size: 32),
                  const Icon(Icons.download),
                  if (_size.isNotEmpty) Text(_size),
                ],
              ),
            ),
          ),
        ),
      _downloadStatus(),
      if (_expired)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: Text(
            'Bu fotoğrafın süresi doldu.',
            style: TextStyle(color: Colors.grey),
          ),
        )
      else
        TextButton.icon(
          onPressed: _busy ? null : _open,
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Icon(
                  widget.text.contains('"kind":"video"')
                      ? Icons.play_circle_outline
                      : _kind == 'file' && !_local
                      ? Icons.download
                      : Icons.open_in_full,
                ),
          label: HighlightedText(
            _size.isEmpty || _kind == 'photo'
                ? messagePreview(widget.text)
                : '${messagePreview(widget.text)} · $_size',
          ),
        ),
      Text(
        widget.text.contains('"kind":"video"')
            ? '2 gün boyunca izlenebilir'
            : '2 gün boyunca görüntülenebilir',
        style: const TextStyle(fontSize: 11),
      ),
    ],
  );
}

Future<String?> editMessage(
  BuildContext context,
  String text, {
  String title = 'Mesajı düzenle',
}) => showDialog<String>(
  context: context,
  builder: (_) => _EditMessageDialog(text: text, title: title),
);

/// Yazi denetleyicisi pencereyle birlikte yasar ve pencere agactan kalkinca
/// yok edilir. Onceden sabit 300 ms sonra yok ediliyordu; pencere kapanirken
/// ayni anda sayfa gecisi olursa (yorum kutusuna PIN) hata verip gecisi
/// yarida birakabiliyordu.
class _EditMessageDialog extends StatefulWidget {
  const _EditMessageDialog({required this.text, required this.title});
  final String text, title;
  @override
  State<_EditMessageDialog> createState() => _EditMessageDialogState();
}

class _EditMessageDialogState extends State<_EditMessageDialog> {
  late final _controller = TextEditingController(text: widget.text);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      controller: _controller,
      minLines: 2,
      maxLines: 8,
      autofocus: true,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Vazgeç'),
      ),
      FilledButton(
        onPressed: () {
          if (_controller.text.trim().isNotEmpty) {
            Navigator.pop(context, _controller.text.trim());
          }
        },
        child: const Text('Kaydet'),
      ),
    ],
  );
}
