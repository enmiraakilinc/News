// Hesap kodu, oturum ve şifre sıfırlama kaydını yönetir.
import 'dart:math';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../chat/chat_service.dart';
import '../contacts/contact_names.dart';
import '../location/location_share.dart';
import '../pair/couple_service.dart';
import 'dart:convert';
import 'package:http/http.dart' as http;
import '../../core/utils/random_id.dart';
import '../wakeup/wakeup_service.dart';
import '../../core/utils/user_errors.dart';
import '../../core/data/oracle_client.dart';

/// Passwords are handled by Firebase Auth, never stored in preferences/Firestore.
class ChatAccount {
  static final revision = ValueNotifier<int>(0);
  static const domain = 'accounts.neural.invalid';

  static String normalizeCode(String code) {
    final clean = code.replaceAll(RegExp(r'[\s-]'), '').toLowerCase();
    if (!RegExp(r'^([a-f0-9]{32}|[0-9]{12})$').hasMatch(clean)) {
      throw const FormatException(
        'Hesap kodu geçersiz. Kodun tamamını yapıştır.',
      );
    }
    return clean;
  }

  static String displayCode(String code) {
    final clean = normalizeCode(code);
    if (clean.length == 12) {
      return List.generate(
        3,
        (i) => clean.substring(i * 4, i * 4 + 4),
      ).join('-');
    }
    return List.generate(4, (i) => clean.substring(i * 8, i * 8 + 8)).join('-');
  }

  static String emailForCode(String code) => '${normalizeCode(code)}@$domain';

  /// Profil adını giriş adına çevirir. Türkçe harfler sadeleşir, boşluklar düşer.
  static String? usernameKey(String value) {
    var text = value.trim().toLowerCase().replaceAll('\u0307', '');
    const folded = {
      'ç': 'c',
      'ğ': 'g',
      'ı': 'i',
      'ö': 'o',
      'ş': 's',
      'ü': 'u',
      'â': 'a',
      'î': 'i',
      'û': 'u',
    };
    text = text.split('').map((char) => folded[char] ?? char).join();
    text = text.replaceAll(RegExp(r'[^a-z0-9_]'), '');
    if (!RegExp(r'^[a-z0-9_]{3,24}$').hasMatch(text)) return null;
    return text;
  }

  static String? emailKey(String value) {
    final text = value.trim().toLowerCase();
    if (!RegExp(r'^[a-z0-9._%+-]+@[a-z0-9.-]+\.[a-z]{2,}$').hasMatch(text)) {
      return null;
    }
    if (text.endsWith('@$domain')) return null;
    return text;
  }

  static String newCode() => displayCode(randomHex(16));

  /// Immutable owner-only alias. Existing Firebase identity/password remain intact.
  /// Resolver throttling and owner-only rules are verified separately before release.
  static Future<String?> shortCode() async {
    final legacy = currentCode;
    if (legacy == null) return null;
    final user = FirebaseAuth.instance.currentUser!;
    final db = FirebaseFirestore.instance;
    final own = db.doc('accountLoginCodes/${user.uid}');
    final random = Random.secure();
    final candidate = List.generate(12, (_) => random.nextInt(10)).join();
    final existing = await own.get().timeout(const Duration(seconds: 8));
    final stored = existing.data()?['code'];
    if (existing.exists && stored is String) return displayCode(stored);
    return db
        .runTransaction<String>((transaction) async {
          final saved = await transaction.get(own);
          if (saved.exists) return displayCode(saved.data()!['code'] as String);
          // No read of other users' alias documents. Rules allow only atomic creation,
          // prohibit collisions/updates and bind the email to request.auth.token.email.
          transaction.set(db.doc('accountCodeAliases/$candidate'), {
            'owner': user.uid,
            'email': user.email,
          });
          transaction.set(own, {'code': candidate});
          return displayCode(candidate);
        })
        .timeout(const Duration(seconds: 15));
  }

