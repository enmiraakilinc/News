// ignore_for_file: curly_braces_in_flow_control_structures

import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../security/secure_screen.dart';
import 'pdf_viewer_screen.dart';
import '../utils/user_errors.dart';

Future<bool> openInAppBrowser(BuildContext context, Uri uri) async {
  if ((uri.scheme != 'https' && uri.scheme != 'http') || uri.host.isEmpty) {
    return false;
  }
  await Navigator.of(context).push<void>(
    MaterialPageRoute<void>(builder: (_) => InAppBrowserPage(uri: uri)),
  );
  return true;
}

String _platformName(Uri uri) {
  final host = uri.host.toLowerCase().replaceFirst(RegExp(r'^www\.'), '');
  if (host == 'instagram.com' || host.endsWith('.instagram.com'))
    return 'Instagram';
  if (host == 'music.youtube.com') return 'YouTube Music';
  if (host == 'youtube.com' ||
      host.endsWith('.youtube.com') ||
      host == 'youtu.be')
    return 'YouTube';
  if (host == 'google.com' || host.endsWith('.google.com')) return 'Google';
  return host;
}

class InAppBrowserPage extends StatefulWidget {
  final Uri uri;
  const InAppBrowserPage({super.key, required this.uri});

  @override
  State<InAppBrowserPage> createState() => _InAppBrowserPageState();
}

