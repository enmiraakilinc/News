// Sohbet balonu ve ortak sohbet parçalarıdır.
import '../media/media_expiry_dialog.dart';
import '../media/media_expiry_scope.dart';
import 'conversation_style.dart';
import '../../core/theme/chat_theme.dart';
import 'delivery_status.dart';
import '../media/chat_media.dart';
import 'message_selection.dart';
import 'dart:async';
import 'dart:io';
import '../../core/utils/random_id.dart';
import '../../core/widgets/above_menu.dart';
import 'package:path_provider/path_provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_picker/file_picker.dart';
import '../media/message_content.dart';
import 'reaction_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import '../media/camera_capture_screen.dart';
import '../media/video_parts.dart';
import '../starred/starred_messages.dart';
import '../media/media_names_screen.dart';
import '../../core/utils/user_errors.dart';
import 'message_info.dart';
import '../media/audio_recorder_screen.dart';

class MessageBubble extends StatelessWidget {
  final String? messageId;
  final String? starMessageId;
  final int copyOrder;
  final bool mine;
  final String text;
  final DateTime? sentAt;
  final List<String> photoMessages;
  final String time;
  final String? author;
  final String? quoted;
  final String? status;
  final bool scheduled;
  final VoidCallback? onTap;
  final VoidCallback? onReply;
  final VoidCallback? onQuoteTap;
  final bool highlighted;
  /// Herkesten siler; yalnizca kendi mesajinda gosterilir.
  final VoidCallback? onDelete;

  /// Mesaji yalnizca bu hesapta gizler.
  final VoidCallback? onDeleteForMe;
  final VoidCallback? onEdit;
  final VoidCallback? onReport;
  final void Function(String)? onReact;
  final VoidCallback? onPin;
  final bool pinned;
  final Map<String, String> reactions;
  final MessageInfo? info;
  const MessageBubble({
    super.key,
    this.messageId,
    this.starMessageId,
    this.copyOrder = 0,
    required this.mine,
    required this.text,
    this.sentAt,
    this.photoMessages = const [],
    required this.time,
    this.author,
    this.quoted,
    this.status,
    this.scheduled = false,
    this.onTap,
    this.onReply,
    this.onQuoteTap,
    this.highlighted = false,
    this.info,
    this.onDelete,
    this.onDeleteForMe,
    this.onEdit,
    this.onReport,
    this.onReact,
    this.onPin,
    this.pinned = false,
    this.reactions = const {},
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = Theme.of(context).extension<BubbleStyle>();
    final colors = ConversationColors(scheme, style?.received);
    final opacity = style?.bubbleOpacity ?? 1;
    final sentFill = colors.sent.withValues(alpha: opacity);
    final radius = style?.radius ?? ThemeDetails.defaultRadius;
    final round = Radius.circular(radius);
    final tail = Radius.circular(radius < 4 ? radius : 4);
    final fontScale = style?.fontScale;
    // Cok yuvarlak koselerde yazi kenara degmesin, fark da gorunsun.
    final extra = radius > ThemeDetails.defaultRadius
        ? (radius - ThemeDetails.defaultRadius) * .6
        : 0.0;
    final foreground = scheduled
        ? scheme.onTertiaryContainer
        : mine
        ? colors.onSent
        : colors.onReceived;
    final stars = MessageStarsScope.of(context);
    final selection = MessageSelectionScope.of(context);
    final canStar = stars != null && starMessageId != null;
    final starred = canStar && stars.ids.contains(starMessageId);
    final canCopy =
        !scheduled &&
        !text.startsWith(attachmentPrefix) &&
        !text.startsWith(mediaPrefix);
    final messageKey = messageId ?? starMessageId ?? 'time_$copyOrder';
    final once = isViewOnce(text);
    final canExtend = mine && text.startsWith(mediaPrefix) && !once;
    final canChangeDownload =
        canExtend &&
        (text.contains('"kind":"photo"') || text.contains('"kind":"video"'));
    final canSelect = !scheduled && starMessageId != null && selection != null;
    final selecting = selection?.ids.isNotEmpty == true;
    final selected = selection?.ids.contains(starMessageId) == true;
    // Ek mesajlar da secilir, ama kopyalanacak yazilari yoktur.
    void toggleSelection() =>
        selection!.toggle(starMessageId!, canCopy ? text : '', copyOrder);
    final hasMenu =
        onDelete != null && mine ||
        onDeleteForMe != null ||
        onEdit != null ||
        onReact != null ||
        onPin != null ||
        !mine && onReport != null ||
        canStar ||
        canCopy ||
        canExtend ||
        info != null;
    Future<void> openMenu() async {
      final action = await showConversationActions(
        context,
        mine: mine,
        reactions: onReact != null,
        actions: [
          if (canCopy)
            const ConversationAction('copy', 'Kopyala', Icons.copy_outlined),
          if (canExtend)
            const ConversationAction(
              'expiry',
              'Erişim süresini uzat',
              Icons.more_time,
            ),
          if (canChangeDownload)
            const ConversationAction(
              'download-permission',
              'İndirme iznini değiştir',
              Icons.file_download_outlined,
            ),
          if (canStar)
            ConversationAction(
              'star',
              starred ? 'Yıldızı kaldır' : 'Yıldızla',
              starred ? Icons.star : Icons.star_border,
            ),
          if (info != null)
            const ConversationAction('info', 'Bilgi', Icons.info_outline),
          if (onPin != null)
            ConversationAction(
              'pin',
              pinned ? 'Sabitlemeyi kaldır' : 'Sabitle',
              pinned ? Icons.push_pin : Icons.push_pin_outlined,
            ),
          if (onEdit != null)
            const ConversationAction('edit', 'Düzenle', Icons.edit_outlined),
          if (onDeleteForMe != null)
            const ConversationAction(
              'delete-me',
              'Kendimden sil',
              Icons.visibility_off_outlined,
            ),
          if (!mine && onReport != null)
            const ConversationAction(
              'report',
              'Şikâyet et',
              Icons.flag_outlined,
            ),
          if (mine && onDelete != null)
            const ConversationAction(
              'delete',
              'Herkesten sil',
              Icons.delete_outline,
              destructive: true,
            ),
        ],
      );
      if (!context.mounted || action == null) return;
      if (action.startsWith('emoji:')) {
        onReact?.call(action.substring(6));
        return;
      }
      switch (action) {
        case 'expiry':
          await extendChatAttachment(context, text);
        case 'download-permission':
          await changeChatDownloadable(context, text);
        case 'info':
          await showMessageInfo(context, info!);
        case 'copy':
          await Clipboard.setData(ClipboardData(text: text));
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Mesaj kopyalandı.')),
            );
          }
        case 'star':
          stars!.toggle(starMessageId!, !starred);
        case 'reaction-edit':
          await showQuickReactionEditor(context);
        case 'pin':
          onPin?.call();
        case 'edit':
          onEdit?.call();
        case 'delete-me':
          onDeleteForMe?.call();
        case 'delete':
          onDelete?.call();
        case 'report':
          onReport?.call();
      }
    }

