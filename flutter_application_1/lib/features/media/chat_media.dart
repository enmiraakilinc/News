// ignore_for_file: curly_braces_in_flow_control_structures

// Sohbet fotoğraf, ses ve videosunu yükler ve siler.
import '../../core/data/oracle_media_batch.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import '../pair/couple_service.dart';
import '../../core/utils/user_errors.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:shared_preferences/shared_preferences.dart';

class MediaPreview {
  final Uint8List bytes;
  final DateTime expiresAt;
  final bool diskCacheable;
  MediaPreview(this.bytes, this.expiresAt, {this.diskCacheable = false});
}

// Decode one fetched batch in one worker instead of starting a worker for
// every individual piece of a large video.
List<Uint8List> decodeMediaBatch(Map<String, dynamic> payload) => [
  for (final chunk in payload['chunks'] as List)
    if (payload['secret'] == null)
      (chunk as Map)['bytes'] as Uint8List
    else
      transformMediaChunk({
            ...Map<String, dynamic>.from(chunk as Map),
            'secret': payload['secret'],
            'decrypt': true,
          })['bytes']
          as Uint8List,
];

// Yuklemede bir grup parcayi tek arka plan isleminde sifreler (parca basina
// ayri islem acmak buyuk videolarda gonderimi belirgin yavaslatiyordu).
List<Map<String, dynamic>> encodeMediaBatch(Map<String, dynamic> payload) => [
  for (final bytes in payload['chunks'] as List)
    transformMediaChunk({
      'bytes': bytes as Uint8List,
      'secret': payload['secret'],
    }),
];

class MediaMemoryCache {
  final int maxBytes;
  final _items = <String, MediaPreview>{};
  int _bytes = 0;
  MediaMemoryCache({this.maxBytes = 24 * 1024 * 1024});
  MediaPreview? get(String key) {
    for (final id in _items.keys.toList()) {
      if (!_items[id]!.expiresAt.isAfter(DateTime.now())) remove(id);
    }
    final item = _items.remove(key);
    if (item != null) _items[key] = item;
    return item;
  }

  void remove(String key) {
    final item = _items.remove(key);
    if (item != null) _bytes -= item.bytes.length;
  }

  void put(String key, MediaPreview item) {
    remove(key);
    if (item.bytes.length > maxBytes ||
        !item.expiresAt.isAfter(DateTime.now())) {
      return;
    }
    while ((_bytes + item.bytes.length > maxBytes || _items.length >= 64) &&
        _items.isNotEmpty) {
      remove(_items.keys.first);
    }
    _items[key] = item;
    _bytes += item.bytes.length;
  }

  void clear() {
    _items.clear();
    _bytes = 0;
  }
}

const mediaPrefix = 'NEURAL_MEDIA:';

/// Mesajdaki boyut bilgisi; bilinmiyorsa bos.
String mediaSizeLabel(Object? size) => size is! int || size < 1
    ? ''
    : size >= 1024 * 1024
    ? '${(size / (1024 * 1024)).toStringAsFixed(1)} MB'
    : '${(size / 1024).ceil()} KB';

/// Bir kez acilan fotograf mesaji mi? Gercek engel sunucudadir; bu yalnizca
/// ekranin onizleme, galeri ve indirme yollarini kapatmasi icindir.
bool isViewOnce(String text) {
  if (!text.startsWith(mediaPrefix)) return false;
  try {
    return (jsonDecode(text.substring(mediaPrefix.length)) as Map)['once'] ==
        true;
  } catch (_) {
    return false;
  }
}

/// Tum ek turlerinde tek ek icin sunucunun izin verdigi en ust sinir
/// (100 MB, 228 parca) kullanilir; daha uzun videolar
/// [VideoParts] ile 100 MB'lik parcalar halinde gonderilir.
const maxChatMediaBytes = 100 * 1024 * 1024;
const maxChatVideoBytes = 100 * 1024 * 1024;
const maxChatFileBytes = 100 * 1024 * 1024;
const maxChatAudioBytes = 100 * 1024 * 1024;
int chatAttachmentLimit(String kind) => kind == 'video'
    ? maxChatVideoBytes
    : kind == 'audio'
    ? maxChatAudioBytes
    : kind == 'file'
    ? maxChatFileBytes
    : maxChatMediaBytes;
const mediaChunkBytes = 450 * 1024;

/// Bir istekte giden parca sayisi. 10 x 450 KB, base64 ile ~6 MB: sunucunun
/// 8 MB istek sinirinin altinda kalir, istek sayisini (8'e gore) azaltir.
const mediaTransferBatchSize = 10;
const chatMediaLifetime = Duration(days: 2);
const chatVideoLifetime = Duration(days: 2);
Duration chatAttachmentLifetime(String kind) =>
    kind == 'video' ? chatVideoLifetime : chatMediaLifetime;
bool chatAttachmentExpired(
  String kind,
  DateTime createdAt,
  DateTime now, {
  DateTime? expiresAt,
}) => !(expiresAt ?? createdAt.add(chatAttachmentLifetime(kind))).isAfter(now);

/// "Sinirsiz" sure: sunucu ve temizlik kurallari bu tarihi hic gecmez.
final kUnlimitedMediaUntil = DateTime.utc(9999, 12, 31);
bool chatMediaUnlimited(DateTime until) => until.year >= 9000;

/// Gonderenin "indirilemez" isaretledigi fotograf/video indirilemez;
/// yalnizca izlenir. Isaret yoksa (eski ekler) indirilebilir sayilir.
bool chatMediaDownloadable(Map<String, dynamic> data) =>
    data['downloadable'] != false;

DateTime chatMediaExpiresAt(Map<String, dynamic> data) =>
    (data['expiresAt'] as Timestamp?)?.toDate() ??
    (data['createdAt'] as Timestamp).toDate().add(
      chatAttachmentLifetime(data['kind'] as String),
    );