class _InAppBrowserPageState extends State<InAppBrowserPage>
    with WidgetsBindingObserver {
  late final WebViewController _controller;
  late final TextEditingController _address;
  Uri _current = Uri();
  bool _canBack = false, _canForward = false, _busy = false;
  String? _error;
  bool _installingDownloadListener = false;
  final Set<String> _activeDownloads = <String>{};
  static const _browserFilesChannel = MethodChannel('app/browser_files');
  static const _downloadExtensions = <String>{
    'apk',
    'aab',
    'xapk',
    'apks',
    'dex',
    'so',
    'jar',
    'war',
    'exe',
    'msi',
    'msix',
    'cab',
    'deb',
    'rpm',
    'pkg',
    'snap',
    'appimage',
    'run',
    'bin',
    'tgz',
    'bz2',
    'tbz2',
    'xz',
    'txz',
    'zst',
    'img',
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
    'jsonl',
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
    'markdown',
    'tsv',
    'rtf',
    'scss',
    'svg',
    'ico',
    'mkv',
    'avi',
    'flac',
    'aac',
    'pdf',
    'zip',
    'rar',
    '7z',
    'tar',
    'gz',
    'doc',
    'docx',
    'xls',
    'xlsx',
    'ppt',
    'pptx',
    'csv',
    'txt',
    'mp3',
    'm4a',
    'wav',
    'ogg',
    'mp4',
    'm4v',
    'webm',
    '3gp',
    'mov',
    'png',
    'jpg',
    'jpeg',
    'webp',
    'gif',
    'bmp',
    'json',
    'xml',
    'epub',
    'iso',
    'dmg',
  };

  static const _mimeExtensions = <String, String>{
    'application/vnd.android.package-archive': 'apk',
    'application/octet-stream': 'bin',
    'application/java-archive': 'jar',
    'application/pdf': 'pdf',
    'application/zip': 'zip',
    'application/x-7z-compressed': '7z',
    'application/x-rar-compressed': 'rar',
    'application/gzip': 'gz',
    'application/x-tar': 'tar',
    'application/json': 'json',
    'application/x-ndjson': 'jsonl',
    'application/xml': 'xml',
    'text/xml': 'xml',
    'text/html': 'html',
    'text/css': 'css',
    'text/csv': 'csv',
    'text/markdown': 'md',
    'text/plain': 'txt',
    'text/x-python': 'py',
    'text/javascript': 'js',
    'application/javascript': 'js',
    'application/typescript': 'ts',
    'application/x-yaml': 'yaml',
    'text/yaml': 'yaml',
    'application/toml': 'toml',
    'image/png': 'png',
    'image/jpeg': 'jpg',
    'image/webp': 'webp',
    'image/gif': 'gif',
    'image/svg+xml': 'svg',
    'audio/mpeg': 'mp3',
    'audio/wav': 'wav',
    'audio/ogg': 'ogg',
    'audio/mp4': 'm4a',
    'video/mp4': 'mp4',
    'video/webm': 'webm',
    'video/x-matroska': 'mkv',
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _current = widget.uri;
    _address = TextEditingController(text: widget.uri.toString());
    SecureScreen.enable();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(ThemeData.light().scaffoldBackgroundColor)
      ..addJavaScriptChannel(
        'NeuralDownload',
        onMessageReceived: _downloadMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (request) async {
            final uri = Uri.tryParse(request.url);
            if (uri == null) return NavigationDecision.prevent;
            // Web paneldeki "Uygulamaya gec": zaten uygulamanin icindeyiz;
            // tarayici kapanir ve uygulamaya donulur. Eskiden intent:// adresi
            // yedek sayfaya yonleniyor ve "Uygulama acilamadi" yaziyordu.
            if (request.isMainFrame && isOwnAppLink(uri)) {
              if (mounted) unawaited(Navigator.of(context).maybePop());
              return NavigationDecision.prevent;
            }
            // Telefon, e-posta, harita ve uygulama baglantilari sessizce
            // engelleniyordu; yalnizca kullanici dokununca telefonda acilir.
            if (const {
                  'tel',
                  'mailto',
                  'sms',
                  'geo',
                  'market',
                  'intent',
                }.contains(uri.scheme) &&
                request.isMainFrame) {
              unawaited(_openExternal(uri));
              return NavigationDecision.prevent;
            }
            if (uri.host.isEmpty ||
                (uri.scheme != 'https' && uri.scheme != 'http')) {
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onPageStarted: (url) {
            SecureScreen.enable();
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            if (Platform.isAndroid) unawaited(_installNativeDownloadListener());
            final uri = Uri.tryParse(url);
            if (uri != null && mounted) {
              setState(() {
                _current = uri;
                _address.text = uri.toString();
                _busy = true;
                _error = null;
              });
            }
          },
          onPageFinished: (url) async {
            SecureScreen.enable();
            if (Platform.isAndroid) unawaited(_installNativeDownloadListener());
            await _installPageGuards();
            await _refreshNav();
            if (mounted) setState(() => _busy = false);
          },
          onUrlChange: (change) {
            final uri = Uri.tryParse(change.url ?? '');
            if (uri != null && mounted)
              setState(() {
                _current = uri;
                _address.text = uri.toString();
              });
            SecureScreen.enable();
            // Tek sayfa uygulamalarda gecmis sayfa yuklenmeden degisir.
            unawaited(_refreshNav());
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && mounted) {
              setState(() {
                _error =
                    'Sayfa yüklenemedi. İnternetini veya telefon VPN bağlantını kontrol edip yeniden dene.';
                _busy = false;
              });
            }
          },
        ),
      );
    if (Platform.isAndroid) {
      _browserFilesChannel.setMethodCallHandler(_onNativeBrowserCall);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_prepareAndLoadInitialPage());
      });
    } else {
      unawaited(_controller.loadRequest(widget.uri));
    }
  }

  Future<void> _openExternal(Uri uri) async {
    final target = uri;
    if (uri.scheme == 'intent') {
      // Once hedef uygulama denenir (scheme=... ile asil adres); olmazsa yedek sayfa.
      final direct = intentTarget(uri);
      if (direct != null) {
        try {
          if (await launchUrl(direct, mode: LaunchMode.externalApplication)) {
            return;
          }
        } catch (_) {}
      }
      // intent://...#Intent;...;S.browser_fallback_url=...;end
      final fallback = RegExp(
        r'S\.browser_fallback_url=([^;]+)',
      ).firstMatch(uri.toString())?.group(1);
      final web = fallback == null
          ? null
          : Uri.tryParse(Uri.decodeComponent(fallback));
      if (web != null && (web.scheme == 'https' || web.scheme == 'http')) {
        await _controller.loadRequest(web);
        return;
      }
    }
    try {
      if (await launchUrl(target, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Bu bağlantıyı açacak uygulama yok.')),
      );
    }
  }

  Future<void> _prepareAndLoadInitialPage() async {
    if (!mounted) return;
    await _controller.loadRequest(widget.uri);
    unawaited(_installNativeDownloadListener());
  }

  Future<void> _installNativeDownloadListener([int attempt = 0]) async {
    if (!Platform.isAndroid || !mounted || _installingDownloadListener) return;
    _installingDownloadListener = true;
    try {
      for (var retry = attempt; retry < 12 && mounted; retry++) {
        try {
          final installed = await _browserFilesChannel.invokeMethod<bool>(
            'installDownloadListener',
          );
          if (installed == true) return;
        } catch (_) {}
        await Future<void>.delayed(const Duration(milliseconds: 250));
      }
    } finally {
      _installingDownloadListener = false;
    }
  }

  /// İndirilen dosyayı açar: PDF uygulama içinde gösterilir, APK Android
  /// Paket Yükleyici ile, diğerleri "başka uygulamayla aç / paylaş" ile.
  Future<void> _openDownloaded(File file) async {
    if (file.path.toLowerCase().endsWith('.pdf')) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => PdfViewerScreen(file: file)),
      );
      await SecureScreen.enable();
      return;
    }
    final apk = file.path.toLowerCase().endsWith('.apk');
    try {
      await _browserFilesChannel.invokeMethod<void>(
        apk ? 'installApk' : 'share',
        {'path': file.path},
      );
    } on PlatformException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error.message ??
                (apk
                    ? 'Android Paket Yükleyici açılamadı.'
                    : 'Dosya açılamadı.'),
          ),
          showCloseIcon: true,
        ),
      );
    }
  }

  Future<void> _onNativeBrowserCall(MethodCall call) async {
    if (call.method != 'onDownloadStart' || call.arguments is! Map) return;
    final data = Map<Object?, Object?>.from(call.arguments as Map);
    final uri = Uri.tryParse(data['url']?.toString() ?? '');
    if (uri == null || !{'http', 'https'}.contains(uri.scheme)) return;
    await _downloadUri(
      uri,
      suggestedName:
          _filenameFromDisposition(data['contentDisposition']?.toString()) ??
          '',
      referer: _current.toString(),
      cookie: data['cookie']?.toString(),
      userAgent: data['userAgent']?.toString(),
      fallbackMime: data['mimeType']?.toString(),
    );
  }

  Future<void> _installPageGuards() async {
    final extensions = _downloadExtensions.join('|');
    final script =
        r'''(() => {
      const fileLink = u => { try { return new RegExp('\\.(__EXTENSIONS__)(?:[?#]|$)', 'i').test(new URL(u, location.href).pathname); } catch (_) { return false; } };
      const notifyFile = (url, name) => window.NeuralDownload.postMessage(JSON.stringify({url:new URL(url, location.href).href,name:name || '',referer:location.href,cookie:document.cookie,userAgent:navigator.userAgent}));
      document.addEventListener('click', e => { if (!e.isTrusted) return; const a = e.target && e.target.closest ? e.target.closest('a') : null; if (!a) return; const url = a.href || ''; if (a.hasAttribute('download') || fileLink(url)) { e.preventDefault(); notifyFile(url, a.download || ''); } }, true);
    })();'''
            .replaceAll('__EXTENSIONS__', extensions);
    try {
      await _controller.runJavaScript(script);
    } catch (_) {}
  }

  Future<void> _downloadMessage(JavaScriptMessage message) async {
    try {
      final data = jsonDecode(message.message);
      if (data is! Map || data['url'] is! String) return;
      final uri = Uri.tryParse(data['url'] as String);
      if (uri == null || uri.scheme != 'https' && uri.scheme != 'http') return;
      if (uri.host.toLowerCase().endsWith('instagram.com') &&
          RegExp(r'/reels?/').hasMatch(uri.path))
        return;
      await _downloadUri(
        uri,
        suggestedName: data['name'] is String ? data['name'] as String : '',
        referer: data['referer'] is String ? data['referer'] as String : null,
        cookie: data['cookie'] is String ? data['cookie'] as String : null,
        userAgent: data['userAgent'] is String
            ? data['userAgent'] as String
            : null,
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              userError(error, fallback: 'İndirme isteği okunamadı.'),
            ),
          ),
        );
      }
    }
  }

  Future<void> _downloadUri(
    Uri uri, {
    required String suggestedName,
    String? referer,
    String? cookie,
    String? userAgent,
    String? fallbackMime,
  }) async {
    if (!{'http', 'https'}.contains(uri.scheme)) return;
    final key = uri.toString();
    if (!_activeDownloads.add(key)) return;
    if (mounted) setState(() => _busy = true);
    HttpClient? client;
    File? partial;
    try {
      client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
      final request = await client.getUrl(uri);
      request.followRedirects = true;
      request.maxRedirects = 8;
      request.headers.set(HttpHeaders.acceptHeader, '*/*');
      request.headers.set(
        HttpHeaders.userAgentHeader,
        userAgent?.isNotEmpty == true ? userAgent! : 'NeuralHaber WebView',
      );
      if (referer?.isNotEmpty == true) {
        request.headers.set(HttpHeaders.refererHeader, referer!);
      }
      if (cookie?.isNotEmpty == true &&
          Uri.tryParse(referer ?? '')?.host == uri.host) {
        request.headers.set(HttpHeaders.cookieHeader, cookie!);
      }
      final response = await request.close().timeout(
        const Duration(minutes: 3),
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('Sunucu HTTP ${response.statusCode} döndürdü.');
      }
      final responseMime = response.headers.value(
        HttpHeaders.contentTypeHeader,
      );
      final contentType =
          ((responseMime == null || responseMime.isEmpty)
                  ? (fallbackMime ?? '')
                  : responseMime)
              .split(';')
              .first
              .trim()
              .toLowerCase();
      if (uri.path.toLowerCase().endsWith('.apk') &&
          contentType == 'text/html') {
        throw const HttpException(
          'Sunucu APK yerine web sayfası döndürdü; indirme bağlantısını kontrol edin.',
        );
      }
      final root = await getApplicationSupportDirectory();
      final dir = Directory('${root.path}/browser_downloads');
      await dir.create(recursive: true);
      final headerName = _filenameFromDisposition(
        response.headers.value('content-disposition'),
      );
      final urlName = uri.pathSegments.isEmpty
          ? 'dosya'
          : Uri.decodeComponent(uri.pathSegments.last);
      var name = _safeFileName(
        suggestedName.trim().isNotEmpty
            ? suggestedName.trim()
            : (headerName ?? urlName),
      );
      if (!RegExp(r'\.[^./\\]+$').hasMatch(name)) {
        final mimeExtension =
            _mimeExtensions[contentType] ??
            (contentType.startsWith('text/') ? 'txt' : null);
        if (mimeExtension != null) name = '$name.$mimeExtension';
      }
      final destination = File(
        '${dir.path}/${DateTime.now().millisecondsSinceEpoch}_$name',
      );
      partial = File('${destination.path}.part');
      final sink = partial.openWrite();
      var received = 0;
      try {
        await for (final chunk in response.timeout(
          const Duration(minutes: 3),
        )) {
          received += chunk.length;
          if (received > 200 * 1024 * 1024) {
            throw const HttpException('Dosya boyutu 200 MB sınırını aştı.');
          }
          sink.add(chunk);
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      if (received == 0) throw const HttpException('İndirilen dosya boş.');
      await partial.rename(destination.path);
      partial = null;
      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            content: Text('“$name” indirildi ($received bayt).'),
            action: SnackBarAction(
              label: destination.path.toLowerCase().endsWith('.apk')
                  ? 'Kur'
                  : destination.path.toLowerCase().endsWith('.pdf')
                  ? 'Göster'
                  : 'Aç',
              onPressed: () {
                messenger.hideCurrentSnackBar();
                unawaited(_openDownloaded(destination));
              },
            ),
            duration: const Duration(seconds: 8),
            dismissDirection: DismissDirection.horizontal,
          ),
        );
        // PDF'e dokunan kullanici onu gormek ister: hemen uygulama icinde ac.
        if (destination.path.toLowerCase().endsWith('.pdf')) {
          messenger.hideCurrentSnackBar();
          unawaited(_openDownloaded(destination));
        }
      }
    } catch (error) {
      if (partial != null && await partial.exists()) {
        try {
          await partial.delete();
        } catch (_) {}
      }
      if (mounted) {
        final messenger = ScaffoldMessenger.of(context);
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              error is HttpException
                  ? 'İndirme yapılamadı: ${error.message}'
                  : userError(error, fallback: 'İndirme yapılamadı.'),
            ),
            duration: const Duration(seconds: 4),
            dismissDirection: DismissDirection.horizontal,
          ),
        );
      }
    } finally {
      client?.close(force: true);
      _activeDownloads.remove(key);
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _filenameFromDisposition(String? value) {
    if (value == null) return null;
    final encoded = RegExp(
      r"filename\*=UTF-8''([^;]+)",
      caseSensitive: false,
    ).firstMatch(value)?.group(1);
    if (encoded != null)
      return Uri.decodeComponent(encoded.replaceAll('"', ''));
    return RegExp(
      r'filename="?([^";]+)',
      caseSensitive: false,
    ).firstMatch(value)?.group(1)?.trim();
  }

  String _safeFileName(String value) {
    final cleaned = value
        .replaceAll(RegExp(r'[\\/:*?"<>|\u0000-\u001f]'), '_')
        .replaceAll('..', '_')
        .trim();
    return cleaned.isEmpty || cleaned == '.' ? 'indirilen_dosya' : cleaned;
  }

  Future<void> _refreshNav() async {
    try {
      final back = await _controller.canGoBack(),
          forward = await _controller.canGoForward();
      if (mounted)
        setState(() {
          _canBack = back;
          _canForward = forward;
        });
    } catch (_) {}
  }

  Future<void> _goToAddress() async {
    var text = _address.text.trim();
    if (text.isEmpty) return;
    if (!text.contains('://'))
      text = text.contains('.') && !text.contains(' ')
          ? 'https://$text'
          : 'https://www.google.com/search?q=${Uri.encodeQueryComponent(text)}';
    final uri = Uri.tryParse(text);
    if (uri == null || !['http', 'https'].contains(uri.scheme)) {
      setState(() => _error = 'Bu adres açılamıyor.');
      return;
    }
    FocusScope.of(context).unfocus();
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await SecureScreen.enable();
    await _controller.loadRequest(uri);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) SecureScreen.enable();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _address.dispose();
    if (Platform.isAndroid) _browserFilesChannel.setMethodCallHandler(null);
    super.dispose();
  }

  // Telefonun geri tusu once sayfa gecmisinde geri gider, gecmis bitince
  // tarayiciyi kapatir (onceden dogrudan kapatiyordu).
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_canBack,
    onPopInvokedWithResult: (didPop, _) async {
      if (didPop || !_canBack) return;
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      await _controller.goBack();
      await _refreshNav();
    },
    child: _page(context),
  );

  Widget _page(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        _platformName(_current),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        IconButton(
          tooltip: 'Geri',
          onPressed: _canBack
              ? () async {
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  await _controller.goBack();
                  await SecureScreen.enable();
                }
              : null,
          icon: const Icon(Icons.arrow_back),
        ),
        IconButton(
          tooltip: 'İleri',
          onPressed: _canForward
              ? () async {
                  ScaffoldMessenger.of(context).hideCurrentSnackBar();
                  await _controller.goForward();
                  await SecureScreen.enable();
                }
              : null,
          icon: const Icon(Icons.arrow_forward),
        ),
      ],
      bottom: PreferredSize(
        preferredSize: const Size.fromHeight(58),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _address,
                  textInputAction: TextInputAction.go,
                  onSubmitted: (_) => _goToAddress(),
                  decoration: InputDecoration(
                    hintText: 'Adres veya Google’da ara',
                    isDense: true,
                    prefixIcon: const Icon(Icons.lock_outline, size: 18),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
              ),
              IconButton(
                onPressed: _goToAddress,
                icon: const Icon(Icons.arrow_circle_right_outlined),
              ),
            ],
          ),
        ),
      ),
    ),
    body: Stack(
      children: [
        WebViewWidget(controller: _controller),
        if (_busy) const LinearProgressIndicator(),
        if (_error case final message?)
          Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(message, textAlign: TextAlign.center),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: () {
                      setState(() => _error = null);
                      _controller.reload();
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Yeniden dene'),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

/// Bu uygulamanin kendi baglantisi mi? (`neuralscope://open` veya ona giden
/// `intent://...;scheme=neuralscope;package=com.melek.stargaleri;end`)
@visibleForTesting
bool isOwnAppLink(Uri uri) {
  if (uri.scheme == 'neuralscope') return true;
  if (uri.scheme != 'intent') return false;
  final text = uri.toString();
  return text.contains(';scheme=neuralscope;') ||
      text.contains(';package=com.melek.stargaleri;');
}

/// `intent://yol#Intent;scheme=x;...;end` adresinden asil `x://yol` adresi.
@visibleForTesting
Uri? intentTarget(Uri uri) {
  if (uri.scheme != 'intent') return null;
  final text = uri.toString();
  final hash = text.indexOf('#Intent;');
  if (hash < 0) return null;
  final scheme = RegExp(
    r';scheme=([a-zA-Z][a-zA-Z0-9+.-]*);',
  ).firstMatch(text.substring(hash))?.group(1);
  if (scheme == null ||
      {'javascript', 'file', 'content', 'data'}.contains(scheme)) {
    return null;
  }
  return Uri.tryParse('$scheme:${text.substring('intent:'.length, hash)}');
}