    // HesapMakinesi'ndeki yonler: saga kaydirma yanitlar, sola kaydirma menuyu
    // acar. Secim sirasinda kaydirma kapalidir.
    final direction = selecting
        ? DismissDirection.none
        : onReply != null && hasMenu
        ? DismissDirection.horizontal
        : onReply != null
        ? DismissDirection.startToEnd
        : hasMenu
        ? DismissDirection.endToStart
        : DismissDirection.none;
    Widget swipeIcon(Alignment alignment, IconData icon) => Align(
      alignment: alignment,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Icon(icon, color: scheme.primary),
      ),
    );
    // Ekran okuyucuda kaydirma yerine ozel eylemler.
    return Semantics(
      customSemanticsActions: {
        if (!selecting && hasMenu)
          const CustomSemanticsAction(label: 'Mesaj seçenekleri'): () =>
              unawaited(openMenu()),
        if (!selecting && onReply != null)
          const CustomSemanticsAction(label: 'Yanıtla'): onReply!,
      },
      child: Dismissible(
      key: ValueKey('swipe_$messageKey'),
      direction: direction,
      background: swipeIcon(Alignment.centerLeft, Icons.reply),
      secondaryBackground: swipeIcon(Alignment.centerRight, Icons.more_horiz),
      confirmDismiss: (swiped) async {
        if (swiped == DismissDirection.startToEnd) {
          onReply?.call();
        } else {
          unawaited(openMenu());
        }
        return false;
      },
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * .78,
          ),
          // Yatay bosluk mesaj listesinin kendi 12'lik boslugundan gelir.
          margin: const EdgeInsets.symmetric(vertical: 4),
          decoration: BoxDecoration(
            border: selected
                ? Border.all(
                    color: Theme.of(context).colorScheme.primary,
                    width: 3,
                  )
                : highlighted
                ? Border.all(color: scheme.tertiary, width: 3)
                : null,
            color: scheduled
                ? Theme.of(context).colorScheme.tertiaryContainer
                : mine
                ? sentFill
                : colors.received.withValues(alpha: opacity),
            borderRadius: BorderRadius.only(
              topLeft: round,
              topRight: round,
              bottomLeft: mine ? round : tail,
              bottomRight: mine ? tail : round,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x09000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(radius),
            onTap: selecting ? (canSelect ? toggleSelection : null) : onTap,
            // Basili tutmak mesaji secer. Secilemeyen mesajda (kilitli, arama
            // sonucu) menu acilir.
            onLongPress: canSelect
                ? toggleSelection
                : !selecting && hasMenu
                ? openMenu
                : null,
            child: IgnorePointer(
            // Secim sirasinda dokunus ek/alinti yerine secime gitsin.
            ignoring: selecting,
            child: MediaQuery(
              data: fontScale == null
                  ? MediaQuery.of(context)
                  : MediaQuery.of(context).copyWith(
                      textScaler: TextScaler.linear(
                        MediaQuery.textScalerOf(context).scale(14) /
                            14 *
                            fontScale,
                      ),
                    ),
              child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: 12 + extra,
                vertical: 8 + extra,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                // Kendi mesajinda yazi ve saat/tik saga yaslanir.
                crossAxisAlignment: mine
                    ? CrossAxisAlignment.end
                    : CrossAxisAlignment.start,
                children: [
                  if (author != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 5),
                      child: Text(
                        author!,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: foreground,
                        ),
                      ),
                    ),
                  if (quoted != null)
                    GestureDetector(
                      onTap: onQuoteTap,
                      child: Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: highlighted
                              ? scheme.tertiaryContainer
                              : foreground.withValues(alpha: .08),
                          border: Border(
                            left: BorderSide(
                              color: foreground.withValues(alpha: .6),
                              width: 3,
                            ),
                          ),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text(
                          messagePreview(quoted!),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: foreground.withValues(alpha: .85),
                          ),
                        ),
                      ),
                    ),
                  if (scheduled)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6),
                      child: Icon(Icons.lock_clock_outlined, size: 20),
                    ),
                  DefaultTextStyle.merge(
                    style: TextStyle(
                      color: foreground,
                      fontSize: 15,
                      height: 1.45,
                    ),
                    child: MessageContent(
                      text: text,
                      sentAt: sentAt,
                      photoMessages: photoMessages,
                    ),
                  ),
                  if (reactions.isNotEmpty)
                    Wrap(
                      spacing: 4,
                      children: reactions.values
                          .toSet()
                          .map(
                            (emoji) => Chip(
                              visualDensity: VisualDensity.compact,
                              backgroundColor: colors.panel,
                              labelStyle: TextStyle(
                                color: scheme.onSurface,
                                fontSize: 12,
                              ),
                              side: BorderSide(color: colors.line),
                              shape: const StadiumBorder(),
                              label: Text(
                                '$emoji ${reactions.values.where((value) => value == emoji).length}',
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  const SizedBox(height: 4),
                  if (!once)
                    MediaExpiryLabel(
                      message: text,
                      color: foreground.withValues(alpha: .75),
                    ),
                  if (pinned) const Icon(Icons.push_pin, size: 14),
                  if (starred) const Icon(Icons.star, size: 14),
                  _statusLine(
                    foreground,
                    ConversationColors.readColorOn(
                      Color.alphaBlend(sentFill, colors.background),
                      fallback: colors.onSent,
                    ),
                  ),
                ],
              ),
            ),
            ),
            ),
          ),
        ),
      ),
    ),
    );
  }

  /// Saat ve durum isareti. Durum yazilmaz: saat simgesi gonderiliyor, tek
  /// tik gonderildi, cift tik iletildi, mavi cift tik okundu.
  Widget _statusLine(Color foreground, Color readColor) {
    var rest = status;
    IconData? icon;
    String? label;
    var color = foreground.withValues(alpha: .75);
    final style = TextStyle(fontSize: 10, color: color);
    for (final (text, mark, spoken) in const [
      ('Gönderiliyor…', Icons.schedule, 'Gönderiliyor'),
      (chatReadLabel, Icons.done_all, 'Okundu'),
      ('✓✓ İletildi', Icons.done_all, 'İletildi'),
      ('✓ Gönderildi', Icons.done, 'Gönderildi'),
    ]) {
      if (status?.startsWith(text) ?? false) {
        icon = mark;
        label = spoken;
        rest = status!.substring(text.length);
        if (chatStatusIsRead(status)) color = readColor;
        break;
      }
    }
    if (icon == null) {
      return Text('$time${rest == null ? '' : '  $rest'}', style: style);
    }
    return Text.rich(
      TextSpan(
        text: '$time  ',
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Icon(icon, size: 15, color: color, semanticLabel: label),
          ),
          TextSpan(text: rest),
        ],
      ),
      style: style,
    );
  }
}