/// Private-pair attachments retain secret-word encryption, outside message docs.
Map<String, dynamic> transformMediaChunk(Map<String, dynamic> input) {
  final bytes = input['bytes'] as Uint8List;
  final secret = input['secret'] as String?;
  if (secret == null) return {'bytes': bytes};
  final key = enc.Key(
    Uint8List.fromList(sha256.convert(utf8.encode(secret)).bytes),
  );
  final cipher = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc));
  if (input['decrypt'] == true) {
    return {
      'bytes': Uint8List.fromList(
        cipher.decryptBytes(
          enc.Encrypted(bytes),
          iv: enc.IV(input['iv'] as Uint8List),
        ),
      ),
    };
  }
  final iv = enc.IV.fromSecureRandom(16);
  return {'bytes': cipher.encryptBytes(bytes, iv: iv).bytes, 'iv': iv.bytes};
}

/// Disk onbellegi icin AES-GCM; buyuk dosyalarda arayuz takilmasin diye ayri
/// is parcaciginda calisir.
Uint8List diskCacheCrypt(Map<String, Object> job) {
  final cipher = enc.Encrypter(
    enc.AES(
      enc.Key(job['key'] as Uint8List),
      mode: enc.AESMode.gcm,
      padding: null,
    ),
  );
  final iv = enc.IV(job['iv'] as Uint8List);
  final data = job['data'] as Uint8List;
  return job['encrypt'] == true
      ? cipher.encryptBytes(data, iv: iv).bytes
      : Uint8List.fromList(cipher.decryptBytes(enc.Encrypted(data), iv: iv));
}

/// Internetsiz kullanim icin onceden indirilecek en buyuk ek (Wi-Fi / mobil veri).
const kPrefetchMaxBytesUnmetered = 25 * 1024 * 1024;
const kPrefetchMaxBytesMetered = 5 * 1024 * 1024;

class ChatMedia {
  static const _networkChannel = MethodChannel('app/network');
  static const _diskKeyPreference = 'chat_media_cache_key_v1';
  static Future<enc.Key>? _diskKeyFuture;

  static Future<enc.Key> _diskEncryptionKey() => _diskKeyFuture ??= () async {
    final prefs = await SharedPreferences.getInstance();
    var encoded = prefs.getString(_diskKeyPreference);
    if (encoded == null) {
      encoded = enc.Key.fromSecureRandom(32).base64;
      await prefs.setString(_diskKeyPreference, encoded);
    }
    return enc.Key.fromBase64(encoded);
  }();

  static Future<String> accessScope() async {
    await CoupleService.ensureReady();
    return '${CoupleService.uid}:${sha256.convert(utf8.encode(await CoupleService.secret() ?? ''))}';
  }

  static CollectionReference<Map<String, dynamic>> get _collection =>
      FirebaseFirestore.instance.collection('chatMedia');

  /// Fotograf gondermeden once kucultulur (JPEG kalitesi 80):
  /// uzun kenar 1920 piksele iner, konum gibi EXIF bilgileri atilir. Sonuc
  /// belirgin kucuk degilse veya sikistirma olmazsa orijinal gonderilir.
  /// GIF'e dokunulmaz (hareket kaybolmasin).
  @visibleForTesting
  static Future<Uint8List> Function(Uint8List bytes) photoCompressor =
      (bytes) async {
        var side = photoLongEdge;
        try {
          final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
          final image = await ui.ImageDescriptor.encoded(buffer);
          side = photoMinSide(image.width, image.height);
          image.dispose();
          buffer.dispose();
        } catch (_) {
          // Olcu okunamazsa kisa kenar 1920 kalir; fotograf yine gider.
        }
        return FlutterImageCompress.compressWithList(
          bytes,
          minWidth: side,
          minHeight: side,
          quality: 80,
          keepExif: false,
        );
      };

  static const photoLongEdge = 1920;

  /// Eklenti kisa kenari verilen degere indirir; uzun kenar [photoLongEdge]
  /// olsun diye kisa kenarin karsiligi hesaplanir (EXIF donmesinden etkilenmez).
  @visibleForTesting
  static int photoMinSide(int width, int height) => width < 1 || height < 1
      ? photoLongEdge
      : (photoLongEdge *
                (width < height ? width : height) /
                (width < height ? height : width))
            .round();

  static Future<Uint8List> compactPhoto(Uint8List bytes) async {
    final gif =
        bytes.length > 3 &&
        bytes[0] == 0x47 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46;
    if (gif || bytes.length < 400 * 1024) return bytes;
    try {
      final smaller = await photoCompressor(bytes);
      return smaller.isNotEmpty && smaller.length < bytes.length * .9
          ? smaller
          : bytes;
    } catch (_) {
      return bytes;
    }
  }

