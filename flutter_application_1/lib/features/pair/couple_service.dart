// Eşleşmeyi, ortak veriyi ve günün sorusu kaydını yönetir.
import '../../core/utils/date_format.dart';
import '../../core/utils/open_stream.dart';
import '../../core/utils/refresh_stream.dart';
import '../../core/utils/user_errors.dart';
import '../../core/data/oracle_firestore_bridge.dart';
import 'hidden_vault_cache.dart';
import '../study/course_expiry.dart';
import '../media/photo_reminder.dart';
import '../study/course_offline.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crypto/crypto.dart';
import 'package:encrypt/encrypt.dart' as enc;

Map<String, String?> decodeLetterBatch(Map<String, dynamic> payload) {
  final result = <String, String?>{};
  for (final entry in (payload['ciphers'] as Map<String, dynamic>).entries) {
    try {
      result[entry.key] = CoupleService._decrypt(
        entry.value as String,
        payload['secret'] as String,
      );
    } catch (_) {
      result[entry.key] = null;
    }
  }
  return result;
}

/// A live chat decodes only new/edited messages, not its entire recent history
/// again for every message, receipt or reaction update.
class LetterDecodeCache {
  final Future<Map<String, String?>> Function(Map<String, dynamic>) worker;
  final _ciphers = <String, String>{};
  final _decoded = <String, String?>{};
  String? _secret;
  LetterDecodeCache({
    Future<Map<String, String?>> Function(Map<String, dynamic>)? worker,
  }) : worker = worker ?? ((payload) => compute(decodeLetterBatch, payload));

  Future<Map<String, String?>> decode(
    String secret,
    Map<String, String> ciphers,
  ) async {
    if (_secret != secret) {
      _ciphers.clear();
      _decoded.clear();
      _secret = secret;
    }
    _ciphers.removeWhere((id, _) => !ciphers.containsKey(id));
    _decoded.removeWhere((id, _) => !ciphers.containsKey(id));
    final changed = {
      for (final entry in ciphers.entries)
        if (_ciphers[entry.key] != entry.value) entry.key: entry.value,
    };
    if (changed.isNotEmpty) {
      final result = await worker({'secret': secret, 'ciphers': changed});
      _ciphers.addAll(changed);
      _decoded.addAll(result);
    }
    return Map.of(_decoded);
  }
}

// Native compute runs large AES/base64 conversions off the UI thread.
Map<String, Uint8List?> decodePrivateImageBatch(Map<String, dynamic> payload) {
  final secret = payload['secret'] as String;
  final result = <String, Uint8List?>{};
  for (final entry in (payload['images'] as Map<String, dynamic>).entries) {
    try {
      result[entry.key] = base64Decode(
        CoupleService._decrypt(entry.value as String, secret),
      );
    } catch (_) {
      result[entry.key] = null;
    }
  }
  return result;
}

final Map<String, Map<String, Object?>> _timelineImageDecodeCache = {};
String? _timelineImageDecodeSecret;

Future<Map<String, Uint8List?>> decodeTimelineImagesCached(
  QuerySnapshot<Map<String, dynamic>> snapshot,
  String coupleId,
  String secret,
) async {
  final secretHash = sha256.convert(utf8.encode(secret)).toString();
  if (_timelineImageDecodeSecret != secretHash) {
    _timelineImageDecodeCache.clear();
    _timelineImageDecodeSecret = secretHash;
  }
  final ciphers = <String, String>{
    for (final doc in snapshot.docs)
      if (doc.data()['img'] is String)
        '$coupleId/${doc.id}': doc.data()['img'] as String,
  };
  final changed = <String, String>{};
  for (final entry in ciphers.entries) {
    if (_timelineImageDecodeCache[entry.key]?['cipher'] != entry.value) {
      changed[entry.key] = entry.value;
    }
  }
  if (changed.isNotEmpty) {
    final decoded = await compute(decodePrivateImageBatch, {
      'secret': secret,
      'images': changed,
    });
    for (final entry in changed.entries) {
      _timelineImageDecodeCache[entry.key] = {
        'cipher': entry.value,
        'bytes': decoded[entry.key],
      };
    }
  }
  for (final id in _timelineImageDecodeCache.keys.toList()) {
    if (!ciphers.containsKey(id) && _timelineImageDecodeCache.length > 120) {
      _timelineImageDecodeCache.remove(id);
    }
  }
  return {
    for (final doc in snapshot.docs)
      doc.id:
          _timelineImageDecodeCache['$coupleId/${doc.id}']?['bytes']
              as Uint8List?,
  };
}

/// İki telefonu eşleştiren, mektupları uçtan uca şifreleyip Firebase üzerinden
/// senkronlayan servis.
///
/// Gizlilik modeli:
/// - Eşleşme kodu (6 hane) sadece "hangi çift" olduğunu bulmaya yarar.
/// - Asıl güvenlik "gizli kelime"den gelir: iki taraf aynı kelimeyi girer,
///   bu kelime SUNUCUYA HİÇ GİTMEZ, sadece cihazda saklanır.
/// - Mektup metni bu kelimeden türetilen anahtarla şifrelenir. Firebase yalnızca
///   şifreli metni ve açılış tarihini görür; içeriği okuyamaz.
class CoupleService {
  /// Reuse the pair's existing cipher format for separately scoped features.
  static String encodePrivateText(String text, String secret) =>
      _encrypt(text, secret);
  static String decodePrivateText(String text, String secret) =>
      _decrypt(text, secret);
  static Future<void> editLetter(String id, String text) async {
    final ref = await _coupleRef();
    final word = await secret();
    if (ref == null || word == null) throw Exception('Bağ bulunamadı.');
    final doc = ref.collection('letters').doc(id);
    if ((await doc.get()).data()?['from'] != uid) {
      throw Exception('Yalnızca kendi mesajını düzenleyebilirsin.');
    }
    await doc.update({
      'cipher': _encrypt(text, word),
      'editedAt': FieldValue.serverTimestamp(),
    });
  }

  static Future<void> reactLetter(
    String id,
    String emoji,
    String? current,
  ) async {
    final ref = await _coupleRef();
    if (ref == null) throw Exception('Bağ bulunamadı.');
    await ref.collection('letters').doc(id).update({
      'reactions.$uid': current == emoji ? FieldValue.delete() : emoji,
    });
  }

  static FirebaseFirestore get _db => FirebaseFirestore.instance;

  static Future<Map<String, Uint8List?>> _decodeImages(
    QuerySnapshot<Map<String, dynamic>> snapshot,
    String secret,
  ) => compute(decodePrivateImageBatch, {
    'secret': secret,
    'images': {
      for (final document in snapshot.docs) document.id: document.data()['img'],
    },
  });

  /// Firebase henüz başlatılmadıysa null döner (açılışın ilk anları).
  static String? get uid {
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  static const String _kCoupleId = 'couple_id';
  static const String _kSecret = 'couple_secret';

  // ── Eşleşme durumu ─────────────────────────────────────────
  static Future<String?> coupleId() async =>
      (await SharedPreferences.getInstance()).getString(_kCoupleId);

  static Future<String?> secret() async =>
      (await SharedPreferences.getInstance()).getString(_kSecret);

  static Future<bool> isPaired() async => (await coupleId()) != null;

  static Future<void> _saveLocal(String coupleId, String secret) async {
    clearStreamCache();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kCoupleId, coupleId);
    await prefs.setString(_kSecret, secret);
  }