  static Future<String> _loginEmail(String login) async {
    final compact = login.replaceAll(RegExp(r'[\s-]'), '').toLowerCase();
    if (RegExp(r'^[a-f0-9]{32}$').hasMatch(compact)) {
      return '$compact@$domain';
    }
    final shortCode = RegExp(r'^[0-9]{12}$').hasMatch(compact);
    final endpoint = await WakeupService.endpoint();
    if (endpoint == null) {
      throw const FormatException(
        'Kısa kod hizmetine bağlanılamadı. Eski uzun kodunu da kullanabilirsin.',
      );
    }
    final token = await FirebaseAuth.instance.currentUser!.getIdToken();
    // Password is intentionally absent: it goes directly to Firebase Auth below.
    final r = await http
        .post(
          Uri.parse('$endpoint/account/resolve'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(
            shortCode ? {'code': compact} : {'login': login.trim()},
          ),
        )
        .timeout(const Duration(seconds: 15));
    final data = jsonDecode(r.body) as Map;
    if (r.statusCode != 200) {
      if (r.statusCode == 429) {
        throw FirebaseAuthException(code: 'too-many-requests');
      }
      throw const FormatException(
        'Hesap kodu veya şifre yanlış. Eski uzun kodunu da kullanabilirsin.',
      );
    }
    final email = data['email'];
    if (email is! String ||
        !RegExp(r'^[a-f0-9]{32}@accounts\.neural\.invalid$').hasMatch(email)) {
      throw const FormatException('Hesap bağlantısı kurulamadı.');
    }
    return email;
  }

  static void validatePassword(String password) {
    if (password.length < 8 || password.length > 128) {
      throw const FormatException('Şifre 8–128 karakter olmalı.');
    }
  }

  static void _validateLoginPassword(String password) {
    if (password.length < 6 || password.length > 128) {
      throw const FormatException('Şifre veya geçici şifre geçersiz.');
    }
  }

  static String? get currentCode {
    final email = FirebaseAuth.instance.currentUser?.email;
    if (email == null || !email.endsWith('@$domain')) return null;
    return displayCode(email.split('@').first);
  }

  static Future<String> protect(String password) async {
    validatePassword(password);
    await CoupleService.ensureReady();
    final user = FirebaseAuth.instance.currentUser!;
    if (currentCode case final String code) {
      try {
        return await shortCode() ?? code;
      } catch (_) {
        return code;
      }
    }
    if (!user.isAnonymous) {
      throw StateError('Bu hesap zaten başka bir giriş yöntemiyle bağlı.');
    }
    final code = newCode();
    final before = user.uid;
    final result = await user.linkWithCredential(
      EmailAuthProvider.credential(
        email: emailForCode(code),
        password: password,
      ),
    );
    if (result.user?.uid != before) {
      throw StateError('Hesap kimliği korunamadı.');
    }
    // Linking preserves the original UID and every existing chat membership.
    try {
      return await shortCode() ?? code;
    } catch (_) {
      return code;
    }
  }

  static Future<String?> savedUsername() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || currentCode == null) return null;
    final doc = await FirebaseFirestore.instance
        .doc('accountLoginNames/${user.uid}')
        .get()
        .timeout(const Duration(seconds: 8));
    final name = doc.data()?['name'];
    return name is String ? name : null;
  }

  static Future<String?> savedEmail() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || currentCode == null) return null;
    final doc = await FirebaseFirestore.instance
        .doc('accountLoginEmails/${user.uid}')
        .get()
        .timeout(const Duration(seconds: 8));
    final email = doc.data()?['email'];
    return email is String ? email : null;
  }

  /// Mevcut kimliğe kullanıcı adı bağlar. Şifre ve eski kod aynı kalır.
  /// [change] verilirse kayıtlı ad değişir; eski adla giriş kapanır.
  static Future<String> claimUsername(String name, {bool change = false}) async {
    final key = usernameKey(name);
    if (key == null) {
      throw const FormatException(
        'Kullanıcı adı 3–24 karakter olmalı. Harf, sayı ve alt çizgi kullanılır.',
      );
    }
    final user = FirebaseAuth.instance.currentUser;
    final email = user?.email;
    if (user == null || email == null || !email.endsWith('@$domain')) {
      throw const FormatException('Önce mevcut hesabınla giriş yap.');
    }
    final db = FirebaseFirestore.instance;
    final own = db.doc('accountLoginNames/${user.uid}');
    try {
      return await db
          .runTransaction<String>((transaction) async {
            final saved = await transaction.get(own);
            final current = saved.data()?['name'];
            if (current is String) {
              if (current == key) return key;
              if (!change) {
                throw const FormatException('Kullanıcı adın zaten kayıtlı.');
              }
              transaction.delete(db.doc('accountUsernames/$current'));
            }
            transaction.set(db.doc('accountUsernames/$key'), {
              'owner': user.uid,
              'email': email,
            });
            transaction.set(own, {'name': key});
            return key;
          })
          .timeout(const Duration(seconds: 15));
    } catch (error) {
      // Başkasının adı okunamaz; sunucu yazmayı reddeder.
      if (error is OracleApiException && error.status == 403 ||
          error is FirebaseException && error.code == 'permission-denied') {
        throw const FormatException(
          'Bu kullanıcı adı kullanılamıyor. Başka bir hesapta kayıtlı olabilir.',
        );
      }
      rethrow;
    }
  }

  /// Giriş e-postasını ekler veya değiştirir; eski e-postayla giriş kapanır.
  static Future<void> claimEmail(String value) async {
    final key = emailKey(value);
    if (key == null) {
      throw const FormatException('E-posta adresini kontrol et.');
    }
    final user = FirebaseAuth.instance.currentUser;
    final email = user?.email;
    if (user == null || email == null || !email.endsWith('@$domain')) {
      throw const FormatException('Önce mevcut hesabınla giriş yap.');
    }
    final db = FirebaseFirestore.instance;
    final own = db.doc('accountLoginEmails/${user.uid}');
    try {
      await db
          .runTransaction((transaction) async {
            final saved = await transaction.get(own);
            final current = saved.data()?['email'];
            if (current == key) return;
            if (current is String) {
              transaction.delete(db.doc('accountEmailAliases/$current'));
            }
            transaction.set(db.doc('accountEmailAliases/$key'), {
              'owner': user.uid,
              'email': email,
            });
            transaction.set(own, {'email': key});
          })
          .timeout(const Duration(seconds: 15));
    } catch (error) {
      // Başkasının e-postası okunamaz; sunucu yazmayı reddeder.
      if (error is OracleApiException && error.status == 403 ||
          error is FirebaseException && error.code == 'permission-denied') {
        throw const FormatException(
          'Bu e-posta kullanılamıyor. Başka bir hesapta kayıtlı olabilir.',
        );
      }
      rethrow;
    }
  }

  /// Kayıtlı adı yoksa sohbet adını kullanıcı adına çevirir.
  static Future<String?> attachIdentity() async {
    final existing = await savedUsername();
    if (existing != null) return existing;
    final name = await ChatService.myName();
    if (name == null || usernameKey(name) == null) return null;
    try {
      return await claimUsername(name);
    } catch (_) {
      return null;
    }
  }

  static Future<void> signIn(
    String login,
    String password, {
    bool allowSwitchWithLocalChats = false,
  }) async {
    final compact = login.replaceAll(RegExp(r'[\s-]'), '').toLowerCase();
    final knownCode = RegExp(r'^([a-f0-9]{32}|[0-9]{12})$').hasMatch(compact);
    if (!knownCode && usernameKey(login) == null && emailKey(login) == null) {
      throw const FormatException(
        'Kullanıcı adını, e-postanı veya hesap kodunu yaz.',
      );
    }
    _validateLoginPassword(password);
    await CoupleService.ensureReady(
      allowAnonymousOnRestoreFailure: true,
    ).timeout(const Duration(seconds: 20));
    final previous = CoupleService.uid;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw Exception(
        'Bağlantı kurulamadı. İnternetini kontrol edip tekrar dene.',
      );
    }
    // Sohbet okuması düşerse hesap girişini durdurma; asıl şifre kontrolü
    // bundan sonra yapılır.
    if (user.isAnonymous && previous != null) {
      try {
        final hasChats =
            (await FirebaseFirestore.instance
                    .collection('chats')
                    .where('members', arrayContains: previous)
                    .limit(1)
                    .get()
                    .timeout(const Duration(seconds: 8)))
                .docs
                .isNotEmpty;
        if (hasChats && !allowSwitchWithLocalChats) {
          throw const LocalChatHistoryRequiresConfirmation();
        }
      } on LocalChatHistoryRequiresConfirmation {
        rethrow;
      } on FormatException {
        rethrow;
      } catch (_) {}
    }
    final email = await _loginEmail(login);
    final result = await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: email,
      password: password,
    );
    if (result.user?.uid != previous) {
      await LocationShares.shutdown();
      // Cihazdaki gizli kelime eşleşmesi korunur; yeni hesap gizli kelime
      // kanıtıyla bağa arka planda otomatik katılır.
      await (await SharedPreferences.getInstance()).setString(
        'my_uid',
        result.user!.uid,
      );
      ContactNames.reset();
      CoupleService.resetConnection();
      revision.value++;
      try {
        await ContactNames.load().timeout(const Duration(seconds: 8));
      } catch (_) {}
    }
  }

  static Future<bool> passwordChangeRequired() async =>
      (await FirebaseAuth.instance.currentUser?.getIdTokenResult(
        true,
      ))?.claims?['passwordResetRequired'] ==
      true;

  /// Ends the authenticated account session without deleting account data.
  static Future<void> signOut() async {
    // Oturum açıkken çağrılır ki paylaşım sunucudan da silinebilsin.
    await LocationShares.shutdown();
    await FirebaseAuth.instance.signOut();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('my_uid');
    ContactNames.reset();
    CoupleService.resetConnection();
    revision.value++;
  }

  static Future<void> _authorizedPost(
    String path,
    Map<String, Object> body, {
    bool refresh = false,
  }) async {
    final endpoint = await WakeupService.endpoint();
    final token = await FirebaseAuth.instance.currentUser?.getIdToken(refresh);
    if (endpoint == null || token == null) {
      throw const FormatException('Sunucuya bağlanılamadı. Yeniden dene.');
    }
    final response = await http
        .post(
          Uri.parse('$endpoint$path'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      throw const FormatException('İşlem tamamlanamadı. Yeniden dene.');
    }
  }

  /// Hesabı ve sunucudaki verilerini kalıcı olarak siler.
  static Future<void> deleteAccount(String password) async {
    final user = FirebaseAuth.instance.currentUser;
    final email = user?.email;
    if (user != null && email != null) {
      await user.reauthenticateWithCredential(
        EmailAuthProvider.credential(email: email, password: password),
      );
    }
    await _authorizedPost('/account/delete', const {}, refresh: true);
    await signOut();
  }

  static Future<void> report(String chatId, String reason) =>
      _authorizedPost('/account/report', {'chatId': chatId, 'reason': reason});

  static Future<void> requestPasswordReset(String login) async {
    final value = login.trim();
    if (value.isEmpty || value.length > 200) {
      throw const FormatException(
        'Kullanıcı adını veya kayıtlı e-postanı yaz.',
      );
    }
    final endpoint = await WakeupService.endpoint();
    if (endpoint == null) {
      throw const FormatException(
        'Sunucuya bağlanılamadı. Daha sonra yeniden dene.',
      );
    }
    final response = await http
        .post(
          Uri.parse('$endpoint/account/password-reset-request'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'login': value}),
        )
        .timeout(const Duration(seconds: 12));
    if (response.statusCode != 200) {
      throw const FormatException(
        'Talep iletilemedi. Biraz sonra yeniden dene.',
      );
    }
  }

  static Future<void> changePassword(
    String oldPassword,
    String password,
  ) async {
    validatePassword(password);
    final user = FirebaseAuth.instance.currentUser!;
    final code = currentCode;
    if (code == null) throw StateError('Önce kişisel hesabını oluştur.');
    await user.reauthenticateWithCredential(
      EmailAuthProvider.credential(
        email: emailForCode(code),
        password: oldPassword,
      ),
    );
    final claims = await user.getIdTokenResult(true);
    if (claims.claims?['passwordResetRequired'] != true) {
      await user.updatePassword(password);
      return;
    }
    // Geçici şifrede değişikliği sunucu yapar.
    final endpoint = await WakeupService.endpoint();
    if (endpoint == null) {
      throw const FormatException('Sunucuya bağlanılamadı. Yeniden dene.');
    }
    final response = await http
        .post(
          Uri.parse('$endpoint/account/password-reset-complete'),
          headers: {
            'Authorization': 'Bearer ${claims.token}',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({'password': password}),
        )
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != 200) {
      var message = 'Şifre değiştirilemedi. Yeniden dene.';
      try {
        message = jsonDecode(response.body)['error']['message'] as String;
      } catch (_) {}
      throw FormatException(message);
    }
    // Şifre sunucuda değişince eski oturum geçersizleşir.
    await FirebaseAuth.instance.signInWithEmailAndPassword(
      email: emailForCode(code),
      password: password,
    );
    CoupleService.resetConnection();
    revision.value++;
  }

  static String errorMessage(Object error) {
    if (error is FormatException) return error.message;
    if (error is FirebaseAuthException) {
      return switch (error.code) {
        'invalid-credential' ||
        'wrong-password' ||
        'user-not-found' => 'Hesap kodu veya şifre yanlış.',
        'too-many-requests' =>
          'Çok fazla deneme yapıldı. Biraz sonra tekrar dene.',
        'network-request-failed' =>
          'Bağlantı kurulamadı. İnternetini kontrol et.',
        'operation-not-allowed' => 'Şifreli giriş henüz sunucuda etkin değil.',
        'weak-password' => 'Daha güçlü bir şifre belirle.',
        'user-disabled' => 'Hesabın kapatıldı',
        'invalid-email' => 'Hesap kodu veya şifre yanlış.',
        _ => userError(error),
      };
    }
    return userError(error);
  }
}

/// Hesap değiştirirken mevcut anonim sohbetleri silmeden devam etmek için
/// kullanıcıdan açık onay alınmasını sağlar.
class LocalChatHistoryRequiresConfirmation implements Exception {
  const LocalChatHistoryRequiresConfirmation();
}