  static Future<String> upload(
    Uint8List bytes,
    String name,
    String kind, {
    String? chatId,
    String? coupleId,
    bool instantCapture = false,
    bool downloadable = true,
    bool viewOnce = false,
    void Function(double progress)? onProgress,
  }) async {
    if (viewOnce) {
      if (kind != 'photo' || chatId == null) {
        throw Exception('Yalnızca sohbet fotoğrafı bir kez gönderilebilir.');
      }
      downloadable = false;
      instantCapture = false;
    }
    if (kind == 'photo') bytes = await compactPhoto(bytes);
    if (!['file', 'photo', 'video', 'audio'].contains(kind) ||
        bytes.isEmpty ||
        bytes.length > chatAttachmentLimit(kind)) {
      throw Exception(
        'Dosya en fazla ${chatAttachmentLimit(kind) ~/ (1024 * 1024)} MB olabilir.',
      );
    }
    if ((chatId == null) == (coupleId == null)) {
      throw Exception('Sohbet bulunamadı.');
    }
    await CoupleService.ensureReady();
    final secret = coupleId == null ? null : await CoupleService.secret();
    if (coupleId != null &&
        (secret == null || await CoupleService.coupleId() != coupleId)) {
      throw Exception('Özel sohbet bağlantısı bulunamadı.');
    }
    final ref = _collection.doc();
    final chunks = (bytes.length / mediaChunkBytes).ceil();
    await ref.set({
      'owner': CoupleService.uid,
      'chatId': chatId,
      'coupleId': coupleId,
      'name': coupleId == null
          ? name.substring(0, name.length > 200 ? 200 : name.length)
          : 'Özel ek',
      'kind': kind,
      'size': bytes.length,
      'chunks': chunks,
      'createdAt': FieldValue.serverTimestamp(),
      'ready': false,
      if (instantCapture && kind == 'photo') 'instantCapture': true,
      // Yalnizca "indirilemez" secildiginde yazilir; eski ekler indirilebilir.
      if (!downloadable && (kind == 'photo' || kind == 'video'))
        'downloadable': false,
      if (viewOnce) 'viewOnce': true,
    });
    try {
      if (kind == 'photo' && !viewOnce) {
        final thumb = await FlutterImageCompress.compressWithList(
          bytes,
          minWidth: 320,
          minHeight: 320,
          quality: 45,
          keepExif: false,
        );
        if (thumb.isNotEmpty && thumb.length <= 24576) {
          final encoded = secret == null
              ? <String, dynamic>{'bytes': thumb}
              : await compute(transformMediaChunk, {
                  'bytes': thumb,
                  'secret': secret,
                });
          await ref.collection('preview').doc('image').set({
            'bytes': Blob(encoded['bytes'] as Uint8List),
            if (encoded['iv'] != null) 'iv': Blob(encoded['iv'] as Uint8List),
          });
        }
      }
      // Small batches bound peak memory and keep retries reasonably sized.
      // Bir grup sunucuya giderken sonraki grup sifrelenir.
      Future<List<Map<String, dynamic>>> encodeGroup(int start) {
        final parts = <Uint8List>[
          for (
            var index = start;
            index < chunks && index < start + mediaTransferBatchSize;
            index++
          )
            Uint8List.sublistView(
              bytes,
              index * mediaChunkBytes,
              (index + 1) * mediaChunkBytes > bytes.length
                  ? bytes.length
                  : (index + 1) * mediaChunkBytes,
            ),
        ];
        if (secret == null) {
          return Future.value([
            for (final part in parts) <String, dynamic>{'bytes': part},
          ]);
        }
        return compute(encodeMediaBatch, {'chunks': parts, 'secret': secret});
      }

      Future<List<Map<String, dynamic>>>? next = chunks > 0
          ? encodeGroup(0)
          : null;
      // Ayni anda en fazla iki grup yolda: biri sunucuda islenirken digeri
      // yuklenir, arada bos bekleme olmaz. Bellek: ~3 grup (~15 MB).
      final inFlight = <Future<void>>[];
      var sentChunks = 0;
      for (var start = 0; start < chunks; start += mediaTransferBatchSize) {
        final encodedGroup = await next!;
        final following = start + mediaTransferBatchSize;
        next = following < chunks ? encodeGroup(following) : null;
        final batch = FirebaseFirestore.instance.batch();
        for (var i = 0; i < encodedGroup.length; i++) {
          final encoded = encodedGroup[i];
          batch.set(ref.collection('chunks').doc('${start + i}'), {
            'bytes': Blob(encoded['bytes'] as Uint8List),
            if (encoded['iv'] != null) 'iv': Blob(encoded['iv'] as Uint8List),
          });
        }
        final count = encodedGroup.length;
        final commit = batch.commit().then((_) {
          sentChunks += count;
          onProgress?.call((sentChunks / chunks).clamp(0, 1).toDouble());
        });
        // Hata, beklendiginde yine firlatilir; yalnizca "islenmemis hata"
        // uyarisini onler (biri hata verirken digeri yolda olabilir).
        commit.ignore();
        inFlight.add(commit);
        if (inFlight.length >= 2) await inFlight.removeAt(0);
      }
      for (final commit in inFlight) {
        await commit;
      }
      await ref.update({'ready': true});
      // Gonderen ayni medyayi sunucudan geri indirmesin: yerel onbellege yaz.
      if (const ['photo', 'video', 'file'].contains(kind) &&
          !instantCapture &&
          !viewOnce) {
        unawaited(
          _rememberLocal(
            ref.id,
            MediaPreview(
              bytes,
              DateTime.now().add(chatAttachmentLifetime(kind)),
              diskCacheable: true,
            ),
          ),
        );
      }
      return mediaPrefix +
          jsonEncode({
            'id': ref.id,
            'name': name,
            'kind': kind,
            // Indirmeden boyut gosterebilmek icin; eski mesajlarda yoktur.
            'size': bytes.length,
            if (viewOnce) 'once': true,
          });
    } catch (error) {
      await remove(ref.id).catchError((_) {});
      final raw = error.toString().toLowerCase();
      if (raw.contains('camera') &&
          (raw.contains('permission') ||
              raw.contains('denied') ||
              raw.contains('access'))) {
        throw Exception('Kamera izni kapalı, ayarlardan izin verin.');
      }
      if (raw.contains('storage') ||
          raw.contains('external_storage') ||
          raw.contains('write_external') ||
          raw.contains('depolama')) {
        throw Exception('Depolama izni kapalı, ayarlardan izin verin.');
      }
      if (error is FirebaseException && error.code == 'permission-denied') {
        throw Exception(
          'Anlık fotoğraf kaydedilemedi. Gönderim izni sunucuda reddedildi.',
        );
      }
      rethrow;
    }
  }

  static String idFrom(String text) {
    final id = (jsonDecode(text.substring(mediaPrefix.length)) as Map)['id'];
    if (id is! String || !RegExp(r'^[a-zA-Z0-9]{20}$').hasMatch(id)) {
      throw Exception('Geçersiz dosya.');
    }
    return id;
  }