  /// Bu cihazda eşleşmeyi kaldırır (sunucudaki veriyi silmez).
  static Future<void> unpairLocal() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kCoupleId);
    await prefs.remove(_kSecret);
    clearStreamCache();
    await HiddenVaultCache.clearAll();
    await CourseOffline.clearAll();
    await CourseExpiry.clear();
    await PhotoReminder.clear();
  }

  /// Ortak alanda benden başka üye var mı (sunucudaki 027 ile aynı kural).
  @visibleForTesting
  static bool othersRemain(Object? members, String me) =>
      members is List && members.any((member) => member != me);

  static Future<void> severPair() async {
    await ensureReady().timeout(const Duration(seconds: 12));
    final cid = await coupleId();
    final sec = await secret();
    final me = uid;
    if (cid == null) return;
    if (me == null) throw Exception('$kServerUnreachable.');
    final couple = _db.collection('couples').doc(cid);
    // Eski önbellek "tek üyeyim" diyebilir; karar yalnızca sunucu yanıtıyla.
    final current = await couple
        .get(const GetOptions(source: Source.server))
        .timeout(const Duration(seconds: 12));
    if (othersRemain(current.data()?['members'], me)) {
      await couple.update({
        'members': FieldValue.arrayRemove([me]),
      });
      await unpairLocal();
      return;
    }
    final invites = await _db
        .collection('invites')
        .where('coupleId', isEqualTo: cid)
        .get();
    final batch = _db.batch();
    final seen = <String>{};
    for (final invite in invites.docs) {
      seen.add(invite.id);
      batch.delete(invite.reference);
    }
    if (sec != null && !seen.contains(_loginId(sec))) {
      batch.delete(_db.collection('invites').doc(_loginId(sec)));
    }
    batch.delete(couple);
    await batch.commit();
    await unpairLocal();
  }

  // ── Oturum hazırlığı ───────────────────────────────────────
  // Firebase başlatma ve anonim oturum açma ağ ister; uygulama açılışı bunu
  // beklemez (yoksa açılış ekranında takılır). Ama Firestore'a oturum AÇILMADAN
  // bağlanılırsa sunucu dinlemeyi reddeder: istemci önce önbellekteki eski
  // kayıtları gösterir, ret cevabı gelince liste hata verip kaybolur.
  // Bu yüzden Firestore'a dokunan her yol önce buradan geçip oturumu bekler.

  static Future<void>? _readyFuture;
  static bool _preparing = false;

  /// Firebase başlatılana ve oturum açılana kadar bekler.
  static Future<void> ensureReady({
    bool allowAnonymousOnRestoreFailure = false,
  }) {
    final mevcut = _readyFuture;
    if (mevcut != null) return mevcut;

    _preparing = true;
    final f = _prepare(
      allowAnonymousOnRestoreFailure: allowAnonymousOnRestoreFailure,
    ).whenComplete(() => _preparing = false);
    _readyFuture = f;
    // Başarısız olursa (internet yok) önbellekte kalmasın; sonraki deneme
    // sıfırdan başlasın.
    f.catchError((Object _) {
      if (identical(_readyFuture, f)) _readyFuture = null;
    });
    return f;
  }

  /// "Tekrar dene" için: bir sonraki istekte bağlantı sıfırdan kurulsun.
  /// Hazırlık hâlâ sürüyorsa dokunma — yoksa ikinci bir oturum açma başlar.
  static void resetConnection() {
    if (!_preparing) _readyFuture = null;
  }

  static Future<void> _prepare({
    required bool allowAnonymousOnRestoreFailure,
  }) async {
    await ensureOracleBridge();
    final auth = FirebaseAuth.instance;
    if (auth.currentUser != null) return;

    final prefs = await SharedPreferences.getInstance();
    final expectedUid = prefs.getString('my_uid');
    final hasSavedPair = await coupleId() != null;

    // Chat-only accounts also need their persisted identity restored before
    // creating a new anonymous account, otherwise their contacts disappear.
    final restored = await auth.authStateChanges().first.timeout(
      Duration(seconds: expectedUid != null || hasSavedPair ? 12 : 5),
      onTimeout: () => auth.currentUser,
    );
    if (restored != null) return;

    // Eşleşme kayıtlıysa bu cihazın zaten bir hesabı var; oturumun diskten
    // yüklenmesini bekle. Beklemezsek yeni bir anonim hesap açılır: çift
    // fazladan bir üye kazanır ve eski hesabın yazdıkları "eşten gelmiş"
    // sayılmaz olur.
    if (expectedUid != null || hasSavedPair) {
      for (int i = 0; i < 40 && auth.currentUser == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      if (auth.currentUser != null) return;
      // Normal chat startup must not replace a saved identity with an
      // anonymous UID. Explicit account login may use a temporary session to
      // resolve the entered username/email before replacing it with that user.
      if (!allowAnonymousOnRestoreFailure) {
        throw StateError(
          'Kayıtlı hesap oturumu geri yüklenemedi. İnterneti kontrol edip tekrar dene.',
        );
      }
    }

    // Zayıf bağlantıda ilk deneme sık sık düşüyor — kısa aralıklarla tekrarla.
    Object? sonHata;
    for (int deneme = 0; deneme < 3; deneme++) {
      try {
        await auth.signInAnonymously();
        return;
      } catch (e) {
        sonHata = e;
        // Oturum bu arada başka bir yerden açılmış olabilir.
        if (auth.currentUser != null) return;
        await Future<void>.delayed(Duration(seconds: 1 << deneme));
      }
    }
    throw Exception('Bağlantı kurulamadı: $sonHata');
  }

  /// Sekmelerin son gördüğü içerik. Bir sekmeye tekrar girildiğinde liste
  /// anında görünsün diye tutulur (yoksa her girişte dönen çark beklenirdi).
  static final Map<String, Object?> _sonDeger = {};

  /// Oturum açılana kadar bekletip sonra asıl akışı yayan sarmalayıcı.
  /// Böylece ekranlar "yetkisiz dinleyici" hatası yerine dönen çarkı görür.
  ///
  /// [cacheKey] verilirse: akış önce EN SON bilinen içeriği yayar, ardından
  /// sunucudan geleni. Böylece sekmeler ilk açılıştan sonra anında açılır;
  /// tazelenme arka planda sessizce olur.
  static Stream<T> _gated<T>(String? cacheKey, Stream<T> Function() build) {
    final cached = cacheKey == null ? null : _sonDeger[cacheKey];
    return openStreamAfter<T>(
      () async {
        await ensureReady();
        // Üyelik onarımı akışı bekletmez; arka planda sessizce yapılır.
        unawaited(_repairMembership());
      },
      () => build().map((value) {
        if (cacheKey != null) _sonDeger[cacheKey] = value;
        return value;
      }),
      initial: cached is T ? cached : null,
      message: 'Kayıtlar yüklenemedi.',
    );
  }

  static String? _repairedFor;

  /// Bu cihazın kayıtlı gizli kelimesiyle üyeliği oturum başına bir kez doğrular.
  /// Üyelik eksikse ortak alan boş görünür; kelimenin kanıtı (joinProof) ile
  /// kendi uid'ini yeniden ekler. Hata sessizce geçilir, kimlik değişmez.
  static Future<void> _repairMembership() async {
    try {
      final cid = await coupleId();
      final word = await secret();
      final me = uid;
      if (cid == null || word == null || me == null) return;
      final key = '$me|$cid';
      if (_repairedFor == key) return;
      final snapshot = await _db
          .collection('couples')
          .doc(cid)
          .get()
          .timeout(const Duration(seconds: 10));
      final members = snapshot.data()?['members'];
      if (!(snapshot.exists && members is List && members.contains(me))) {
        // Katılım kalıcı kuyruğa yazılır; sunucu gecikirse arka planda tamamlanır.
        await _db
            .collection('couples')
            .doc(cid)
            .update({
              'members': FieldValue.arrayUnion([me]),
              'joinProof': _secretCheck(word),
            })
            .timeout(const Duration(seconds: 10), onTimeout: () {});
      }
      _repairedFor = key;
    } catch (_) {
      /* Bir sonraki akış açılışında yeniden denenir. */
    }
  }

  /// Eşleşme kaldırılınca/değişince önbellek başka çifte sızmasın.
  static void clearStreamCache() => _sonDeger.clear();

  /// Eşleşilen çiftin Firestore kökü; oturumun açılmasını bekler.
  /// Eşleşme yoksa null döner.
  static Future<DocumentReference<Map<String, dynamic>>?> _coupleRef() async {
    final cid = await coupleId();
    if (cid == null) return null;
    await ensureReady().timeout(const Duration(seconds: 12));
    return _db.collection('couples').doc(cid);
  }

  // ── Şifreleme ──────────────────────────────────────────────
  static enc.Encrypter _encrypter(String secret) {
    final keyBytes = sha256.convert(utf8.encode(secret)).bytes;
    final key = enc.Key(Uint8List.fromList(keyBytes));
    return enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc));
  }

  static enc.IV _randomIv() {
    final r = Random.secure();
    return enc.IV(
      Uint8List.fromList(List<int>.generate(16, (_) => r.nextInt(256))),
    );
  }

  static String _encrypt(String plain, String secret) {
    final iv = _randomIv();
    final e = _encrypter(secret).encrypt(plain, iv: iv);
    return '${iv.base64}:${e.base64}';
  }

  static String _decrypt(String stored, String secret) {
    final parts = stored.split(':');
    final iv = enc.IV.fromBase64(parts[0]);
    return _encrypter(secret).decrypt64(parts[1], iv: iv);
  }

  /// Gizli kelimenin doğruluğunu kanıtlamak için (kelimenin kendisi değil).
  static String _secretCheck(String secret) =>
      sha256.convert(utf8.encode('check::$secret')).toString();

  static String _sixDigitCode() {
    final r = Random.secure();
    return List<int>.generate(6, (_) => r.nextInt(10)).join();
  }

  static String _loginId(String word) => 'secret-${_secretCheck(word)}';

  /// Mevcut eşleşmeleri yeni giriş akışına taşır; içerikleri değiştirmez.
  static Future<void> enableSecretLogin() async {
    final cid = await coupleId();
    final word = await secret();
    if (cid == null || word == null) return;
    // Kayit bir kez dogrulandiysa her acilista sunucuya yeniden sorulmaz.
    final prefs = await SharedPreferences.getInstance();
    final marker = 'secret_login_ok_${_loginId(word)}';
    if (prefs.getString(marker) == cid) return;
    await ensureReady();
    await _registerSecretLogin(cid, word);
    await prefs.setString(marker, cid);
  }

  static Future<void> _registerSecretLogin(String cid, String word) async {
    final ref = _db.collection('invites').doc(_loginId(word));
    final existing = await ref.get();
    final current = existing.data()?['coupleId'];
    if (current == cid) return;
    if (existing.exists && current != null) {
      throw Exception('Bu gizli kelime başka bir bağda kullanılıyor.');
    }
    await ref.set({'coupleId': cid});
  }

  /// Sunucuya ulaşılamıyorken eski "yok" yanıtı "eşleşme yok" sayılmaz.
  static Future<DocumentSnapshot<Map<String, dynamic>>> _lookupInvite(
    String id,
  ) async {
    try {
      final found = await _db
          .collection('invites')
          .doc(id)
          .get()
          .timeout(const Duration(seconds: 25));
      if (found.exists || !found.metadata.isFromCache) return found;
    } catch (error) {
      if (!isServerUnreachable(error)) rethrow;
    }
    throw Exception('$kServerUnreachable.');
  }

  static Future<void> signInWithSecret(String word) async {
    if (word.isEmpty) throw Exception('Gizli kelimeyi gir.');
    await ensureReady().timeout(const Duration(seconds: 25));
    final login = await _lookupInvite(_loginId(word));
    if (!login.exists) {
      throw Exception(
        'Gizli kelime bulunamadı. Kelimeyi kontrol edip tekrar dene.',
      );
    }
    final cid = login.data()?['coupleId'];
    if (cid is! String || cid.isEmpty) {
      throw Exception(
        'Gizli kelime bulunamadı. Kelimeyi kontrol edip tekrar dene.',
      );
    }
    final me = uid;
    if (me == null) {
      throw Exception(
        'Bağlantı kurulamadı. İnternetini kontrol edip tekrar dene.',
      );
    }
    // Kelime doğrulanınca bağ bu cihazda hemen açılır. Üyelik yazısı
    // gecikirse ekran geri atılmaz; katılım arka planda tamamlanır.
    await _saveLocal(cid, word);
    unawaited(() async {
      try {
        await _db
            .collection('couples')
            .doc(cid)
            .update({
              'members': FieldValue.arrayUnion([me]),
              'joinProof': _secretCheck(word),
            })
            .timeout(const Duration(seconds: 20));
      } catch (_) {}
    }());
  }

  // ── Eşleşme ────────────────────────────────────────────────
  /// Yeni bir çift oluşturur, davet kodunu döndürür.
  static Future<String> createCouple(String secretWord) async {
    await ensureReady().timeout(const Duration(seconds: 12));
    final u = uid;
    if (u == null) throw Exception('Bağlantı yok');

    final coupleRef = _db.collection('couples').doc();
    final code = _sixDigitCode();

    final loginRef = _db.collection('invites').doc(_loginId(secretWord));
    await _db
        .runTransaction((tx) async {
          final existing = await tx.get(loginRef);
          if (existing.exists) {
            throw Exception(
              'Bu gizli kelime kullanılıyor. Gizli kelime ile giriş yap.',
            );
          }
          tx.set(coupleRef, {
            'members': [u],
            'secretCheck': _secretCheck(secretWord),
            'createdAt': FieldValue.serverTimestamp(),
          });
          tx.set(_db.collection('invites').doc(code), {
            'coupleId': coupleRef.id,
          });
          tx.set(loginRef, {'coupleId': coupleRef.id});
        })
        .timeout(const Duration(seconds: 20));

    await _saveLocal(coupleRef.id, secretWord);
    return code;
  }

  /// Aynı çift için yeni davet kodu üretir. Eski kod tek kullanımlıktır,
  /// ama mevcut eşleşme devam etsin diye yenisi yeniden oluşturulabilir.
  static Future<String> reissueInviteCode({String? coupleId}) async {
    await ensureReady().timeout(const Duration(seconds: 12));
    final cid = coupleId ?? await CoupleService.coupleId();
    if (cid == null) throw Exception('Eşleşme bulunamadı.');

    for (int i = 0; i < 1000; i++) {
      final code = _sixDigitCode();
      final inviteRef = _db.collection('invites').doc(code);
      final inviteSnap = await inviteRef.get();
      if (inviteSnap.exists) continue;

      await inviteRef.set({'coupleId': cid});
      return code;
    }

    throw Exception('Kod üretilemedi. Biraz sonra tekrar dene.');
  }

  /// Davet koduyla mevcut çifte katılır.
  static Future<void> joinCouple(String code, String secretWord) async {
    await ensureReady().timeout(const Duration(seconds: 12));
    final u = uid;
    if (u == null) throw Exception('Bağlantı yok');

    final inviteSnap = await _lookupInvite(code.trim());
    if (!inviteSnap.exists) {
      await signInWithSecret(secretWord);
      return;
    }
    final coupleId = inviteSnap.data()!['coupleId'] as String;

    // Secret verification is enforced by the server on this update.
    await _db
        .collection('couples')
        .doc(coupleId)
        .update({
          'members': FieldValue.arrayUnion([u]),
          'joinProof': _secretCheck(secretWord),
        })
        .timeout(const Duration(seconds: 20), onTimeout: () {});
    unawaited(_registerSecretLogin(coupleId, secretWord).catchError((_) {}));
    unawaited(
      _db.collection('invites').doc(code.trim()).delete().catchError((_) {}),
    );

    await _saveLocal(coupleId, secretWord);
  }

  // ── Mektuplar ──────────────────────────────────────────────
  /// Şifreli mektup gönderir. Açılış tarihi düz (şifresiz) saklanır ki
  /// kilitli kutunun üstünde "şu tarihte açılacak" yazabilsin.
  static Future<void> sendLetter({
    required String text,
    required String emoji,
    required DateTime? openDate,
    String? replyToId,
  }) async {
    final ref = await _coupleRef();
    final sec = await secret();
    if (ref == null || sec == null) throw Exception('Önce eşleşmelisin');

    await ref.collection('letters').add({
      'from': uid,
      'emoji': emoji,
      'cipher': _encrypt(text, sec),
      'openDate': openDate == null
          ? FieldValue.serverTimestamp()
          : Timestamp.fromDate(openDate),
      'scheduled': openDate != null,
      'createdAt': FieldValue.serverTimestamp(),
      'replyTo': replyToId,
    });
  }

  static Future<void> recordCallEvent(
    String coupleId,
    String callId,
    String text,
  ) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(callId) ||
        text.trim().isEmpty ||
        text.length > 200) {
      throw ArgumentError('Geçersiz arama bildirimi.');
    }
    final ref = await _coupleRef();
    final word = await secret();
    if (ref == null || ref.id != coupleId || word == null) {
      throw StateError('Mektup sohbeti açılamadı.');
    }
    final letter = ref.collection('letters').doc('call_$callId');
    await _db.runTransaction((transaction) async {
      if ((await transaction.get(letter)).exists) return;
      transaction.set(letter, {
        'from': uid,
        'emoji': '📞',
        'cipher': _encrypt(text.trim(), word),
        'openDate': FieldValue.serverTimestamp(),
        'scheduled': false,
        'createdAt': FieldValue.serverTimestamp(),
      });
    });
  }

  static bool _letterVisible(Map<String, dynamic> data) {
    if (data['scheduled'] == false) return true;
    final open = data['openDate'];
    return open is Timestamp && !open.toDate().isAfter(DateTime.now());
  }

  static Map<String, String> _stringMap(Object? raw) {
    if (raw is! Map) return {};
    return {
      for (final entry in raw.entries)
        if (entry.key is String && entry.value is String)
          entry.key as String: entry.value as String,
    };
  }

  /// Mektupları canlı dinler (yeni gelince anında güncellenir).
  static Stream<List<Letter>> lettersStream(
    String coupleId,
    String secret, {
    int limit = 100,
  }) {
    final decoder = LetterDecodeCache();
    return _gated(
      'letters:$coupleId:${_secretCheck(secret)}:$limit',
      () =>
          refreshStream(
            _db
                .collection('couples')
                .doc(coupleId)
                .collection('letters')
                .orderBy('createdAt', descending: true)
                .limit(limit)
                .snapshots(),
            nextRefreshAt: (snapshot) {
              final now = DateTime.now();
              DateTime? next;
              for (final document in snapshot.docs) {
                if (document.data()['scheduled'] == false) continue;
                final date =
                    (document.data()['openDate'] as Timestamp?)?.toDate() ??
                    DateTime.now();
                if (date.isAfter(now) &&
                    (next == null || date.isBefore(next))) {
                  next = date;
                }
              }
              return next;
            },
          ).asyncMap((snap) async {
            final decoded = await decoder.decode(secret, {
              for (final doc in snap.docs)
                if (_letterVisible(doc.data()) &&
                    doc.data()['cipher'] is String)
                  doc.id: doc.data()['cipher'] as String,
            });
            final list = snap.docs.map((d) {
              final data = d.data();
              final openDate =
                  (data['openDate'] as Timestamp?)?.toDate() ?? DateTime.now();
              final bool acildi =
                  data['scheduled'] == false ||
                  !openDate.isAfter(DateTime.now());
              // Gönderim zamanı. serverTimestamp yazılana kadar kısa süre null olur.
              final ts = data['createdAt'];
              final DateTime? sentDate = ts is Timestamp ? ts.toDate() : null;
              final bool readByRecipient = data['readByRecipient'] == true;
              // Alıcının mektubu açtığı an. Eski mektuplarda bu alan yok → null.
              final rts = data['readAt'];
              final DateTime? readAt = rts is Timestamp ? rts.toDate() : null;
              final dts = data['deliveredAt'];
              if (acildi &&
                  data['from'] != uid &&
                  !readByRecipient &&
                  dts == null &&
                  !_deliveredLetters.contains(d.id) &&
                  !_deliveredLetterWrites.containsKey(d.id)) {
                _markLetterDelivered(d.reference, d.id);
              }
              String? metin;
              if (acildi) {
                try {
                  metin =
                      decoded[d.id] ??
                      '(Bu mektup çözülemedi — gizli kelime farklı olabilir.)';
                } catch (_) {
                  metin =
                      '(Bu mektup çözülemedi — gizli kelime farklı olabilir.)';
                }
              }
              return Letter(
                id: d.id,
                hidden: (data['hiddenFor'] as List?)?.contains(uid) ?? false,
                reactions: _stringMap(data['reactions']),
                edited: data['editedAt'] != null,
                fromMe: data['from'] == uid,
                emoji: (data['emoji'] ?? '💌').toString(),
                openDate: openDate,
                sentDate: sentDate,
                readByRecipient: readByRecipient,
                readAt: readAt,
                deliveredAt: dts is Timestamp ? dts.toDate() : null,
                replyToId: data['replyTo'] is String
                    ? data['replyTo'] as String
                    : null,
                text: metin, // açılmadıysa null
              );
            }).toList();
            // En son gelen mektup en ÜSTTE olsun (yeniden eskiye). Firestore
            // sorgusu açılış tarihine göre sıralı geliyor; burada gönderim anına
            // göre yeniden diziyoruz ki liste hep yukarıdan aşağı aksın.
            list.sort((a, b) {
              final ad = a.sentDate ?? a.openDate;
              final bd = b.sentDate ?? b.openDate;
              return bd.compareTo(ad);
            });
            return list;
          }),
    );
  }

  static final _deliveredLetters = <String>{};
  static final Map<String, Future<void>> _deliveredLetterWrites = {};

  static void _markLetterDelivered(
    DocumentReference<Map<String, dynamic>> reference,
    String id,
  ) {
    final write = () async {
      try {
        await reference.update({'deliveredAt': FieldValue.serverTimestamp()});
        _deliveredLetters.add(id);
      } catch (error, stack) {
        debugPrint('Letter delivered receipt failed ($id): $error\n$stack');
      } finally {
        _deliveredLetterWrites.remove(id);
      }
    }();
    _deliveredLetterWrites[id] = write;
  }

  static Future<void> deleteLetter(String letterId) async {
    final ref = await _coupleRef();
    if (ref == null) return;
    await ref.collection('letters').doc(letterId).delete();
  }

  /// Mektubu yalnizca bu hesapta gizler; karsi tarafta kalir.
  static Future<void> hideLetter(String letterId) async {
    final ref = await _coupleRef();
    if (ref == null) throw Exception('Bağ bulunamadı.');
    await ref.collection('letters').doc(letterId).update({
      'hiddenFor': FieldValue.arrayUnion([uid]),
    });
  }

  static Future<void> clearLetters() async {
    final ref = await _coupleRef();
    if (ref == null) throw Exception('Bağ bulunamadı.');
    final letters = ref.collection('letters');
    while (true) {
      final snapshot = await letters
          .limit(400)
          .get(const GetOptions(source: Source.server));
      if (snapshot.docs.isEmpty) return;
      final batch = _db.batch();
      for (final letter in snapshot.docs) {
        batch.delete(letter.reference);
      }
      await batch.commit();
    }
  }

  /// Alıcı mektubu açıp okuduğunda çağrılır. Yalnızca alıcı (gönderen olmayan)
  /// tarafın çağırması beklenir; gönderen bunu "Okundu" olarak görür.
  static Future<void> markLetterRead(String letterId) async {
    try {
      final ref = await _coupleRef();
      if (ref == null) return;
      await ref.collection('letters').doc(letterId).update({
        'readByRecipient': true,
        // Açıldığı an — gönderen tarafta "Açıldı: …" olarak görünür.
        'readAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // İnternet yok / yarış durumu — sessizce geç, sonraki açılışta tekrar denenir.
    }
  }

  // ── Anılar (paylaşımlı anılar) ───────────────────────
  /// Bir anıyı çifte ekler. Fotoğraf, mektuplar gibi UÇTAN UCA şifrelenir:
  /// Firebase yalnızca şifreli baytları görür. Fotoğraf çağıran tarafça
  /// önceden küçültülüp verilmelidir (Firestore belge sınırı ~1MB).
  static Future<void> addTimelineMemory({
    required Uint8List imageBytes,
    required DateTime date,
    required String place,
    required String note,
  }) async {
    final ref = await _coupleRef();
    final sec = await secret();
    if (ref == null || sec == null) throw Exception('Önce eşleşmelisin');

    final String imgCipher = _encrypt(base64Encode(imageBytes), sec);
    // Şifreli hâli bile Firestore belge sınırına (≈1MB) sığmalı.
    if (imgCipher.length > 1000000) {
      throw Exception(
        'Fotoğraf çok büyük. Daha küçük/başka bir fotoğraf dene.',
      );
    }
    final String metaCipher = _encrypt(
      jsonEncode({'place': place, 'note': note}),
      sec,
    );

    await ref.collection('timeline').add({
      'from': uid,
      'img': imgCipher,
      'meta': metaCipher,
      'date': formatIsoDate(date), // düz — sıralama/başlık için
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Çiftin anılarını canlı dinler (yeni eklenince iki telefonda da belirir).
  static Stream<List<TimelineMemory>> timelineStream(
    String coupleId,
    String secret, {
    int limit = 12,
  }) {
    return _gated(
      'timeline',
      () => _db
          .collection('couples')
          .doc(coupleId)
          .collection('timeline')
          .orderBy('date', descending: true)
          .limit(limit)
          .snapshots()
          .asyncMap((snap) async {
            final decoded = await decodeTimelineImagesCached(
              snap,
              coupleId,
              secret,
            );
            return snap.docs.map((d) {
              final data = d.data();
              final bytes = decoded[d.id];
              String place = '';
              String note = '';
              try {
                final m =
                    jsonDecode(_decrypt(data['meta'] as String, secret))
                        as Map<String, dynamic>;
                place = (m['place'] ?? '').toString();
                note = (m['note'] ?? '').toString();
              } catch (_) {}
              return TimelineMemory(
                id: d.id,
                fromMe: data['from'] == uid,
                ownerUid: (data['from'] ?? '').toString(),
                focus: (data['focus'] as num?)?.toDouble() ?? 0,
                date:
                    DateTime.tryParse((data['date'] ?? '').toString()) ??
                    DateTime.now(),
                place: place,
                note: note,
                image: bytes,
              );
            }).toList();
          }),
    );
  }

  /// Tünel kartında fotoğrafın hangi kısmının görüneceğini kaydeder.
  /// [focus] -1 (üst) ile 1 (alt) arasında; 0 = orta.
  static Future<void> setTimelineFocus(String id, double focus) async {
    try {
      final ref = await _coupleRef();
      if (ref == null) return;
      await ref.collection('timeline').doc(id).update({'focus': focus});
    } catch (_) {}
  }

  static Future<void> deleteTimelineMemory(String id) async {
    final ref = await _coupleRef();
    if (ref == null) return;
    await ref.collection('timeline').doc(id).delete();
  }

  // ── Günün Sorusu ───────────────────────────────────────────
  static String todayKey() => formatIsoDate(DateTime.now());

  /// Bugünün soru-cevap belgesini canlı dinler.
  static Stream<DailyAnswers> todayAnswersStream(
    String coupleId,
    String secret,
    int qIndex,
  ) {
    return _gated('questions-${todayKey()}', () {
      final me = uid;
      return _db
          .collection('couples')
          .doc(coupleId)
          .collection('questions')
          .doc(todayKey())
          .snapshots()
          .map((doc) {
            String? mine;
            String? partner;
            final data = doc.data();
            if (data != null && data['answers'] is Map) {
              final answers = Map<String, dynamic>.from(data['answers']);
              answers.forEach((u, cipher) {
                String metin;
                try {
                  metin = _decrypt(cipher as String, secret);
                } catch (_) {
                  metin = '(çözülemedi)';
                }
                if (u == me) {
                  mine = metin;
                } else {
                  partner = metin;
                }
              });
            }
            final result = DailyAnswers(myAnswer: mine, partnerAnswer: partner);
            if (mine != null || partner != null) {
              unawaited(_cacheTodayAnswers(result));
            }
            return result;
          });
    });
  }

  static Future<void> _cacheTodayAnswers(DailyAnswers answers) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'question_cache_${todayKey()}',
      jsonEncode({'mine': answers.myAnswer, 'partner': answers.partnerAnswer}),
    );
  }

  static Future<DailyAnswers?> readCachedTodayAnswers() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('question_cache_${todayKey()}');
    if (raw == null || raw.isEmpty) return null;
    final map = jsonDecode(raw);
    if (map is! Map) return null;
    return DailyAnswers(
      myAnswer: map['mine'] as String?,
      partnerAnswer: map['partner'] as String?,
    );
  }

  static Future<void> setTodayAnswer(String text) async {
    final ref = await _coupleRef();
    final sec = await secret();
    final me = uid;
    if (ref == null || sec == null || me == null) {
      throw Exception('Eşleşme yok');
    }
    final cipher = _encrypt(text, sec);
    await ref.collection('questions').doc(todayKey()).set({
      'answers': {me: cipher},
    }, SetOptions(mergeFields: ['answers.$me']));
    final cached = await readCachedTodayAnswers();
    await _cacheTodayAnswers(
      DailyAnswers(myAnswer: text, partnerAnswer: cached?.partnerAnswer),
    );
  }

  static Future<void> markQuestionSeen() async {
    final ref = await _coupleRef();
    final me = uid;
    if (ref == null || me == null) return;
    await ref.collection('questions').doc(todayKey()).set({
      'seenBy': FieldValue.arrayUnion([me]),
    }, SetOptions(merge: true));
  }

  // ── Ortak Dilekler (paylaşımlı hayal / yapılacak listesi) ──
  /// Yeni dilek ekler. Metin mektuplar gibi UÇTAN UCA şifrelenir.
  static Future<void> addWish(String text) async {
    final ref = await _coupleRef();
    final sec = await secret();
    if (ref == null || sec == null) throw Exception('Önce eşleşmelisin');
    await ref.collection('wishes').add({
      'from': uid,
      'cipher': _encrypt(text, sec),
      'done': false,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Yanlış yazılan dileğin metnini değiştirir; ikiniz de düzenleyebilirsiniz.
  static Future<void> editWish(String id, String text) async {
    final ref = await _coupleRef();
    final sec = await secret();
    if (ref == null || sec == null) throw Exception('Önce eşleşmelisin');
    await ref.collection('wishes').doc(id).update({
      'cipher': _encrypt(text, sec),
    });
  }

  /// Dilekleri canlı dinler. Bekleyenler üstte (yeni→eski), gerçekleşenler
  /// altta (son gerçekleşen üstte) sıralanır — istemci tarafında, indeks gerekmez.
  static Stream<List<Wish>> wishesStream(String coupleId, String secret) {
    return _gated(
      'wishes',
      () => _db
          .collection('couples')
          .doc(coupleId)
          .collection('wishes')
          .snapshots()
          .map((snap) {
            final list = snap.docs.map((d) {
              final data = d.data();
              String text;
              try {
                text = _decrypt(data['cipher'] as String, secret);
              } catch (_) {
                text = '(çözülemedi — gizli kelime farklı olabilir)';
              }
              final ts = data['createdAt'];
              final dts = data['doneAt'];
              return Wish(
                id: d.id,
                fromMe: data['from'] == uid,
                text: text,
                done: data['done'] == true,
                doneByMe: data['doneBy'] == uid,
                createdAt: ts is Timestamp ? ts.toDate() : null,
                doneAt: dts is Timestamp ? dts.toDate() : null,
                photoId: data['photoId'] is String
                    ? data['photoId'] as String
                    : null,
              );
            }).toList();
            list.sort((a, b) {
              if (a.done != b.done) return a.done ? 1 : -1;
              final at =
                  (a.done ? a.doneAt : a.createdAt)?.millisecondsSinceEpoch ??
                  0;
              final bt =
                  (b.done ? b.doneAt : b.createdAt)?.millisecondsSinceEpoch ??
                  0;
              return bt.compareTo(at);
            });
            return list;
          }),
    );
  }

  /// Dileği gerçekleşti/bekliyor olarak işaretler.
  static Future<void> setWishDone(String id, bool done) async {
    final ref = await _coupleRef();
    if (ref == null) return;
    await ref.collection('wishes').doc(id).update({
      'done': done,
      'doneBy': done ? uid : FieldValue.delete(),
      'doneAt': done ? FieldValue.serverTimestamp() : FieldValue.delete(),
    });
  }

  /// Anının tarihini elle değiştirir.
  static Future<void> setWishDate(String id, DateTime date) async {
    final ref = await _coupleRef();
    if (ref == null) throw Exception('Önce eşleşmelisin');
    await ref.collection('wishes').doc(id).update({
      'doneAt': Timestamp.fromDate(date),
    });
  }

  /// Fotoğraf gizli resimlerde durur (süresi dolmaz); dilek yalnızca kimliğini tutar.
  static Future<void> setWishPhoto(String id, String photoId) async {
    final ref = await _coupleRef();
    if (ref == null) throw Exception('Önce eşleşmelisin');
    await ref.collection('wishes').doc(id).update({'photoId': photoId});
  }

  static Future<void> deleteWish(String id) async {
    final ref = await _coupleRef();
    if (ref == null) return;
    await ref.collection('wishes').doc(id).delete();
  }

  // ── Gizli Resimler (paylaşımlı) ────────────────────────────
  /// Gizli resmi ekler. Resim UÇTAN UCA şifrelenir; çağıran taraf önceden
  /// küçültmelidir (Firestore belge sınırı ~1MB).
  static Future<String> addHiddenImage(Uint8List imageBytes) async {
    final ref = await _coupleRef();
    final sec = await secret();
    if (ref == null || sec == null) throw Exception('Önce eşleşmelisin');
    final cipher = _encrypt(base64Encode(imageBytes), sec);
    if (cipher.length > 1000000) {
      throw Exception('Fotoğraf çok büyük. Başka bir fotoğraf dene.');
    }
    final doc = await ref.collection('hiddenimages').add({
      'from': uid,
      'img': cipher,
      'createdAt': FieldValue.serverTimestamp(),
    });
    return doc.id;
  }

  /// Copies legacy shared-memory photos to the vault without deleting or
  /// changing their source records. Deterministic IDs make retries idempotent.
  static Future<int> migrateTimelinePhotosToVault(String coupleId) async {
    final prefs = await SharedPreferences.getInstance();
    final marker = 'timeline_vault_migrated_$coupleId';
    if (prefs.getBool(marker) == true) return 0;
    Query<Map<String, dynamic>> query = _db
        .collection('couples')
        .doc(coupleId)
        .collection('timeline')
        .orderBy(FieldPath.documentId)
        .limit(200);
    final target = _db
        .collection('couples')
        .doc(coupleId)
        .collection('hiddenimages');
    var copied = 0;
    DocumentSnapshot<Map<String, dynamic>>? cursor;
    while (true) {
      final source = await query.get();
      if (source.docs.isEmpty) break;
      final batch = _db.batch();
      var writes = 0;
      for (final doc in source.docs) {
        final data = doc.data();
        final cipher = data['img'];
        if (cipher is! String || cipher.isEmpty) continue;
        final destination = target.doc('legacy_timeline_${doc.id}');
        if ((await destination.get()).exists) continue;
        final date = DateTime.tryParse((data['date'] ?? '').toString());
        batch.set(destination, {
          'from': data['from'] is String ? data['from'] : uid,
          'img': cipher,
          'createdAt': data['createdAt'] is Timestamp
              ? data['createdAt']
              : Timestamp.fromDate(date ?? DateTime.now()),
        });
        writes++;
      }
      if (writes > 0) {
        await batch.commit();
        copied += writes;
      }
      cursor = source.docs.last;
      if (source.docs.length < 200) break;
      query = query.startAfterDocument(cursor);
    }
    await prefs.setBool(marker, true);
    return copied;
  }

  static Stream<List<HiddenImage>> hiddenImagesStream(
    String coupleId,
    String secret,
  ) {
    // Önbelleğe ALINMAZ — çözülmüş resim baytları taşır (bkz. timelineStream).
    return _gated(
      null,
      () => _db
          .collection('couples')
          .doc(coupleId)
          .collection('hiddenimages')
          .orderBy('createdAt', descending: true)
          .snapshots()
          .asyncMap((snap) async {
            final decoded = await _decodeImages(snap, secret);
            return snap.docs.map((d) {
              final data = d.data();
              final bytes = decoded[d.id];
              // Emoji tepkiler: {uid: emoji}
              String? mine;
              String? theirs;
              final rx = data['reactions'];
              if (rx is Map) {
                rx.forEach((k, v) {
                  if (k == uid) {
                    mine = v.toString();
                  } else {
                    theirs = v.toString();
                  }
                });
              }
              return HiddenImage(
                id: d.id,
                fromMe: data['from'] == uid,
                image: bytes,
                ownerUid: (data['from'] ?? '').toString(),
                myReaction: mine,
                partnerReaction: theirs,
              );
            }).toList();
          }),
    );
  }

  static Future<HiddenImagesPage> hiddenImagesPage(
    String coupleId,
    String secret, {
    DocumentSnapshot<Map<String, dynamic>>? after,
    int limit = 12,
  }) async {
    Query<Map<String, dynamic>> query = _db
        .collection('couples')
        .doc(coupleId)
        .collection('hiddenimages')
        .orderBy('createdAt', descending: true)
        .limit(limit);
    if (after != null) query = query.startAfterDocument(after);
    final snap = await query.get();
    // Daha once cozulen resimler bellekten gelir; yalnizca yeni/degisenler
    // cozulur. Ilk sayfa telefona (sifreli haliyle) yazilir: kasa bir sonraki
    // acilista beklemeden gorunur.
    final misses = <String, String>{};
    final decoded = <String, Uint8List?>{};
    for (final doc in snap.docs) {
      final cipher = doc.data()['img'];
      if (cipher is! String) continue;
      final hit = HiddenVaultCache.decoded(doc.id, cipher, secret);
      if (hit != null) {
        decoded[doc.id] = hit;
      } else {
        misses[doc.id] = cipher;
      }
    }
    if (misses.isNotEmpty) {
      final fresh = await compute(decodePrivateImageBatch, {
        'secret': secret,
        'images': misses,
      });
      for (final entry in fresh.entries) {
        decoded[entry.key] = entry.value;
        if (entry.value != null) {
          HiddenVaultCache.remember(
            entry.key,
            misses[entry.key]!,
            secret,
            entry.value!,
          );
        }
      }
    }
    final me = uid;
    if (after == null && me != null) {
      unawaited(
        HiddenVaultCache.save(me, coupleId, [
          for (final doc in snap.docs)
            if (doc.data()['img'] is String)
              VaultEntry(
                id: doc.id,
                from: (doc.data()['from'] ?? '').toString(),
                cipher: doc.data()['img'] as String,
                reactions: {
                  for (final e
                      in ((doc.data()['reactions'] as Map?) ?? const {})
                          .entries)
                    e.key.toString(): e.value.toString(),
                },
              ),
        ]),
      );
    }
    final items = snap.docs.map((doc) {
      final data = doc.data();
      String? mine, theirs;
      final reactions = data['reactions'];
      if (reactions is Map) {
        reactions.forEach((key, value) {
          if (key == uid) {
            mine = value.toString();
          } else {
            theirs = value.toString();
          }
        });
      }
      return HiddenImage(
        id: doc.id,
        fromMe: data['from'] == uid,
        image: decoded[doc.id],
        ownerUid: (data['from'] ?? '').toString(),
        myReaction: mine,
        partnerReaction: theirs,
      );
    }).toList();
    return HiddenImagesPage(
      items,
      snap.docs.isEmpty ? after : snap.docs.last,
      snap.docs.length == limit,
    );
  }

  static Future<void> deleteHiddenImage(String id) async {
    final ref = await _coupleRef();
    if (ref == null) return;
    await ref.collection('hiddenimages').doc(id).delete();
    final me = uid;
    if (me != null) await HiddenVaultCache.remove(me, ref.id, id);
  }

  /// Telefondaki kasa kopyalarini aninda gosterilecek resimlere cevirir.
  /// Bellekte cozulmus olanlar hemen doner; digerleri [decodeHiddenImage] ile
  /// tek tek cozulur.
  static Future<List<VaultEntry>> cachedHiddenImages(String coupleId) async {
    final me = uid;
    if (me == null) return const [];
    return HiddenVaultCache.load(me, coupleId);
  }

  static HiddenImage hiddenImageFrom(VaultEntry entry, Uint8List? bytes) {
    String? mine, theirs;
    entry.reactions.forEach((key, value) {
      if (key == uid) {
        mine = value;
      } else {
        theirs = value;
      }
    });
    return HiddenImage(
      id: entry.id,
      fromMe: entry.from == uid,
      image: bytes,
      ownerUid: entry.from,
      myReaction: mine,
      partnerReaction: theirs,
    );
  }

  static Future<Uint8List?> decodeHiddenImage(
    VaultEntry entry,
    String secret,
  ) async {
    final hit = HiddenVaultCache.decoded(entry.id, entry.cipher, secret);
    if (hit != null) return hit;
    final result = await compute(decodePrivateImageBatch, {
      'secret': secret,
      'images': {entry.id: entry.cipher},
    });
    final bytes = result[entry.id];
    if (bytes != null) {
      HiddenVaultCache.remember(entry.id, entry.cipher, secret, bytes);
    }
    return bytes;
  }

  /// Gizli resme emoji tepki bırakır. [emoji] boş/null ise tepkiyi kaldırır.
  static Future<void> setHiddenImageReaction(String id, String? emoji) async {
    try {
      final couple = await _coupleRef();
      final u = uid;
      if (couple == null || u == null) return;
      final ref = couple.collection('hiddenimages').doc(id);
      if (emoji == null || emoji.isEmpty) {
        await ref.update({'reactions.$u': FieldValue.delete()});
      } else {
        await ref.set({
          'reactions': {u: emoji},
        }, SetOptions(merge: true));
      }
    } catch (_) {}
  }

  // ── Özel Günler & Notlar (paylaşımlı) ──────────────────────
  /// Not/özel gün ekler. Metin şifrelenir; [date] doluysa (yyyy-MM-dd) bu bir
  /// özel gündür ve gün sayacı tutulur.
  static Future<void> addNote({
    required String text,
    required String emoji,
    String? date,
  }) async {
    final ref = await _coupleRef();
    final sec = await secret();
    if (ref == null || sec == null) throw Exception('Önce eşleşmelisin');
    await ref.collection('notes').add({
      'from': uid,
      'cipher': _encrypt(text, sec),
      'emoji': emoji,
      'date': date, // düz — sıralama/sayaç için, null olabilir
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  /// Yazan ve eklenme zamanı korunur; yalnızca yazı, simge ve tarih değişir.
  static Future<void> updateNote(
    String id, {
    required String text,
    required String emoji,
    String? date,
  }) async {
    final ref = await _coupleRef();
    final sec = await secret();
    if (ref == null || sec == null) throw Exception('Önce eşleşmelisin');
    await ref.collection('notes').doc(id).update({
      'cipher': _encrypt(text, sec),
      'emoji': emoji,
      'date': date,
    });
  }

  static Stream<List<CoupleNote>> notesStream(String coupleId, String secret) {
    return _gated(
      'notes',
      () => _db
          .collection('couples')
          .doc(coupleId)
          .collection('notes')
          .snapshots()
          .map(
            (snap) => snap.docs.map((d) {
              final data = d.data();
              String text;
              try {
                text = _decrypt(data['cipher'] as String, secret);
              } catch (_) {
                text = CoupleNote.unreadable;
              }
              return CoupleNote(
                id: d.id,
                fromMe: data['from'] == uid,
                text: text,
                emoji: (data['emoji'] ?? '📌').toString(),
                date: data['date'] as String?,
              );
            }).toList(),
          ),
    );
  }

  static Future<void> deleteNote(String id) async {
    final ref = await _coupleRef();
    if (ref == null) return;
    await ref.collection('notes').doc(id).delete();
  }

  // ── Fotoğraf indirme izni ──────────────────────────────────
  /// Eşin yüklediği fotoğrafı indirmek için ondan izin ister.
  /// [kind]: 'hiddenimage' | 'timeline'
  static Future<void> requestDownload({
    required String kind,
    required String itemId,
    required String ownerUid,
  }) async {
    final ref = await _coupleRef();
    final u = uid;
    if (ref == null || u == null) throw Exception('Önce eşleşmelisin');
    await ref.collection('downloadRequests').add({
      'from': u,
      'owner': ownerUid,
      'kind': kind,
      'itemId': itemId,
      'status': 'pending',
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  static DownloadRequest _toRequest(
    QueryDocumentSnapshot<Map<String, dynamic>> d,
  ) {
    final data = d.data();
    return DownloadRequest(
      id: d.id,
      fromUid: (data['from'] ?? '').toString(),
      ownerUid: (data['owner'] ?? '').toString(),
      kind: (data['kind'] ?? '').toString(),
      itemId: (data['itemId'] ?? '').toString(),
      status: (data['status'] ?? '').toString(),
    );
  }

  /// Sahibi ben olan, onay bekleyen istekler (bana "kabul ediyor musun?" sorulacak).
  static Stream<List<DownloadRequest>> incomingDownloadRequests(
    String coupleId,
  ) {
    // İzin istekleri anlıktır — önbellekten eski istek gösterilmemeli.
    return _gated(
      null,
      () => _db
          .collection('couples')
          .doc(coupleId)
          .collection('downloadRequests')
          .where('owner', isEqualTo: uid)
          .where('status', isEqualTo: 'pending')
          .snapshots()
          .map((s) => s.docs.map(_toRequest).toList()),
    );
  }

  /// Benim isteyip onaylanan indirmeler (artık kaydedebilirim).
  static Stream<List<DownloadRequest>> myApprovedDownloads(String coupleId) {
    return _gated(
      null,
      () => _db
          .collection('couples')
          .doc(coupleId)
          .collection('downloadRequests')
          .where('from', isEqualTo: uid)
          .where('status', isEqualTo: 'approved')
          .snapshots()
          .map((s) => s.docs.map(_toRequest).toList()),
    );
  }

  static Future<void> respondDownload(String id, bool approved) async {
    final ref = await _coupleRef();
    if (ref == null) return;
    await ref.collection('downloadRequests').doc(id).update({
      'status': approved ? 'approved' : 'denied',
    });
  }

  /// İstek işi bitince (kaydedildi/iptal) kaydı temizler.
  static Future<void> clearDownloadRequest(String id) async {
    try {
      final ref = await _coupleRef();
      if (ref == null) return;
      await ref.collection('downloadRequests').doc(id).delete();
    } catch (_) {}
  }

  /// Tek bir gizli resmi kimliğiyle getirir (indirme onaylanınca kaydetmek için).
  static Future<Uint8List?> fetchHiddenImageBytes(String id) async {
    try {
      final ref = await _coupleRef();
      final sec = await secret();
      if (ref == null || sec == null) return null;
      final d = await ref.collection('hiddenimages').doc(id).get();
      final img = d.data()?['img'];
      if (img is String) return base64Decode(_decrypt(img, sec));
    } catch (_) {}
    return null;
  }

  /// Tek bir tünel fotoğrafını kimliğiyle getirir.
  static Future<Uint8List?> fetchTimelineImageBytes(String id) async {
    try {
      final ref = await _coupleRef();
      final sec = await secret();
      if (ref == null || sec == null) return null;
      final d = await ref.collection('timeline').doc(id).get();
      final img = d.data()?['img'];
      if (img is String) return base64Decode(_decrypt(img, sec));
    } catch (_) {}
    return null;
  }
}

/// Günün sorusuna iki tarafın cevabı.
class DailyAnswers {
  final String? myAnswer;
  final String? partnerAnswer;
  DailyAnswers({this.myAnswer, this.partnerAnswer});
}

/// Bir mektubun ekrana taşınmış hali. [text] null ise kutu henüz kilitli.
class Letter {
  final String id;
  final Map<String, String> reactions;
  final bool edited;
  final bool fromMe;
  final String emoji;

  /// Mektubun açılacağı (kilidinin kalkacağı) gün.
  final DateTime openDate;

  /// Mektubun gönderildiği an. Sunucu zaman damgası yazılana kadar null olabilir.
  final DateTime? sentDate;

  /// Alıcı mektubu açıp okudu mu. Kilit açılmasından ("acildi") bağımsızdır:
  /// tarih gelince kilit açılır ama okunmuş sayılmaz — alıcı dokunup okuyunca true olur.
  final bool readByRecipient;

  /// Alıcının mektubu açtığı an. Eski (bu özellikten önceki) mektuplarda null.
  final DateTime? readAt;

  final DateTime? deliveredAt;

  /// Bu mektup başka bir mektuba yanıtsa, onun kimliği.
  final String? replyToId;

  final String? text;

  /// Bu hesap "Kendimden sil" dediyse true.
  final bool hidden;

  Letter({
    required this.id,
    this.hidden = false,
    this.reactions = const {},
    this.edited = false,
    required this.fromMe,
    required this.emoji,
    required this.openDate,
    required this.sentDate,
    required this.readByRecipient,
    required this.text,
    this.readAt,
    this.deliveredAt,
    this.replyToId,
  });

  /// Kilit açıldı mı (açılış tarihi geçti mi). Okunma ile karıştırılmamalı.
  bool get acildi => text != null;
}

/// Anılarndeki bir anının ekrana taşınmış hali. [image] çözülemezse null.
class TimelineMemory {
  final String id;
  final bool fromMe;
  final DateTime date;
  final String place;
  final String note;
  final Uint8List? image;

  /// Yükleyenin kimliği — indirme izni isterken gerekir.
  final String ownerUid;

  /// Kartta fotoğrafın hangi kısmının görüneceği: -1 üst, 0 orta, 1 alt.
  final double focus;

  TimelineMemory({
    required this.id,
    required this.fromMe,
    required this.date,
    required this.place,
    required this.note,
    required this.image,
    this.ownerUid = '',
    this.focus = 0,
  });
}

/// Ortak dilek listesindeki bir madde.
class Wish {
  final String id;
  final bool fromMe; // dileği ben mi ekledim
  final String text;
  final bool done; // gerçekleşti mi
  final bool doneByMe; // gerçekleşti işaretini ben mi koydum
  final DateTime? createdAt;
  final DateTime? doneAt;
  final String? photoId; // gizli resimlerdeki anı fotoğrafı

  Wish({
    this.photoId,
    required this.id,
    required this.fromMe,
    required this.text,
    required this.done,
    required this.doneByMe,
    required this.createdAt,
    required this.doneAt,
  });
}

/// Paylaşımlı bir sesli not. [audio] çözülemezse null.
/// Paylaşımlı gizli resim. [image] çözülemezse null.
class HiddenImage {
  final String id;
  final bool fromMe;
  final Uint8List? image;

  /// Yükleyenin kimliği — indirme izni isterken gerekir.
  final String ownerUid;

  /// Emoji tepkiler: benimki ve eşinki (yoksa null).
  final String? myReaction;
  final String? partnerReaction;

  HiddenImage({
    required this.id,
    required this.fromMe,
    required this.image,
    this.ownerUid = '',
    this.myReaction,
    this.partnerReaction,
  });
}

class HiddenImagesPage {
  final List<HiddenImage> items;
  final DocumentSnapshot<Map<String, dynamic>>? cursor;
  final bool hasMore;
  const HiddenImagesPage(this.items, this.cursor, this.hasMore);
}

/// Fotoğraf indirme izni isteği (sahibi onaylayınca indirilebilir).
class DownloadRequest {
  final String id;
  final String fromUid; // isteyen
  final String ownerUid; // fotoğrafın sahibi
  final String kind; // 'hiddenimage' | 'timeline'
  final String itemId;
  final String status; // pending | approved | denied

  DownloadRequest({
    required this.id,
    required this.fromUid,
    required this.ownerUid,
    required this.kind,
    required this.itemId,
    required this.status,
  });
}

/// Paylaşımlı not / özel gün. [date] doluysa özel gündür (gün sayacı tutulur).
class CoupleNote {
  static const unreadable = '(çözülemedi)';

  final String id;
  final bool fromMe;
  final String text;
  final String emoji;
  final String? date;

  CoupleNote({
    required this.id,
    required this.fromMe,
    required this.text,
    required this.emoji,
    required this.date,
  });
}
