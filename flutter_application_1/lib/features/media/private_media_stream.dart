// Özel medyayı parça parça okur.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import '../pair/couple_service.dart';
import 'chat_media.dart';

({int start, int end})? mediaByteRange(String? header, int size) {
  if (size < 1) return null;
  if (header == null) return (start: 0, end: size - 1);
  final match = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(header);
  if (match == null || match[1]!.isEmpty && match[2]!.isEmpty) return null;
  final first = int.tryParse(match[1]!), last = int.tryParse(match[2]!);
  final start = first ?? max(0, size - (last ?? 0));
  final end = first == null ? size - 1 : min(size - 1, last ?? size - 1);
  return start >= 0 && start < size && end >= start
      ? (start: start, end: end)
      : null;
}

/// Akisla izlenen videonun telefona inisi. Oynatici kapaninca eksikler
/// tamamlanir; [cancel] yoldaki istegi de keser.
class MediaDownload {
  MediaDownload({
    required this.id,
    required this.size,
    required this.fetch,
    required this.save,
    this.scope = '',
  });

  /// Suren indirmeler (mesajdaki ilerleme ve iptal dugmesi bunu izler).
  static final active = ValueNotifier<Map<String, MediaDownload>>(const {});

  final String id, scope;
  final int size;
  final Future<List<Uint8List>> Function(int start, int n, Future<void> abort)
  fetch;
  final Future<void> Function(Uint8List bytes) save;
  final progress = ValueNotifier<double>(0);
  final _received = <int, Uint8List>{};
  final _abort = Completer<void>();
  bool _finishing = false, _saved = false;

  int get count => (size / mediaChunkBytes).ceil();
  bool get cancelled => _abort.isCompleted;

  void register() => active.value = {...active.value, id: this};

  void _checkCancelled() {
    if (cancelled) throw const SocketException('İndirme iptal edildi.');
  }

  Future<List<Uint8List>> load(int start, int n) async {
    _checkCancelled();
    final wanted = [for (var i = start; i < start + n; i++) i];
    if (wanted.every(_received.containsKey)) {
      return [for (final i in wanted) _received[i]!];
    }
    final chunks = await fetch(start, n, _abort.future);
    _checkCancelled();
    for (var i = 0; i < chunks.length; i++) {
      _received[start + i] = chunks[i];
    }
    progress.value = _received.length / count;
    return chunks;
  }

  Future<void> finish() async {
    if (_finishing || _saved || cancelled) return;
    _finishing = true;
    try {
      for (var start = 0; start < count; start += 16) {
        final missing = [
          for (var i = start; i < min(count, start + 16); i++)
            if (!_received.containsKey(i)) i,
        ];
        if (missing.isEmpty) continue;
        await load(missing.first, missing.last - missing.first + 1);
      }
      final builder = BytesBuilder(copy: false);
      for (var i = 0; i < count; i++) {
        builder.add(_received[i]!);
      }
      final bytes = builder.takeBytes();
      if (!cancelled && bytes.length == size) {
        await save(bytes);
        _saved = true;
      }
    } catch (_) {
      // Kaydedilemezse bir dahaki acilista yeniden akisla oynatilir.
    } finally {
      _finishing = false;
      _end();
    }
  }

  void cancel() {
    if (!cancelled) _abort.complete();
    _end();
  }

  void _end() {
    _received.clear();
    if (identical(active.value[id], this)) {
      active.value = {...active.value}..remove(id);
    }
  }
}

/// A short-lived loopback reader: only requested, individually decrypted pieces
/// reach the player. No Firebase token/secret leaves the phone in its URL.
class PrivateMediaStream {
  final String _token;
  final int size, count;
  final Future<void> Function() _authorize;
  final Future<List<Uint8List>> Function(int, int) _load;
  final Future<void> Function()? _onClose;
  final HttpServer _server;
  final _cache = <int, Uint8List>{};
  final _pending = <int, Future<List<Uint8List>>>{};
  Timer? _expiry;
  bool _closed = false;
  PrivateMediaStream._(
    this._token,
    this.size,
    this.count,
    this._server,
    this._authorize,
    this._load,
    this._onClose,
  );
  Uri get uri => Uri(
    scheme: 'http',
    host: '127.0.0.1',
    port: _server.port,
    path: '/$_token',
  );

  static Future<PrivateMediaStream> open(String id) async {
    final scope = await ChatMedia.accessScope();
    Future<void> sameAccount() async {
      if (await ChatMedia.accessScope() != scope) {
        throw const SocketException('Hesap değişti.');
      }
    }

    // Daha once izlenen/gonderilen video telefondan oynatilir; ag kullanilmaz.
    final local = await ChatMedia.cachedItem(id);
    if (local != null) {
      final bytes = local.bytes;
      return fromChunks(
        size: bytes.length,
        expiresAt: local.expiresAt,
        authorize: sameAccount,
        load: (start, count) async => [
          for (var i = start; i < start + count; i++)
            Uint8List.sublistView(
              bytes,
              i * mediaChunkBytes,
              min(bytes.length, (i + 1) * mediaChunkBytes),
            ),
        ],
      );
    }
    await ChatMedia.checkAccess(id);
    final data = await ChatMedia.expiryInfo(id);
    final size = data['size'] as int, count = data['chunks'] as int;
    if (!['video', 'file'].contains(data['kind']) ||
        size < 1 ||
        size > maxChatVideoBytes ||
        count != (size / mediaChunkBytes).ceil()) {
      throw Exception('Geçersiz video.');
    }
    final secret = data['coupleId'] == null
        ? null
        : await CoupleService.secret();
    if (await ChatMedia.accessScope() != scope) {
      throw Exception('Hesap değişti. Yeniden aç.');
    }
    // Erisim acilista bir kez dogrulanir; her parca isteginde sunucuya
    // tekrar sorulmaz (oynatici cok sayida aralik istegi yapar).
    final expiresAt = chatMediaExpiresAt(data);
    // Ayni video hala iniyorsa ikinci indirme baslatilmaz.
    var download = MediaDownload.active.value[id];
    if (download == null || download.scope != scope) {
      download?.cancel();
      download = MediaDownload(
        id: id,
        scope: scope,
        size: size,
        fetch: (start, n, abort) async {
          await sameAccount();
          final chunks = await ChatMedia.decodedChunks(
            id,
            start,
            n,
            secret: secret,
            abort: abort,
          );
          await sameAccount();
          return chunks;
        },
        save: (bytes) async {
          await sameAccount();
          await ChatMedia.storeDownloaded(id, bytes, expiresAt);
        },
      )..register();
    }
    final current = download;
    return fromChunks(
      size: size,
      expiresAt: expiresAt,
      authorize: sameAccount,
      load: current.load,
      // Kapaninca eksik parcalar tamamlanir ve video telefona kaydedilir;
      // bir dahaki acilista yeniden indirilmez.
      onClose: () async {
        if (data['instantCapture'] == true) {
          current.cancel();
        } else {
          await current.finish();
        }
      },
    );
  }