  static Future<Uint8List> download(
    String id, {
    void Function(double)? onProgress,
  }) async {
    await CoupleService.ensureReady();
    final uid = CoupleService.uid;
    final secret = await CoupleService.secret();
    final scope = '$uid:${sha256.convert(utf8.encode(secret ?? ''))}';
    if (_cacheScope != scope) {
      _cache.clear();
      _cacheScope = scope;
    }
    final key = '$scope/$id';
    // Yerel kopya varsa sunucuya sorulmaz. Silinme, mesaj akisinda aninda
    // islenir (bkz. [forget]); sure dolumu yerel kayittaki tarihle bilinir.
    final cached =
        _cache.get(key) ??
        await _readDisk(scope, id) ??
        await _renewExpiredCopy(scope, id);
    if (cached != null) {
      _cache.put(key, cached);
      onProgress?.call(1);
      return cached.bytes;
    }
    final future = _pending.putIfAbsent(
      key,
      () => _download(id, onProgress: onProgress),
    );
    try {
      final result = await future;
      if (CoupleService.uid != uid || await CoupleService.secret() != secret) {
        throw Exception('Sohbet bağlantısı değişti. Yeniden aç.');
      }
      _cache.put(key, result);
      if (result.diskCacheable) await _writeDisk(scope, id, result);
      return result.bytes;
    } finally {
      if (identical(_pending[key], future)) _pending.remove(key);
    }
  }

  /// Returns a valid local copy without starting a network transfer.
  static Future<Uint8List?> cachedDownload(String id) async =>
      (await cachedItem(id))?.bytes;

  /// Gecerli yerel kopya (bayt + bitis zamani); ag kullanmaz.
  static Future<MediaPreview?> cachedItem(String id) async {
    await CoupleService.ensureReady();
    final uid = CoupleService.uid;
    final secret = await CoupleService.secret();
    if (uid == null) return null;
    final scope = '$uid:${sha256.convert(utf8.encode(secret ?? ''))}';
    if (_cacheScope != scope) {
      _cache.clear();
      _cacheScope = scope;
    }
    final key = '$scope/$id';
    final item = _cache.get(key) ?? await _readDisk(scope, id);
    if (item == null || !item.expiresAt.isAfter(DateTime.now())) {
      if (item != null) await _dropDisk(scope, id);
      return null;
    }
    if (CoupleService.uid != uid || await CoupleService.secret() != secret) {
      return null;
    }
    _cache.put(key, item);
    return item;
  }

  /// Telefonda gecerli kopya var mi? Ag kullanmaz, dosyayi cozmez.
  static Future<bool> hasLocalCopy(String id) => _hasValidDiskCopy(id);

  /// Liste gorseli yalnizca telefondaki kopyadan: once tam fotograf, yoksa
  /// daha once saklanmis kucuk onizleme. Sunucudan hicbir sey indirmez.
  static Future<MediaPreview?> localPreview(String id) async {
    final full = await cachedItem(id);
    if (full != null) return full;
    final uid = CoupleService.uid;
    if (uid == null) return null;
    final scope =
        '$uid:${sha256.convert(utf8.encode(await CoupleService.secret() ?? ''))}';
    return _readDisk(scope, 'preview_$id');
  }

  /// Akisla izlenen videonun tamamlanan baytlarini yerel onbellege yazar.
  static Future<void> storeDownloaded(
    String id,
    Uint8List bytes,
    DateTime expiresAt,
  ) => _rememberLocal(id, MediaPreview(bytes, expiresAt, diskCacheable: true));

  /// Gonderilen medyayi, indirilen medya ile ayni sifreli onbellege koyar.
  static Future<void> _rememberLocal(String id, MediaPreview item) async {
    try {
      final uid = CoupleService.uid;
      if (uid == null) return;
      final secret = await CoupleService.secret();
      final scope = '$uid:${sha256.convert(utf8.encode(secret ?? ''))}';
      if (_cacheScope != scope) {
        _cache.clear();
        _cacheScope = scope;
      }
      _cache.put('$scope/$id', item);
      await _writeDisk(scope, id, item);
    } catch (_) {}
  }

  static Future<File> _diskFile(String scope, String id) async {
    final root = await getApplicationSupportDirectory();
    final folder = sha256
        .convert(utf8.encode(scope))
        .toString()
        .substring(0, 24);
    return File('${root.path}/media_cache/$folder/$id.bin');
  }

  static Future<MediaPreview?> _readDisk(
    String scope,
    String id, {
    bool ignoreExpiry = false,
  }) async {
    try {
      final file = await _diskFile(scope, id);
      final meta = File('${file.path}.exp');
      if (!await file.exists() || !await meta.exists()) return null;
      final metadata = jsonDecode(await meta.readAsString());
      if (metadata is! Map ||
          metadata['version'] != 1 ||
          metadata['expiresAt'] is! int ||
          metadata['iv'] is! String) {
        await _dropDisk(
          scope,
          id,
        ); // Eski açık metin önbelleği de burada silinir.
        return null;
      }
      final expires = DateTime.fromMillisecondsSinceEpoch(
        metadata['expiresAt'] as int,
      );
      if (!ignoreExpiry && !expires.isAfter(DateTime.now())) {
        // Dosya silinmez: gonderen sureyi uzattiysa yeniden kullanilir.
        return null;
      }
      final key = await _diskEncryptionKey();
      final bytes = await compute(diskCacheCrypt, <String, Object>{
        'key': key.bytes,
        'iv': enc.IV.fromBase64(metadata['iv'] as String).bytes,
        'data': await file.readAsBytes(),
        'encrypt': false,
      });
      return MediaPreview(bytes, expires, diskCacheable: true);
    } catch (error, stack) {
      debugPrint(
        'Encrypted media cache read failed; removing damaged entry: $error\n$stack',
      );
      await _dropDisk(scope, id);
      return null;
    }
  }