typedef ChatTextSender =
    Future<void> Function(String text, DateTime? openDate, String messageId);

class ChatComposer extends StatefulWidget {
  final Future<void> Function(String text, DateTime? openDate) onSend;
  final ChatTextSender? onSendWithId;
  final String? replyPreview;
  final VoidCallback? onCancelReply;
  final Future<void> Function()? onShareLocation;
  final String? chatId;
  final String? coupleId;
  final Future<void> Function(bool typing)? onTyping;
  final Future<XFile?> Function(bool video, bool gallery)? pickMedia;
  final Future<List<XFile>> Function(bool video)? pickGallery;
  const ChatComposer({
    super.key,
    required this.onSend,
    this.onSendWithId,
    this.replyPreview,
    this.onCancelReply,
    this.onShareLocation,
    this.chatId,
    this.coupleId,
    this.onTyping,
    this.pickMedia,
    this.pickGallery,
  });
  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _TextDelivery {
  final String text;
  final DateTime? scheduled;
  final String messageId;
  final ChatTextSender send;
  bool retrying = false;
  _TextDelivery(this.text, this.scheduled, this.messageId, this.send);
}

class _ChatComposerState extends State<ChatComposer>
    with WidgetsBindingObserver {
  final _text = TextEditingController();
  final _focus = FocusNode();
  Timer? _typingDebounce;
  Timer? _typingRefresh;
  bool _typing = false;
  DateTime? _scheduled;
  bool _sending = false;

  /// Fotograf/video "indirilebilir" mi gonderilsin (karsi taraf her seferinde
  /// izin ister) yoksa "indirilemez" mi (yalnizca izlenir).
  bool _downloadable = true;
  String? _mediaStatus;
  final List<_TextDelivery> _failedTexts = [];
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopTyping();
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _stopTyping();
  }

