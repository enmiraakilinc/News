// ignore_for_file: curly_braces_in_flow_control_structures

import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:webview_flutter/webview_flutter.dart';
import '../../features/media/browser_files_screen.dart';
import '../security/secure_screen.dart';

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

const _blockedHosts = <String>{
  'doubleclick.net',
  'googlesyndication.com',
  'googleadservices.com',
  'adservice.google.com',
  'ads.twitter.com',
  'ads.facebook.com',
  'connect.facebook.net',
  'analytics.google.com',
  'googletagmanager.com',
  'google-analytics.com',
  'segment.io',
  'segment.com',
  'hotjar.com',
  'scorecardresearch.com',
  'adnxs.com',
  'taboola.com',
  'outbrain.com',
};

bool _blocked(Uri uri) {
  final host = uri.host.toLowerCase();
  return _blockedHosts.any((item) => host == item || host.endsWith('.$item'));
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
  bool _proxyActive = false;
  bool _connectionFailure = false;
  bool _installingDownloadListener = false;
  final Set<String> _activeDownloads = <String>{};
  static const _proxyChannel = MethodChannel('app/browser_proxy');
  static const _browserFilesChannel = MethodChannel('app/browser_files');
  final TextEditingController _proxyHost = TextEditingController();
  final TextEditingController _proxyPort = TextEditingController();
  String _proxyType = 'http';
  String _proxyProfile = 'direct';
  String _proxyProfileDraft = 'remote';
  String? _activeProxyAddress;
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

  String get _activeProxyLabel {
    if (_proxyProfile == 'direct' || !_proxyActive) {
      return 'Kapalı (Doğrudan Bağlantı)';
    }
    final name = _proxyProfile == 'local' ? 'Yerel Proxy' : 'Özel Sunucu Proxy';
    final address = _activeProxyAddress ?? 'adres bilinmiyor';
    return '$name (${_proxyType.toUpperCase()} $address)';
  }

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
            if (uri == null ||
                uri.host.isEmpty ||
                (uri.scheme != 'https' && uri.scheme != 'http') ||
                _blocked(uri)) {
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
                _connectionFailure = false;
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
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame == true && mounted) {
              final description = error.description.toLowerCase();
              final proxyError = description.contains(
                'err_proxy_connection_failed',
              );
              final resetError = description.contains('err_connection_reset');
              setState(() {
                _connectionFailure = proxyError || resetError;
                final profile = _activeProxyLabel;
                _error = proxyError
                    ? 'WebView bağlantısı başarısız. Seçili profil: $profile. Bu proxy adresi:port üzerinde servis olmayabilir veya tünel kesilmiş olabilir.'
                    : resetError
                    ? 'Sunucu bağlantıyı sıfırladı. Seçili profil: $profile. Proxy/VPN tüneli kesilmiş olabilir.'
                    : 'Sayfa yüklenemedi. Bağlantını kontrol edip yeniden dene.';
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

  Future<void> _prepareAndLoadInitialPage() async {
    try {
      await _proxyChannel.invokeMethod<void>('clear');
    } catch (_) {}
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

  Future<void> _onNativeBrowserCall(MethodCall call) async {
    if (call.method != 'onDownloadStart' || call.arguments is! Map) return;
    final data = Map<Object?, Object?>.from(call.arguments as Map);
    final uri = Uri.tryParse(data['url']?.toString() ?? '');
    if (uri == null || !{'http', 'https'}.contains(uri.scheme) || _blocked(uri))
      return;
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
      const denied = ['doubleclick.net','googlesyndication.com','googleadservices.com','adservice.google.com','googletagmanager.com','google-analytics.com','connect.facebook.net','analytics.google.com','hotjar.com','taboola.com','outbrain.com','adnxs.com','scorecardresearch.com','segment.io','segment.com','criteo.com','adsrvr.org','adform.net','moatads.com'];
      const blocked = u => { try { const h = new URL(u, location.href).hostname.toLowerCase(); return denied.some(x => h === x || h.endsWith('.' + x)); } catch (_) { return false; } };
      const fileLink = u => { try { return new RegExp('\\.(__EXTENSIONS__)(?:[?#]|$)', 'i').test(new URL(u, location.href).pathname); } catch (_) { return false; } };
      const notifyFile = (url, name) => window.NeuralDownload.postMessage(JSON.stringify({url:new URL(url, location.href).href,name:name || '',referer:location.href,cookie:document.cookie,userAgent:navigator.userAgent}));
      const blockNode = node => { if (!node || !node.getAttribute) return; for (const key of ['src','href']) { const value = node.getAttribute(key); if (value && blocked(value)) node.removeAttribute(key); } };
      const originalSetAttribute = Element.prototype.setAttribute; Element.prototype.setAttribute = function(key, value) { if ((key === 'src' || key === 'href') && blocked(value)) return; return originalSetAttribute.call(this, key, value); };
      new MutationObserver(changes => changes.forEach(change => { if (change.type === 'attributes') blockNode(change.target); else change.addedNodes.forEach(blockNode); })).observe(document.documentElement, {subtree:true, childList:true, attributes:true, attributeFilter:['src','href']});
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
      if (uri == null ||
          uri.scheme != 'https' && uri.scheme != 'http' ||
          _blocked(uri))
        return;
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
          SnackBar(content: Text('İndirme isteği okunamadı: $error')),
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
    if (_blocked(uri) || !{'http', 'https'}.contains(uri.scheme)) return;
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
            content: Text('“$name” Dosyalarım’a indirildi ($received bayt).'),
            action: SnackBarAction(
              label: 'Dosyayı gör',
              onPressed: () {
                messenger.hideCurrentSnackBar();
                Navigator.push<void>(
                  context,
                  MaterialPageRoute(builder: (_) => const BrowserFilesScreen()),
                );
              },
            ),
            duration: const Duration(seconds: 4),
            dismissDirection: DismissDirection.horizontal,
          ),
        );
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
            content: Text('İndirme yapılamadı: $error'),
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

  Future<void> _showProxySheet() async {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    final rootMessenger = ScaffoldMessenger.of(context);
    _proxyProfileDraft = _proxyProfile == 'direct' ? 'remote' : _proxyProfile;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              16,
              20,
              20 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'WebView tüneli',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'AmneziaVPN ile Tam Tünel (Önerilen)',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            'AmneziaVPN cihazın VPN tünelini yönetir. Bu yolu seçince WebView proxy’si kapatılır; aynı anda iki tünel kullanmayın. Uygulama tünel durumunu okuyamaz, AmneziaVPN ekranından kontrol edin.',
                          ),
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            onPressed: () async {
                              await _useDirectConnection(reload: true);
                              setSheetState(() {});
                              try {
                                final opened = await _proxyChannel
                                    .invokeMethod<bool>('openAmnezia');
                                if (!sheetContext.mounted) return;
                                rootMessenger.showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      opened == true
                                          ? 'AmneziaVPN açıldı; tünel durumunu oradan kontrol edin.'
                                          : 'AmneziaVPN bu cihazda bulunamadı.',
                                    ),
                                    duration: const Duration(seconds: 4),
                                  ),
                                );
                              } on PlatformException catch (error) {
                                if (sheetContext.mounted) {
                                  rootMessenger.showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        error.message ??
                                            'VPN uygulaması açılamadı.',
                                      ),
                                    ),
                                  );
                                }
                              }
                            },
                            icon: const Icon(Icons.vpn_lock),
                            label: const Text('AmneziaVPN’i Aç'),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const Divider(height: 28),
                  Text(
                    'Tünel / Proxy profili',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  RadioGroup<String>(
                    groupValue: _proxyProfileDraft,
                    onChanged: (value) async {
                      if (value == null) return;
                      setSheetState(() => _proxyProfileDraft = value);
                      if (value == 'direct') {
                        await _useDirectConnection(reload: true);
                        if (sheetContext.mounted) setSheetState(() {});
                      }
                    },
                    child: Column(
                      children: const [
                        RadioListTile<String>(
                          contentPadding: EdgeInsets.zero,
                          value: 'direct',
                          title: Text('Kapalı (Doğrudan Bağlantı)'),
                          subtitle: Text('Varsayılan ve en hızlı geri dönüş.'),
                        ),
                        RadioListTile<String>(
                          contentPadding: EdgeInsets.zero,
                          value: 'remote',
                          title: Text('Özel Sunucu Proxy (SOCKS5 / HTTP)'),
                          subtitle: Text(
                            'Uzak sunucudaki çalışan proxy host:port.',
                          ),
                        ),
                        RadioListTile<String>(
                          contentPadding: EdgeInsets.zero,
                          value: 'local',
                          title: Text('Yerel Proxy (SOCKS5 / HTTP)'),
                          subtitle: Text('Cihazda çalışan proxy host:port.'),
                        ),
                      ],
                    ),
                  ),
                  const Text(
                    'Yerel veya uzak profil yalnızca gerçekten çalışan bir proxy servisine bağlanır. AmneziaVPN tam tüneli bu proxy profillerinden ayrıdır.',
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: _proxyType,
                    decoration: const InputDecoration(labelText: 'Tünel türü'),
                    items: const [
                      DropdownMenuItem(
                        value: 'http',
                        child: Text('HTTP / HTTPS proxy'),
                      ),
                      DropdownMenuItem(
                        value: 'socks',
                        child: Text('SOCKS5 proxy'),
                      ),
                    ],
                    onChanged: (value) {
                      if (value != null)
                        setSheetState(() => _proxyType = value);
                    },
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _proxyHost,
                          keyboardType: TextInputType.url,
                          decoration: const InputDecoration(
                            labelText: 'Proxy adresi',
                            hintText: 'host veya IP adresi',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      SizedBox(
                        width: 100,
                        child: TextField(
                          controller: _proxyPort,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Port'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _proxyProfileDraft == 'direct'
                        ? null
                        : () async {
                            await _applyProxy();
                            setSheetState(() {});
                          },
                    icon: const Icon(Icons.shield_outlined),
                    label: const Text('Seçili proxy profilini doğrula ve aç'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      await _useDirectConnection(reload: true);
                      if (sheetContext.mounted) {
                        setSheetState(() => _proxyProfileDraft = 'direct');
                      }
                    },
                    icon: const Icon(Icons.wifi),
                    label: const Text('Proxy’yi Kapat ve Doğrudan Bağlan'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<bool> _applyProxy() async {
    if (_proxyProfileDraft == 'direct') {
      return _useDirectConnection(reload: true);
    }
    final host = _proxyHost.text.trim();
    final port = int.tryParse(_proxyPort.text.trim());
    if (host.isEmpty ||
        host.contains(RegExp(r'[^a-zA-Z0-9.-]')) ||
        host.startsWith('.') ||
        host.endsWith('.') ||
        port == null ||
        port < 1 ||
        port > 65535) {
      _showBrowserNotice('Proxy adresi veya port numarası geçersiz.');
      return false;
    }
    final hadActiveProxy = _proxyActive;
    if (hadActiveProxy && !await _clearProxy()) return false;
    Socket? socket;
    try {
      socket = await Socket.connect(
        host,
        port,
        timeout: const Duration(seconds: 3),
      );
      socket.destroy();
    } on SocketException {
      socket?.destroy();
      if (hadActiveProxy && mounted) await _controller.reload();
      _showBrowserNotice(
        '$host:$port adresinde çalışan bir proxy bulunamadı. Proxy hizmetini başlatıp yeniden deneyin.',
      );
      return false;
    } on Exception catch (error) {
      socket?.destroy();
      if (hadActiveProxy && mounted) await _controller.reload();
      _showBrowserNotice('Proxy adresine TCP bağlantısı kurulamadı: $error');
      return false;
    }
    try {
      final active = await _proxyChannel.invokeMethod<bool>('apply', {
        'profile': _proxyProfileDraft,
        'type': _proxyType,
        'host': host,
        'port': port,
      });
      if (active != true) throw PlatformException(code: 'proxy_unavailable');
      if (mounted) {
        setState(() {
          _proxyActive = true;
          _connectionFailure = false;
          _proxyProfile = _proxyProfileDraft;
          _activeProxyAddress = '$host:$port';
        });
      }
      return true;
    } on PlatformException catch (error) {
      _showBrowserNotice(
        error.message ?? 'Bu Android WebView proxy özelliğini desteklemiyor.',
      );
      return false;
    } on MissingPluginException {
      _showBrowserNotice('Bu cihazda WebView proxy köprüsü kullanılamıyor.');
      return false;
    }
  }

  Future<bool> _clearProxy() async {
    try {
      await _proxyChannel.invokeMethod<void>('clear');
      if (mounted) {
        setState(() {
          _proxyActive = false;
          _proxyProfile = 'direct';
          _activeProxyAddress = null;
          _connectionFailure = false;
          _error = null;
        });
      }
      return true;
    } on PlatformException catch (error) {
      _showBrowserNotice(error.message ?? 'Proxy kapatılamadı.');
      return false;
    } on MissingPluginException {
      if (mounted) {
        setState(() {
          _proxyActive = false;
          _proxyProfile = 'direct';
          _activeProxyAddress = null;
          _connectionFailure = false;
          _error = null;
        });
      }
      return true;
    }
  }

  Future<bool> _useDirectConnection({required bool reload}) async {
    final cleared = await _clearProxy();
    if (!cleared) return false;
    if (mounted) {
      setState(() {
        _proxyProfile = 'direct';
        _proxyProfileDraft = 'direct';
        _proxyActive = false;
        _activeProxyAddress = null;
        _connectionFailure = false;
        _error = null;
      });
    }
    if (reload && mounted) {
      await SecureScreen.enable();
      await _controller.reload();
    }
    return true;
  }

  void _showBrowserNotice(String message) {
    if (!mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 4),
        dismissDirection: DismissDirection.horizontal,
      ),
    );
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
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        _blocked(uri)) {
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
    _proxyHost.dispose();
    _proxyPort.dispose();
    if (Platform.isAndroid) _browserFilesChannel.setMethodCallHandler(null);
    if (_proxyActive) unawaited(_proxyChannel.invokeMethod<void>('clear'));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        _platformName(_current),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: [
        if (Platform.isAndroid && _proxyActive)
          IconButton(
            tooltip: 'Proxy’yi kapat ve doğrudan bağlan',
            onPressed: () => unawaited(_useDirectConnection(reload: true)),
            icon: const Icon(Icons.signal_wifi_off),
          ),
        if (Platform.isAndroid)
          IconButton(
            tooltip: _proxyActive
                ? 'WebView tüneli açık (ayarlar)'
                : 'WebView proxy/VPN ayarları',
            onPressed: _showProxySheet,
            icon: Icon(
              _proxyActive ? Icons.vpn_lock : Icons.vpn_key_outlined,
              color: _proxyActive ? Colors.green : null,
            ),
          ),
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
        IconButton(
          tooltip: 'Dosyalarım',
          onPressed: () {
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => const BrowserFilesScreen()),
            );
          },
          icon: const Icon(Icons.folder_open),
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
                  if (_connectionFailure) ...[
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        await _useDirectConnection(reload: true);
                      },
                      icon: const Icon(Icons.signal_wifi_4_bar),
                      label: const Text('Proxy’yi Kapat ve Doğrudan Bağlan'),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    ),
  );
}