  static Future<void> _writeDisk(
    String scope,
    String id,
    MediaPreview item,
  ) async {
    try {
      final file = await _diskFile(scope, id);
      await file.parent.create(recursive: true);
      final iv = enc.IV.fromSecureRandom(12);
      final encrypted = await compute(diskCacheCrypt, <String, Object>{
        'key': (await _diskEncryptionKey()).bytes,
        'iv': iv.bytes,
        'data': item.bytes,
        'encrypt': true,
      });
      await file.writeAsBytes(encrypted, flush: true);
      await File('${file.path}.exp').writeAsString(
        jsonEncode({
          'version': 1,
          'expiresAt': item.expiresAt.millisecondsSinceEpoch,
          'iv': iv.base64,
        }),
        flush: true,
      );
    } catch (error, stack) {
      debugPrint('Encrypted media cache write failed: $error\n$stack');
    }
  }

  static Future<void> _dropDisk(String scope, String id) async {
    try {
      final file = await _diskFile(scope, id);
      for (final f in [file, File('${file.path}.exp')]) {
        if (await f.exists()) await f.delete();
      }
    } catch (_) {}
  }

  /// Suresi yerelde dolmus ama gonderen tarafindan uzatilmis olabilecek bir
  /// kopyayi, tek kucuk sunucu okumasiyla yeniden gecerli kilar (yeniden
  /// indirmek yerine).
  static Future<MediaPreview?> _renewExpiredCopy(
    String scope,
    String id,
  ) async {
    try {
      final file = await _diskFile(scope, id);
      if (!await file.exists()) return null;
      final data =
          (await _collection
                  .doc(id)
                  .get(const GetOptions(source: Source.server))
                  .timeout(const Duration(seconds: 15)))
              .data();
      if (data == null || data['ready'] != true) {
        await _dropDisk(scope, id);
        return null;
      }
      final until = chatMediaExpiresAt(data);
      if (!until.isAfter(DateTime.now())) {
        await _dropDisk(scope, id);
        return null;
      }
      final item = await _readDisk(scope, id, ignoreExpiry: true);
      if (item == null) return null;
      final renewed = MediaPreview(item.bytes, until, diskCacheable: true);
      await _writeDisk(scope, id, renewed);
      return renewed;
    } catch (_) {
      return null;
    }
  }

  static final _prefetchQueue = <String>[];
  static final _prefetchSeen = <String>{};
  static bool _prefetching = false;

  /// Son mesajlardaki sesli mesaj ve belgeleri arka planda sirayla indirip
  /// sifreli olarak saklar; internet yokken de acilabilsinler. Fotograf ve
  /// video yalnizca dokununca iner. Suresi dolmuslar ve boyut sinirini
  /// asanlar atlanir.
  static void prefetchRecent(Iterable<String> texts) {
    for (final text in texts.take(200)) {
      if (!text.startsWith(mediaPrefix) || isViewOnce(text)) continue;
      String id;
      try {
        // Turu mesajdan bellidir; foto/video icin sunucuya hic sorulmaz.
        final kind =
            (jsonDecode(text.substring(mediaPrefix.length)) as Map)['kind'];
        if (kind == 'photo' || kind == 'video') continue;
        id = idFrom(text);
      } catch (_) {
        continue;
      }
      if (_prefetchSeen.add(id)) _prefetchQueue.add(id);
    }
    if (!_prefetching && _prefetchQueue.isNotEmpty) {
      unawaited(_runPrefetch());
    }
  }

  /// Yalnizca yan kayda (sure) bakar; dosyayi cozup bellege almaz.
  static Future<bool> _hasValidDiskCopy(String id) async {
    try {
      final uid = CoupleService.uid;
      if (uid == null) return false;
      final secret = await CoupleService.secret();
      final scope = '$uid:${sha256.convert(utf8.encode(secret ?? ''))}';
      final file = await _diskFile(scope, id);
      final meta = File('${file.path}.exp');
      if (!await file.exists() || !await meta.exists()) return false;
      final data = jsonDecode(await meta.readAsString());
      return data is Map &&
          data['expiresAt'] is int &&
          DateTime.fromMillisecondsSinceEpoch(
            data['expiresAt'] as int,
          ).isAfter(DateTime.now());
    } catch (_) {
      return false;
    }
  }