  void _onTextChanged(String value) {
    if (widget.onTyping == null || widget.chatId == null) return;
    if (value.trim().isEmpty) {
      _stopTyping();
      return;
    }
    if (_typing) return;
    _typingDebounce?.cancel();
    _typingDebounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted || _text.text.trim().isEmpty) return;
      _typing = true;
      unawaited(_writeTyping(true));
      // Karsi taraf "yaziyor"u 8 sn gecerli sayar; 5 sn'de bir tazelemek yeterli
      // (3 sn'ye gore %40 daha az yazma).
      _typingRefresh = Timer.periodic(const Duration(seconds: 5), (_) {
        unawaited(_writeTyping(true));
      });
    });
  }

  void _stopTyping() {
    _typingDebounce?.cancel();
    _typingRefresh?.cancel();
    if (!_typing) return;
    _typing = false;
    unawaited(_writeTyping(false));
  }

  Future<void> _writeTyping(bool typing) async {
    try {
      await widget.onTyping?.call(typing);
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'chat typing indicator',
        ),
      );
    }
  }

  Future<void> _attach() async {
    if (!_validMediaDate()) return;
    try {
      final file = await Navigator.of(context).push<PlatformFile>(
        MaterialPageRoute(builder: (_) => const AttachmentPickerScreen()),
      );
      if (file == null || !mounted) return;
      final kind = attachmentViewKind({'name': file.name, 'kind': 'file'});
      if (kind == 'video' || kind == 'photo') {
        File? temporary;
        try {
          final path = file.path;
          if (path == null) {
            final folder = await getTemporaryDirectory();
            temporary = File(
              '${folder.path}/neural_media_input_${DateTime.now().microsecondsSinceEpoch}.mp4',
            );
            await file.readAsByteStream().cast<List<int>>().pipe(
              temporary.openWrite(),
            );
          }
          if (mounted) {
            await _capture(
              kind == 'video',
              selectedFile: XFile(path ?? temporary!.path, name: file.name),
            );
          }
        } finally {
          if (temporary != null && await temporary.exists()) {
            await temporary.delete();
          }
        }
        return;
      }
      final size = await file.length();
      if (!mounted) return;
      if (size == null || size > maxChatFileBytes) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('En fazla 100 MB dosya gönderebilirsin.'),
          ),
        );
        return;
      }
      setState(() => _sending = true);
      final bytes = await file.readAsBytes();
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Dosyayı gönder?'),
          content: Text(file.name),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Gönder'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      setState(() => _mediaStatus = 'Dosya gönderiliyor…');
      await widget.onSend(
        await ChatMedia.upload(
          bytes,
          file.name,
          'file',
          chatId: widget.chatId,
          coupleId: widget.coupleId,
          onProgress: (value) {
            if (mounted) {
              setState(
                () => _mediaStatus =
                    'Dosya gönderiliyor… %${(value * 100).round()}',
              );
            }
          },
        ),
        _scheduled,
      );
      if (mounted) {
        setState(() => _scheduled = null);
        widget.onCancelReply?.call();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              userError(error, fallback: 'Dosya gönderilemedi. Yeniden dene.'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
          _mediaStatus = null;
        });
      }
    }
  }

  Future<void> _capture(
    bool video, {
    bool gallery = false,
    XFile? selectedFile,
  }) async {
    if (_sending) return;
    if (!_validMediaDate(video: video)) return;
    setState(() => _sending = true);
    List<XFile> parts = [];
    String? originalPath;
    var sentParts = 0;
    final navigator = Navigator.of(context);
    try {
      final picker = ImagePicker();
      final file =
          selectedFile ??
          (widget.pickMedia != null
              ? await widget.pickMedia!(video, gallery)
              : !gallery
              ? await navigator.push<XFile>(
                  MaterialPageRoute(
                    builder: (_) => CameraCaptureScreen(video: video),
                  ),
                )
              : video
              ? await picker.pickVideo(source: ImageSource.gallery)
              : await picker.pickImage(
                  source: ImageSource.gallery,
                  requestFullMetadata: false,
                ));
      if (file == null || !mounted) return;
      originalPath = file.path;
      if (!video && await file.length() > maxChatMediaBytes) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Fotoğraf en fazla 100 MB olabilir.')),
        );
        return;
      }
      final bytes = video ? null : await file.readAsBytes();
      if (!mounted) return;
      final send = widget.onSend;
      final scheduled = _scheduled;
      final chatId = widget.chatId;
      final coupleId = widget.coupleId;
      if (mounted && video) {
        setState(() => _mediaStatus = 'Video hazırlanıyor…');
      }
      parts = video ? await VideoParts.prepareForSend(file) : [file];
      if (!mounted) return;
      final downloadable = ValueNotifier(_downloadable);
      final viewOnce = ValueNotifier(false);
      final names = await navigator.push<List<String>>(
        MaterialPageRoute(
          builder: (_) => MediaNamesScreen(
            files: [for (final part in parts) part.path],
            video: video,
            downloadable: downloadable,
            viewOnce: !video && chatId != null ? viewOnce : null,
            names: parts.length == 1
                ? [datedMediaName(video: video)]
                : List.generate(
                    parts.length,
                    (i) => '${datedMediaName(video: video)} · Part ${i + 1}',
                  ),
            photo: bytes,
          ),
        ),
      );
      final choice = downloadable.value;
      final once = viewOnce.value;
      downloadable.dispose();
      viewOnce.dispose();
      if (names == null) return;
      // Onizlemede yapilan secim bu sohbette sonraki gonderimler icin de kalir.
      if (mounted) setState(() => _downloadable = choice);
      for (var i = 0; i < parts.length; i++) {
        if (mounted) {
          setState(
            () => _mediaStatus = parts.length == 1
                ? 'Gönderiliyor…'
                : '${i + 1}/${parts.length} video parçası gönderiliyor…',
          );
        }
        final name = names[i];
        final content = await ChatMedia.upload(
          bytes ?? await parts[i].readAsBytes(),
          name,
          video ? 'video' : 'photo',
          chatId: chatId,
          coupleId: coupleId,
          instantCapture: !gallery && !video,
          downloadable: choice,
          viewOnce: once,
          onProgress: (value) {
            if (!mounted) return;
            final percent = (value * 100).round();
            setState(
              () => _mediaStatus = parts.length == 1
                  ? 'Gönderiliyor… %$percent'
                  : '${i + 1}/${parts.length} video parçası gönderiliyor… %$percent',
            );
          },
        );
        await send(content, scheduled);
        sentParts++;
        // Uygulama kamerasinin gecici dosyasi gonderenin telefonunda kalmasin.
        if (once && !gallery && selectedFile == null && widget.pickMedia == null) {
          try {
            await File(file.path).delete();
          } catch (_) {}
        }
      }
      if (mounted) {
        setState(() => _scheduled = null);
        widget.onCancelReply?.call();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              sentParts > 0
                  ? '$sentParts parça gönderildi, kalanlar gönderilemedi. Gönderilen parçalar sohbette duruyor.'
                  : userError(
                      error,
                      fallback:
                          'Kayıt hazırlanamadı veya gönderilemedi. Yeniden dene.',
                    ),
            ),
          ),
        );
      }
    } finally {
      if (originalPath != null) await VideoParts.cleanup(parts, originalPath);
      if (mounted) {
        setState(() {
          _sending = false;
          _mediaStatus = null;
        });
      }
    }
  }

  void _hideComposerKeyboard() {
    _focus.unfocus();
    _focus.canRequestFocus = false;
  }

  Future<void> _galleryBatch(bool video) async {
    if (_sending || !_validMediaDate(video: video)) return;
    setState(() => _sending = true);
    final prepared = <XFile>[];
    final originals = <String>{};
    var sent = 0;
    try {
      final List<XFile> files;
      if (widget.pickGallery != null) {
        files = await widget.pickGallery!(video);
      } else if (video) {
        final result = await FilePicker.pickFiles(type: FileType.video);
        files = result
            .where((file) => file.path != null)
            .map((file) => XFile(file.path!, name: file.name))
            .toList();
      } else {
        files = await ImagePicker().pickMultiImage(requestFullMetadata: false);
      }
      if (files.isEmpty || !mounted) return;
      final names = <String>[];
      for (final file in files) {
        originals.add(file.path);
        if (!video && await file.length() > maxChatMediaBytes) {
          throw Exception('Her fotoğraf en fazla 100 MB olabilir.');
        }
        if (video && mounted) {
          setState(() => _mediaStatus = 'Video hazırlanıyor…');
        }
        final parts = video ? await VideoParts.prepareForSend(file) : [file];
        prepared.addAll(parts);
        final base = files.length == 1
            ? datedMediaName(video: video)
            : '${datedMediaName(video: video)}_${files.indexOf(file) + 1}';
        names.addAll(
          parts.length == 1
              ? [base]
              : List.generate(parts.length, (i) => '$base · Part ${i + 1}'),
        );
      }
      if (!mounted) return;
      final downloadable = ValueNotifier(_downloadable);
      final viewOnce = ValueNotifier(false);
      final edited = await Navigator.push<List<String>>(
        context,
        MaterialPageRoute(
          builder: (_) => MediaNamesScreen(
            names: names,
            splitVideo: false,
            files: [for (final part in prepared) part.path],
            video: video,
            downloadable: downloadable,
            viewOnce: !video && widget.chatId != null ? viewOnce : null,
          ),
        ),
      );
      final choice = downloadable.value;
      final once = viewOnce.value;
      downloadable.dispose();
      viewOnce.dispose();
      if (edited == null || !mounted) return;
      setState(() => _downloadable = choice);
      for (var i = 0; i < prepared.length; i++) {
        if (!mounted) return;
        setState(
          () => _mediaStatus = '${i + 1}/${prepared.length} gönderiliyor…',
        );
        final content = await ChatMedia.upload(
          await prepared[i].readAsBytes(),
          edited[i],
          video ? 'video' : 'photo',
          chatId: widget.chatId,
          coupleId: widget.coupleId,
          downloadable: choice,
          viewOnce: once,
        );
        await widget.onSend(content, _scheduled);
        sent++;
      }
      if (mounted) setState(() => _scheduled = null);
      widget.onCancelReply?.call();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              sent > 0
                  ? '$sent ek gönderildi; kalanlar gönderilemedi. Gönderilenler sohbette duruyor.'
                  : userError(error),
            ),
          ),
        );
      }
    } finally {
      for (final part in prepared) {
        if (!originals.contains(part.path)) {
          try {
            await File(part.path).delete();
          } catch (_) {}
        }
      }
      if (mounted) {
        setState(() {
          _sending = false;
          _mediaStatus = null;
        });
      }
    }
  }

  Future<void> _selectMedia(String kind) async {
    _hideComposerKeyboard();
    try {
      if((kind == 'galleryPhoto' || kind == 'galleryVideo') &&
          widget.pickMedia == null) {
        await _galleryBatch(kind == 'galleryVideo');
      } else {
        await _capture(
          kind == 'video' || kind == 'galleryVideo',
          gallery: kind == 'galleryPhoto' || kind == 'galleryVideo',
        );
      }
    } finally {
      if (mounted) _focus.canRequestFocus = true;
    }
  }

  Future<void> _voiceMessage() async {
    if (_sending || !_validMediaDate()) return;
    setState(() => _sending = true);
    final send = widget.onSend;
    final scheduled = _scheduled;
    final chatId = widget.chatId;
    final coupleId = widget.coupleId;
    try {
      final sent = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => AudioRecorderScreen(
            sendMessage: (path, title) async {
              final content = await ChatMedia.upload(
                await File(path).readAsBytes(),
                title,
                'audio',
                chatId: chatId,
                coupleId: coupleId,
              );
              await send(content, scheduled);
            },
          ),
        ),
      );
      if (sent == true && mounted) {
        setState(() => _scheduled = null);
        widget.onCancelReply?.call();
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _schedule() async {
    if (widget.coupleId == null) return;
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _scheduled ?? now,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(2100),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(_scheduled ?? now),
    );
    if (time == null || !mounted) return;
    final selected = DateTime(
      day.year,
      day.month,
      day.day,
      time.hour,
      time.minute,
    );
    if (!selected.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'İleri bir tarih ve saat seç. Şimdi göndermek için zamanlamayı kaldır.',
          ),
        ),
      );
      return;
    }
    setState(() => _scheduled = selected);
  }

  bool _validMediaDate({bool video = false}) {
    if (_scheduled != null &&
        !_scheduled!.isBefore(
          DateTime.now().add(chatAttachmentLifetime(video ? 'video' : 'file')),
        )) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Bu ek yüklemeden 2 gün sonra silinir. Daha yakın bir gönderim zamanı seç.',
          ),
        ),
      );
      return false;
    }
    return true;
  }

  Future<void> _shareLocation() async {
    if (_sending || widget.onShareLocation == null) return;
    setState(() => _sending = true);
    try {
      await widget.onShareLocation!();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Konum paylaşılamadı. Tekrar dene.')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (text.isEmpty || _sending) return;
    _stopTyping();
    if (_scheduled != null && !_scheduled!.isAfter(DateTime.now())) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Seçtiğin zaman geçti. Zamanlamayı kaldır veya yeni bir zaman seç.',
          ),
        ),
      );
      return;
    }
    final messageId = randomHex(16);
    final legacySend = widget.onSend;
    final sendWithId = widget.onSendWithId;
    final ChatTextSender send =
        sendWithId ?? (text, date, _) => legacySend(text, date);
    final delivery = _TextDelivery(text, _scheduled, messageId, send);
    _text.clear();
    if (_scheduled != null) setState(() => _scheduled = null);
    // Yanit yoksa ust ekran bosuna yeniden kurulmaz (gonderirken takilma).
    if (widget.replyPreview != null) widget.onCancelReply?.call();
    await _deliverText(delivery);
  }

  Future<void> _deliverText(_TextDelivery delivery) async {
    if (delivery.retrying) return;
    setState(() => delivery.retrying = true);
    try {
      await delivery.send(
        delivery.text,
        delivery.scheduled,
        delivery.messageId,
      );
      if (!mounted) return;
      // Tek yeniden kurulum: basarili gonderimde liste ve durum birlikte guncellenir.
      setState(() {
        _failedTexts.remove(delivery);
        delivery.retrying = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          if (!_failedTexts.contains(delivery)) _failedTexts.add(delivery);
          delivery.retrying = false;
        });
      }
    } finally {
      delivery.retrying = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Klavye animasyonunda her karede yalnizca _KeyboardInset yeniden kurulur;
    // yazma kutusunun geri kalani ayni kalir (takilma hissini azaltir).
    final style = Theme.of(context).extension<BubbleStyle>();
    final button = style?.button;
    return _KeyboardInset(
      // Gecisli zeminde yazi kutusu seridi alt renkle devam eder.
      color: style?.gradient?.last ?? Theme.of(context).colorScheme.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_mediaStatus != null) Text(_mediaStatus!),
            if (!_downloadable)
              Text(
                'Fotoğraf ve videolar indirilemez gönderiliyor',
                style: Theme.of(context).textTheme.labelSmall,
              ),
            if (_failedTexts.isNotEmpty)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 100),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final delivery in _failedTexts)
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.error_outline),
                        title: const Text('Gönderilemedi'),
                        subtitle: Text(
                          messagePreview(delivery.text),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: TextButton(
                          onPressed: delivery.retrying
                              ? null
                              : () => _deliverText(delivery),
                          child: Text(
                            delivery.retrying ? 'Bekleniyor…' : 'Tekrar gönder',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            if (widget.replyPreview != null)
              Row(
                children: [
                  const Icon(Icons.reply, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      messagePreview(widget.replyPreview!),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    onPressed: widget.onCancelReply,
                    icon: const Icon(Icons.close),
                    tooltip: 'Yanıtı kaldır',
                  ),
                ],
              ),
            if (widget.coupleId != null && _scheduled != null)
              Row(
                children: [
                  const Icon(Icons.schedule, size: 16),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Açılış: ${_scheduled!.day}.${_scheduled!.month}.${_scheduled!.year} ${_scheduled!.hour.toString().padLeft(2, '0')}:${_scheduled!.minute.toString().padLeft(2, '0')}',
                    ),
                  ),
                  IconButton(
                    onPressed: _sending
                        ? null
                        : () => setState(() => _scheduled = null),
                    icon: const Icon(Icons.close),
                    tooltip: 'Şimdi gönder',
                  ),
                ],
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                AboveMenuButton<String>(
                  onOpened: _hideComposerKeyboard,
                  onCanceled: () => _focus.canRequestFocus = true,
                  enabled: !_sending,
                  tooltip: 'Ekle',
                  icon: const Icon(Icons.add),
                  onSelected: (value) {
                    _focus.canRequestFocus = true;
                    switch (value) {
                      case 'file':
                        _attach();
                      case 'voice':
                        _voiceMessage();
                      case 'location':
                        _shareLocation();
                      default:
                        _schedule();
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'file',
                      child: ConversationMenuLabel(
                        icon: Icons.attach_file,
                        label: 'Dosya gönder',
                      ),
                    ),
                    if (widget.onShareLocation != null)
                      const PopupMenuItem(
                        value: 'location',
                        child: ConversationMenuLabel(
                          icon: Icons.location_on_outlined,
                          label: 'Konum paylaş',
                        ),
                      ),
                    const PopupMenuItem(
                      value: 'voice',
                      child: ConversationMenuLabel(
                        icon: Icons.mic_none_rounded,
                        label: 'Sesli mesaj kaydet',
                      ),
                    ),
                    if(widget.coupleId != null)
                      const PopupMenuItem(
                        value: 'later',
                        child: ConversationMenuLabel(
                          icon: Icons.schedule_outlined,
                          label: 'Geleceğe gönder',
                        ),
                      ),
                  ],
                ),
                Expanded(
                  child: _KeyboardOpenBuilder(
                    builder: (context, keyboardOpen) => TextField(
                      focusNode: _focus,
                      controller: _text,
                      onChanged: _onTextChanged,
                      minLines: 1,
                      maxLines: keyboardOpen ? 3 : 5,
                      textCapitalization: TextCapitalization.sentences,
                      style: const TextStyle(fontSize: 15),
                      decoration: InputDecoration(
                        hintText: 'Mesajını yaz…',
                        hintMaxLines: 1,
                        hintStyle: const TextStyle(fontSize: 14),
                        isDense: true,
                        filled: true,
                        fillColor:
                            style?.bar ??
                            Theme.of(
                              context,
                            ).colorScheme.surfaceContainerLowest,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                ),
                AboveMenuButton<String>(
                  onOpened: _hideComposerKeyboard,
                  onCanceled: () => _focus.canRequestFocus = true,
                  enabled: !_sending,
                  tooltip: 'Fotoğraf veya video',
                  icon: const Icon(Icons.camera_alt_outlined),
                  onSelected: _selectMedia,
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'photo',
                      child: ConversationMenuLabel(
                        icon: Icons.photo_camera_outlined,
                        label: 'Fotoğraf çek',
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'video',
                      child: ConversationMenuLabel(
                        icon: Icons.videocam_outlined,
                        label: 'Video çek',
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'galleryPhoto',
                      child: ConversationMenuLabel(
                        icon: Icons.photo_library_outlined,
                        label: 'Galeriden fotoğraf seç',
                      ),
                    ),
                    const PopupMenuItem(
                      value: 'galleryVideo',
                      child: ConversationMenuLabel(
                        icon: Icons.video_library_outlined,
                        label: 'Galeriden video seç',
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 2),
                ConversationPressFeedback(
                  child: IconButton.filled(
                    onPressed: _sending ? null : _send,
                    tooltip: 'Gönder',
                    style: IconButton.styleFrom(
                      backgroundColor:
                          button ??
                          Theme.of(context).colorScheme.primaryContainer,
                      // Ok, sohbet yazilariyla ayni renkte (koyu temada
                      // beyaz, acik temada siyah).
                      foregroundColor: button == null
                          ? Theme.of(context).colorScheme.onSurface
                          : onButtonColor(button),
                    ),
                    icon: _sending
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class AttachmentPickerScreen extends StatefulWidget {
  const AttachmentPickerScreen({super.key});
  @override
  State<AttachmentPickerScreen> createState() => _AttachmentPickerScreenState();
}

class _AttachmentPickerScreenState extends State<AttachmentPickerScreen> {
  bool _picking = false;
  Future<void> _choose() async {
    setState(() => _picking = true);
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Dosya seç — vazgeçmek için geri dön',
      );
      if (mounted && file != null) Navigator.pop(context, file);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Dosya seçici açılamadı. Yeniden dene.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Dosya gönder'),
      leading: IconButton(
        tooltip: 'Geri dön',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => Navigator.pop(context),
      ),
    ),
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton.icon(
            onPressed: _picking ? null : _choose,
            icon: const Icon(Icons.folder_open),
            label: const Text('Dosya seç'),
          ),
          const SizedBox(height: 16),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24),
            child: Text(
              'Her ek en fazla 100 MB; uzun videolar parçalara bölünerek gider. Ekler varsayılan olarak 2 gün durur ve süre uzatılabilir.',
              textAlign: TextAlign.center,
            ),
          ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Vazgeç ve geri dön'),
          ),
        ],
      ),
    ),
  );
}

/// Klavye yuksekligi kadar bosluk birakir. Klavye animasyonunda yalnizca bu
/// widget her karede yeniden kurulur; [child] ayni nesne kaldigi icin Flutter
/// onu yeniden kurmaz. Klavyenin acik/kapali durumu yalnizca degistiginde
/// [_KeyboardOpenBuilder] ile alt widget'lara iletilir.
class _KeyboardInset extends StatelessWidget {
  final Color color;
  final Widget child;
  const _KeyboardInset({required this.color, required this.child});

  @override
  Widget build(BuildContext context) {
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: ColoredBox(
        color: color,
        child: SafeArea(
          top: false,
          bottom: keyboard == 0,
          child: _KeyboardOpen(open: keyboard > 0, child: child),
        ),
      ),
    );
  }
}

class _KeyboardOpen extends InheritedWidget {
  final bool open;
  const _KeyboardOpen({required this.open, required super.child});
  @override
  bool updateShouldNotify(_KeyboardOpen oldWidget) => oldWidget.open != open;
}

class _KeyboardOpenBuilder extends StatelessWidget {
  final Widget Function(BuildContext context, bool keyboardOpen) builder;
  const _KeyboardOpenBuilder({required this.builder});
  @override
  Widget build(BuildContext context) => builder(
    context,
    context.dependOnInheritedWidgetOfExactType<_KeyboardOpen>()?.open ?? false,
  );
}
