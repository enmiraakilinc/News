// Engellenen kişilerin listesidir. Engelin kendisini sunucu uygular:
// listedeki biriyle yeni sohbet veya grup kurulamaz.
import 'package:cloud_firestore/cloud_firestore.dart';
import '../pair/couple_service.dart';

class BlockList {
  static DocumentReference<Map<String, dynamic>> _ref(String uid) =>
      FirebaseFirestore.instance.doc(
        'chatAccounts/$uid/personalConfig/blocked',
      );

  static List<String> _peers(Map<String, dynamic>? data) =>
      (data?['peers'] as List? ?? []).whereType<String>().toList();

  static Stream<List<String>> watch(String uid) =>
      _ref(uid).snapshots().map((doc) => _peers(doc.data()));

  static Future<void> set(String peer, bool blocked) async {
    await CoupleService.ensureReady();
    final ref = _ref(CoupleService.uid!);
    await FirebaseFirestore.instance.runTransaction((tx) async {
      final peers = _peers((await tx.get(ref)).data())..remove(peer);
      if (blocked) peers.add(peer);
      tx.set(ref, {'peers': peers});
    });
  }

  /// Sohbet silinmeden önce çağrılır: karşı tarafın kimliği sohbetten okunur.
  static Future<void> blockChat(String chatId) async {
    await CoupleService.ensureReady();
    final data = (await FirebaseFirestore.instance.doc('chats/$chatId').get())
        .data();
    final peer = (data?['members'] as List? ?? [])
        .whereType<String>()
        .where((id) => id != CoupleService.uid)
        .firstOrNull;
    if (peer == null) throw StateError('Engellenecek kişi bulunamadı.');
    await set(peer, true);
  }
}