  static Future<bool> _metered() async {
    try {
      return await _networkChannel.invokeMethod<bool>('metered') ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> _runPrefetch() async {
    _prefetching = true;
    try {
      while (_prefetchQueue.isNotEmpty) {
        final id = _prefetchQueue.removeAt(0);
        try {
          if (await _hasValidDiskCopy(id)) continue;
          final data =
              (await _collection
                      .doc(id)
                      .get(const GetOptions(source: Source.server))
                      .timeout(const Duration(seconds: 20)))
                  .data();
          if (data == null ||
              data['ready'] != true ||
              data['size'] is! int ||
              !chatMediaExpiresAt(data).isAfter(DateTime.now())) {
            continue;
          }
          final limit = await _metered()
              ? kPrefetchMaxBytesMetered
              : kPrefetchMaxBytesUnmetered;
          if (!prefetchAllowed(
            kind: data['kind'] as String? ?? '',
            size: data['size'] as int,
            limit: limit,
          )) {
            continue;
          }
          await download(id);
        } catch (error) {
          // Ag yoksa kuyruk durur; sonraki sunucu yanitinda yeniden dener.
          if (isTransientError(error)) {
            _prefetchSeen.remove(id);
            for (final rest in _prefetchQueue) {
              _prefetchSeen.remove(rest);
            }
            _prefetchQueue.clear();
          }
        }
      }
    } finally {
      _prefetching = false;
    }
  }

  @visibleForTesting
  static bool prefetchAllowed({
    required String kind,
    required int size,
    required int limit,
  }) {
    if (size < 1 || size > limit) return false;
    return const ['audio', 'file'].contains(kind);
  }

  /// Silinen veya gizlenen bir ekin yerel kopyasini (tam dosya ve onizleme)
  /// hemen kaldirir.
  static Future<void> forget(String id) async {
    try {
      final uid = CoupleService.uid;
      if (uid == null) return;
      final secret = await CoupleService.secret();
      final scope = '$uid:${sha256.convert(utf8.encode(secret ?? ''))}';
      _cache.remove('$scope/$id');
      _cache.remove('$uid:${sha256.convert(utf8.encode(''))}:preview/$id');
      _cache.remove('$scope:preview/$id');
      await _dropDisk(scope, id);
      await _dropDisk(scope, 'preview_$id');
    } catch (_) {}
  }

  static final _cache = MediaMemoryCache();
  static final _pending = <String, Future<MediaPreview>>{};
  static final _pendingPreviews = <String, Future<MediaPreview?>>{};
  static String? _cacheScope;
  static void clearCache() {
    _cache.clear();
    _cacheScope = null;
  }

  static Future<MediaPreview> _download(
    String id, {
    void Function(double)? onProgress,
  }) async {
    await CoupleService.ensureReady();
    final ref = _collection.doc(id);
    final data =
        (await ref
                .get(const GetOptions(source: Source.server))
                .timeout(const Duration(seconds: 30)))
            .data();
    if (data == null ||
        data['ready'] != true ||
        !chatMediaExpiresAt(data).isAfter(DateTime.now())) {
      throw Exception('Dosyanın erişim süresi dolmuş.');
    }
    final size = data['size'] as int;
    final count = data['chunks'] as int;
    if (size < 1 ||
        size > chatAttachmentLimit(data['kind'] as String) ||
        count != (size / mediaChunkBytes).ceil()) {
      throw Exception('Geçersiz dosya boyutu.');
    }
    final cid = data['coupleId'] as String?;
    final secret = cid == null ? null : await CoupleService.secret();
    if (cid != null &&
        (await CoupleService.coupleId() != cid || secret == null)) {
      throw Exception('Gizli kelimeyle bağlantı gerekli.');
    }
    final builder = BytesBuilder(copy: false);
    // Dokunulunca veya internetsiz kullanim icin arka planda (bkz.
    // [prefetchRecent]) indirilir.
    for (var start = 0; start < count; start += 48) {
      final batches = await Future.wait([
        for (
          var group = start;
          group < count && group < start + 48;
          group += 16
        )
          decodedChunks(
            id,
            group,
            (count - group).clamp(0, 16),
            secret: secret,
          ),
      ]);
      for (final batch in batches) {
        for (final bytes in batch) {
          builder.add(bytes);
          if (builder.length > size) throw Exception('Geçersiz dosya.');
        }
        onProgress?.call(builder.length / size);
      }
    }
    final bytes = builder.takeBytes();
    if (bytes.length != size) throw Exception('Dosya eksik.');
    return MediaPreview(
      bytes,
      chatMediaExpiresAt(data),
      // Sesli mesajlar da saklanir: internetsiz de dinlenebilsin. Anlik
      // cekimler de saklanir, ikinci kez indirilmesin. Bir kez acilanlar bu
      // yoldan gecmez (bkz. [downloadViewOnce]).
      diskCacheable: const [
        'photo',
        'video',
        'file',
        'audio',
      ].contains(data['kind']),
    );
  }

  static Future<List<Uint8List>> decodedChunks(
    String id,
    int start,
    int count, {
    String? secret,
    Future<void>? abort,
  }) async {
    if (count < 1 || count > 16 || start < 0) {
      throw const FormatException('Geçersiz medya aralığı.');
    }
    final paths = [
      for (var i = start; i < start + count; i++) 'chatMedia/$id/chunks/$i',
    ];
    final binary = await readOracleMediaChunks(paths, abort: abort);
    final docs =
        binary ??
        await Future.wait<Map<String, dynamic>?>([
          for (final path in paths)
            FirebaseFirestore.instance
                .doc(path)
                .get(const GetOptions(source: Source.server))
                .then((doc) => doc.data()),
        ]);
    final encoded = <Map<String, dynamic>>[];
    for (final chunk in docs) {
      if (chunk == null) throw Exception('Dosya parçası eksik.');
      encoded.add({
        'bytes': (chunk['bytes'] as Blob).bytes,
        'iv': (chunk['iv'] as Blob?)?.bytes,
      });
    }
    return secret == null
        ? [for (final chunk in encoded) chunk['bytes'] as Uint8List]
        : await compute(decodeMediaBatch, {
            'chunks': encoded,
            'secret': secret,
          });
  }

  static Future<MediaPreview?> preview(String id) async {
    await CoupleService.ensureReady();
    final uid = CoupleService.uid;
    if (uid == null) return null;
    final pendingKey = '$uid/$id';
    final pending = _pendingPreviews.putIfAbsent(
      pendingKey,
      () => _loadPreview(id, uid),
    );
    try {
      return await pending;
    } finally {
      if (identical(_pendingPreviews[pendingKey], pending)) {
        _pendingPreviews.remove(pendingKey);
      }
    }
  }

  static Future<MediaPreview?> _loadPreview(String id, String uid) async {
    // Onizleme de sifreli olarak telefonda saklanir; sohbet her acildiginda
    // sunucudan yeniden okunmaz.
    final diskScope =
        '$uid:${sha256.convert(utf8.encode(await CoupleService.secret() ?? ''))}';
    final local = await _readDisk(diskScope, 'preview_$id');
    if (local != null) return local;
    final ref = _collection.doc(id);
    final data = (await ref.get(
      const GetOptions(source: Source.server),
    )).data();
    if (data == null || data['ready'] != true || data['kind'] != 'photo') {
      return null;
    }
    final expires = chatMediaExpiresAt(data);
    if (!expires.isAfter(DateTime.now())) return null;
    final cid = data['coupleId'] as String?;
    final secret = cid == null ? null : await CoupleService.secret();
    if (cid != null &&
        (await CoupleService.coupleId() != cid || secret == null)) {
      return null;
    }
    if (uid != CoupleService.uid) return null;
    final key = '$uid:${sha256.convert(utf8.encode(secret ?? ''))}:preview/$id';
    final cached = _cache.get(key);
    if (cached != null) return cached;
    final thumbnail =
        (await ref
                .collection('preview')
                .doc('image')
                .get(const GetOptions(source: Source.server)))
            .data();
    if (thumbnail == null) return null;
    final decoded = await compute(transformMediaChunk, {
      'bytes': (thumbnail['bytes'] as Blob).bytes,
      'secret': secret,
      'decrypt': true,
      'iv': (thumbnail['iv'] as Blob?)?.bytes,
    });
    if (uid != CoupleService.uid ||
        (cid != null && await CoupleService.secret() != secret)) {
      return null;
    }
    final result = MediaPreview(decoded['bytes'] as Uint8List, expires);
    _cache.put(key, result);
    await _writeDisk(diskScope, 'preview_$id', result);
    return result;
  }

  /// Sunucudan erisimi dogrular. Internet yokken (gecici ag hatasi) suresi
  /// dolmamis yerel kopya varsa oynatmayi engellemez; silinen ekler mesaj
  /// akisinda zaten yerelden de kaldirilir.
  static Future<void> checkAccess(String id) async {
    try {
      await _checkAccessOnline(id);
    } catch (error) {
      if (isTransientError(error) && await cachedItem(id) != null) return;
      rethrow;
    }
  }

  static Future<void> _checkAccessOnline(String id) async {
    await CoupleService.ensureReady();
    final data =
        (await _collection
                .doc(id)
                .get(const GetOptions(source: Source.server))
                .timeout(const Duration(seconds: 30)))
            .data();
    if (data == null ||
        data['ready'] != true ||
        !chatMediaExpiresAt(data).isAfter(DateTime.now())) {
      throw Exception('Dosyanın erişim süresi dolmuş.');
    }
    final cid = data['coupleId'] as String?;
    if (cid != null &&
        (await CoupleService.coupleId() != cid ||
            await CoupleService.secret() == null)) {
      throw Exception('Gizli kelimeyle bağlantı gerekli.');
    }
    final chat = await FirebaseFirestore.instance
        .collection(cid == null ? 'chats' : 'couples')
        .doc(cid ?? data['chatId'] as String)
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 30));
    if (!List<String>.from(
      chat.data()?['members'] ?? [],
    ).contains(CoupleService.uid)) {
      throw Exception('Bu sohbete erişilemiyor.');
    }
  }