  /// Range reader engine, also usable with a deterministic source in tests.
  static Future<PrivateMediaStream> fromChunks({
    required int size,
    required DateTime expiresAt,
    required Future<void> Function() authorize,
    required Future<List<Uint8List>> Function(int, int) load,
    Future<void> Function()? onClose,
  }) async {
    if (size < 1 || size > maxChatVideoBytes) {
      throw const FormatException('Geçersiz video boyutu.');
    }
    await authorize();
    final server = await HttpServer.bind(
      InternetAddress.loopbackIPv4,
      0,
      shared: false,
    );
    final random = Random.secure();
    final token = base64Url
        .encode(List<int>.generate(32, (_) => random.nextInt(256)))
        .replaceAll('=', '');
    final result = PrivateMediaStream._(
      token,
      size,
      (size / mediaChunkBytes).ceil(),
      server,
      authorize,
      load,
      onClose,
    );
    final remaining = expiresAt.difference(DateTime.now());
    if (remaining <= Duration.zero) {
      await result.close();
      throw Exception('Videonun erişim süresi dolmuş.');
    }
    // Suresiz eklerde zamanlayici kurulmaz (cok uzun sure tasabilir).
    if (remaining < const Duration(days: 30)) {
      result._expiry = Timer(remaining, () => unawaited(result.close()));
    }
    server.listen(
      (request) => unawaited(result._serve(request)),
      onError: (_) => unawaited(result.close()),
    );
    return result;
  }

  Future<Uint8List> _chunk(int index) async {
    if (_closed) throw const SocketException('Video kapatıldı.');
    final hit = _cache.remove(index);
    if (hit != null) {
      _cache[index] = hit;
      return hit;
    }
    // Start playback/tail metadata with one piece; read ahead only afterwards.
    final start = index;
    final future = _pending.putIfAbsent(
      start,
      () => _load(start, index == 0 ? 1 : min(4, count - start)),
    );
    try {
      final chunks = await future;
      if (_closed) throw const SocketException('Video kapatıldı.');
      for (var i = 0; i < chunks.length; i++) {
        final expected = min(
          mediaChunkBytes,
          size - (start + i) * mediaChunkBytes,
        );
        if (chunks[i].length != expected) {
          throw const FormatException('Eksik video parçası.');
        }
        _cache.remove(start + i);
        _cache[start + i] = chunks[i];
      }
      while (_cache.length > 8) {
        _cache.remove(_cache.keys.first);
      }
      return chunks[index - start];
    } finally {
      if (identical(_pending[start], future)) _pending.remove(start);
    }
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    try {
      if (_closed ||
          request.uri.path != '/$_token' ||
          !['GET', 'HEAD'].contains(request.method)) {
        response.statusCode = HttpStatus.notFound;
        await response.close();
        return;
      }
      await _authorize();
      final range = mediaByteRange(
        request.headers.value(HttpHeaders.rangeHeader),
        size,
      );
      response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
      response.headers.contentType = ContentType('video', 'mp4');
      if (range == null) {
        response.statusCode = 416;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
        await response.close();
        return;
      }
      response.statusCode =
          request.headers.value(HttpHeaders.rangeHeader) == null ? 200 : 206;
      if (response.statusCode == 206) {
        response.headers.set(
          HttpHeaders.contentRangeHeader,
          'bytes ${range.start}-${range.end}/$size',
        );
      }
      response.contentLength = range.end - range.start + 1;
      if (request.method == 'HEAD') {
        await response.close();
        return;
      }
      var cancelled = false;
      unawaited(
        response.done.then<void>(
          (_) => cancelled = true,
          onError: (Object _) => cancelled = true,
        ),
      );
      for (
        var index = range.start ~/ mediaChunkBytes;
        index <= range.end ~/ mediaChunkBytes;
        index++
      ) {
        if (cancelled || _closed) break;
        final bytes = await _chunk(index);
        final first = max(0, range.start - index * mediaChunkBytes);
        final last = min(bytes.length, range.end - index * mediaChunkBytes + 1);
        response.add(Uint8List.sublistView(bytes, first, last));
        await response.flush();
      }
      await response.close();
    } catch (_) {
      try {
        response.statusCode = HttpStatus.forbidden;
      } catch (_) {}
      try {
        await response.close();
      } catch (_) {}
    }
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _expiry?.cancel();
    _cache.clear();
    _pending.clear();
    await _server.close(force: true);
    final onClose = _onClose;
    if (onClose != null) unawaited(onClose());
  }
}