  /// Bir kez acilan fotografin durumu (sunucudaki kayit).
  static Stream<Map<String, dynamic>?> watch(String id) =>
      _collection.doc(id).snapshots().map((doc) => doc.data());

  /// Acilis damgasini yazar. Sunucu ikinci damgayi reddeder; damga olmadan
  /// parcalar okunamaz.
  static Future<void> claimViewOnce(String id) async {
    await CoupleService.ensureReady();
    final uid = CoupleService.uid;
    await FirebaseFirestore.instance.runTransaction((tx) async {
      final ref = _collection.doc(id);
      final data = (await tx.get(ref)).data();
      if (data == null || data['ready'] != true) {
        throw Exception('Fotoğraf artık yok.');
      }
      if (data['owner'] == uid || (data['opened'] as Map?)?[uid] != null) {
        throw Exception('Bu fotoğraf zaten açıldı.');
      }
      tx.update(ref, {'opened.$uid': FieldValue.serverTimestamp()});
    });
  }

  /// Yalnizca bellege indirir: bellek ve disk onbellegine yazmaz. Sonra
  /// sunucudaki parcalari siler (grupta son alici acinca silinebilir).
  static Future<Uint8List> downloadViewOnce(String id) async {
    final data = await expiryInfo(id);
    final count = data['chunks'] as int;
    final builder = BytesBuilder(copy: false);
    for (var start = 0; start < count; start += 16) {
      for (final part in await decodedChunks(
        id,
        start,
        (count - start).clamp(0, 16),
      )) {
        builder.add(part);
      }
    }
    final bytes = builder.takeBytes();
    if (bytes.length != data['size']) throw Exception('Dosya eksik.');
    try {
      final batch = FirebaseFirestore.instance.batch();
      for (var i = 0; i < count; i++) {
        batch.delete(_collection.doc(id).collection('chunks').doc('$i'));
      }
      await batch.commit();
    } catch (_) {
      // Erisim sunucuda 2 dakika sonra zaten kapanir.
    }
    return bytes;
  }

  static Future<Map<String, dynamic>> expiryInfo(String id) async {
    await CoupleService.ensureReady();
    final data =
        (await _collection.doc(id).get(const GetOptions(source: Source.server)))
            .data();
    if (data == null) throw Exception('Bu dosya artık sunucuda bulunmuyor.');
    return data;
  }

  static Future<void> extendUntil(String id, DateTime until) async {
    await CoupleService.ensureReady();
    final uid = CoupleService.uid;
    final db = FirebaseFirestore.instance;
    final requests = await db
        .collection('mediaDownloadRequests')
        .where('ownerUid', isEqualTo: uid)
        .where('mediaId', isEqualTo: id)
        .limit(450)
        .get();
    await db.runTransaction((tx) async {
      final ref = _collection.doc(id);
      final data = (await tx.get(ref)).data();
      if (data == null || data['ready'] != true) {
        throw Exception('Dosya artık mevcut değil.');
      }
      if (data['owner'] != uid) {
        throw Exception('Süreyi yalnızca dosyayı gönderen uzatabilir.');
      }
      if (!chatMediaExpiresAt(data).isAfter(DateTime.now())) {
        throw Exception(
          'Dosyanın süresi dolmuş. Silinmeden önce süreyi uzatmalısın.',
        );
      }
      if (!until.isAfter(chatMediaExpiresAt(data))) {
        throw Exception('Mevcut süreden daha ileri bir tarih seç.');
      }
      tx.update(ref, {'expiresAt': Timestamp.fromDate(until)});
      for (final request in requests.docs) {
        tx.update(request.reference, {'expiresAt': Timestamp.fromDate(until)});
      }
    });
    // Yerel kopya silinmez; yalnizca suresi ileri alinir.
    final local = await cachedDownload(id);
    if (local != null) {
      await _rememberLocal(id, MediaPreview(local, until, diskCacheable: true));
    }
  }

  /// Sunucu kuralları bu alanı yalnızca gönderene değiştirtir.
  static Future<void> setDownloadable(String id, bool value) async {
    await CoupleService.ensureReady();
    await _collection.doc(id).update({'downloadable': value});
  }

  static Future<void> remove(String id, {bool explicitly = false}) async {
    final ref = _collection.doc(id);
    final data = (await ref.get(
      const GetOptions(source: Source.server),
    )).data();
    if (data == null) return;
    if (explicitly &&
        ['photo', 'video', 'audio', 'file'].contains(data['kind']) &&
        data['owner'] == CoupleService.uid) {
      await ref.update({'deleteRequestedAt': FieldValue.serverTimestamp()});
    }
    final count = data['chunks'] as int;
    if (count < 1 || count > (maxChatVideoBytes / mediaChunkBytes).ceil()) {
      throw Exception(
        'Dosyanın parça bilgileri geçersiz. Yeniden göndermeyi dene.',
      );
    }
    final batch = FirebaseFirestore.instance.batch();
    batch.delete(ref.collection('preview').doc('image'));
    for (var i = 0; i < count; i++) {
      batch.delete(ref.collection('chunks').doc('$i'));
    }
    batch.delete(ref);
    await batch.commit();
    await forget(id);
  }

  static Future<void> cleanupExpired() async {
    await _cleanupExpiredDiskCache();
    await CoupleService.ensureReady();
    final db = FirebaseFirestore.instance;
    final conversations = await db
        .collection('chats')
        .where('members', arrayContains: CoupleService.uid)
        .get();
    final queries = <Query<Map<String, dynamic>>>[
      _collection.where('owner', isEqualTo: CoupleService.uid),
      for (final chat in conversations.docs)
        _collection.where('chatId', isEqualTo: chat.id),
    ];
    final cid = await CoupleService.coupleId();
    if (cid != null) queries.add(_collection.where('coupleId', isEqualTo: cid));
    final cutoff = DateTime.now().subtract(chatMediaLifetime);
    // Consent records contain no media bytes and share the attachment retention.
    for (final role in ['ownerUid', 'requesterUid']) {
      try {
        final requests = await db
            .collection('mediaDownloadRequests')
            .where(role, isEqualTo: CoupleService.uid)
            .get();
        for (final request in requests.docs) {
          final date = request.data()['expiresAt'];
          if (date is Timestamp && !date.toDate().isAfter(DateTime.now())) {
            await request.reference.delete();
          }
        }
      } on FirebaseException catch (error) {
        if (error.code != 'permission-denied') rethrow;
      }
    }
    final ids = <String>{};
    for (final query in queries) {
      // Metadata only; no video bytes downloaded during cleanup.
      for (final doc in (await query.get()).docs) {
        final created = doc.data()['createdAt'];
        if (created is Timestamp &&
            chatAttachmentExpired(
              doc.data()['kind'] as String,
              created.toDate(),
              DateTime.now(),
              expiresAt: (doc.data()['expiresAt'] as Timestamp?)?.toDate(),
            )) {
          ids.add(doc.id);
        }
      }
    }
    for (final id in ids) {
      try {
        await remove(id);
      } on FirebaseException catch (error) {
        // Older clients and a changed retention policy must not stop other cleanup.
        if (error.code != 'permission-denied' && error.code != 'not-found') {
          rethrow;
        }
      }
    }
    final folder = await getTemporaryDirectory();
    await for (final entity in folder.list(followLinks: false)) {
      if (entity is File &&
          entity.uri.pathSegments.last.startsWith('neural_media_')) {
        if ((await entity.stat()).modified.isBefore(cutoff)) {
          await entity.delete();
        }
      }
    }
  }

  static Future<void> _cleanupExpiredDiskCache() async {
    try {
      final root = await getApplicationSupportDirectory();
      final cache = Directory('${root.path}/media_cache');
      if (!await cache.exists()) return;
      await for (final entity in cache.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File || !entity.path.endsWith('.exp')) continue;
        final media = File(entity.path.substring(0, entity.path.length - 4));
        var expiredOrInvalid = false;
        try {
          final metadata = jsonDecode(await entity.readAsString());
          expiredOrInvalid =
              metadata is! Map ||
              metadata['version'] != 1 ||
              metadata['expiresAt'] is! int ||
              (metadata['expiresAt'] as int) <=
                  DateTime.now().millisecondsSinceEpoch;
        } catch (_) {
          expiredOrInvalid = true;
        }
        if (expiredOrInvalid) {
          if (await media.exists()) await media.delete();
          await entity.delete();
        }
      }
      await for (final entity in cache.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is File && entity.path.endsWith('.bin')) {
          final metadata = File('${entity.path}.exp');
          if (!await metadata.exists()) await entity.delete();
        }
      }
    } catch (error, stack) {
      debugPrint('Expired local media cleanup failed: $error\n$stack');
    }
  }
}
