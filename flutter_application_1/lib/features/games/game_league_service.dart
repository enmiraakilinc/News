// Oyun skorunu kaydeder.
import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/utils/open_stream.dart';
import '../chat/chat_service.dart';
import '../pair/couple_service.dart';

class GameLeagueEntry {
  final String uid;
  final String displayName;
  final int score;

  const GameLeagueEntry({
    required this.uid,
    required this.displayName,
    required this.score,
  });

  factory GameLeagueEntry.fromDocument(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) => GameLeagueEntry(
    uid: document.data()['uid'] as String? ?? document.id,
    displayName: document.data()['displayName'] as String? ?? 'Oyuncu',
    score: (document.data()['score'] as num?)?.toInt() ?? 0,
  );
}

class GameLeagueService {
  static const games = <({String id, String label})>[
    (id: 'sudoku', label: 'Sudoku'),
    (id: 'sliding_puzzle', label: '15 Taş'),
    (id: 'block_blast', label: 'Block Blast'),
  ];

  static String seasonId([DateTime? date]) {
    final now = (date ?? DateTime.now()).toUtc();
    final quarter = ((now.month - 1) ~/ 3) + 1;
    return '${now.year}-Q$quarter';
  }

  static DateTime seasonEnd([DateTime? date]) {
    final now = (date ?? DateTime.now()).toUtc();
    final quarter = ((now.month - 1) ~/ 3) + 1;
    return DateTime.utc(now.year, quarter * 3 + 1);
  }

  static List<String> recentSeasons([DateTime? date]) {
    final now = (date ?? DateTime.now()).toUtc();
    final seasons = <String>[];
    var cursor = DateTime.utc(now.year, ((now.month - 1) ~/ 3) * 3 + 1);
    // Keep last year's scores selectable while new seasons still start clean.
    for (var i = 0; i < 12; i++) {
      final quarter = ((cursor.month - 1) ~/ 3) + 1;
      seasons.add('${cursor.year}-Q$quarter');
      cursor = DateTime.utc(cursor.year, cursor.month - 3);
    }
    return seasons;
  }

  /// Offers only seasons that actually contain at least one recorded score.
  static Future<List<String>> availableSeasons([DateTime? date]) async {
    await CoupleService.ensureReady();
    final candidates = recentSeasons(date);
    final db = FirebaseFirestore.instance;
    final populated = <String>[];
    for (final season in candidates) {
      var found = false;
      for (final game in games) {
        try {
          final result = await db
              .collection('gameLeagues')
              .doc(season)
              .collection('games')
              .doc(game.id)
              .collection('entries')
              .limit(1)
              .get(const GetOptions(source: Source.server));
          if (result.docs.isNotEmpty) {
            found = true;
            break;
          }
        } catch (_) {
          // A temporarily unavailable old season is not shown as an empty one.
        }
      }
      if (found) populated.add(season);
    }
    final current = seasonId(date);
    if (!populated.contains(current)) populated.insert(0, current);
    return populated;
  }

  /// Skorlar ve varsayılan görünüm her zaman içinde bulunulan sezondur
  /// (ilk çalışan davranış); geçmiş sezonlar yalnızca seçilerek görüntülenir.
  static Future<String> continuationSeason() async => seasonId();

  static CollectionReference<Map<String, dynamic>> _entries(
    String game, [
    DateTime? date,
    String? season,
  ]) => FirebaseFirestore.instance
      .collection('gameLeagues')
      .doc(season ?? seasonId(date))
      .collection('games')
      .doc(game)
      .collection('entries');

  static Stream<List<GameLeagueEntry>> leaderboard(
    String game, [
    DateTime? date,
    String? season,
  ]) => openStreamAfter(
    CoupleService.ensureReady,
    () => _entries(game, date, season)
        .orderBy('score', descending: true)
        .limit(100)
        .snapshots()
        .map(
          (snapshot) =>
              snapshot.docs.map(GameLeagueEntry.fromDocument).toList(),
        ),
    message: 'Lig yüklenemedi.',
  );

  static Stream<DocumentSnapshot<Map<String, dynamic>>> myEntry(
    String game, [
    DateTime? date,
    String? season,
  ]) => openStreamAfter(CoupleService.ensureReady, () {
    final uid = CoupleService.uid;
    if (uid == null) throw StateError('Hesabına giriş yap.');
    return _entries(game, date, season).doc(uid).snapshots();
  }, message: 'Puanın yüklenemedi.');

  static Future<void> recordBestScore({
    required String game,
    required int score,
  }) async {
    final maxScore = switch (game) {
      'sudoku' => 1000000,
      'sliding_puzzle' => 10000,
      'block_blast' => 10000000,
      _ => 0,
    };
    if (score < 1 || score > maxScore) {
      throw ArgumentError.value(score, 'score', 'Lig puanı geçersiz.');
    }
    await CoupleService.ensureReady();
    final uid = CoupleService.uid;
    if (uid == null) throw StateError('Hesabına giriş yap.');
    final profile = FirebaseFirestore.instance
        .collection('chatProfiles')
        .doc(uid);
    var name =
        (await profile.get(
              const GetOptions(source: Source.server),
            )).data()?['name']
            as String?;
    if (name != null && name.trim().isNotEmpty && name != name.trim()) {
      await ChatService.saveName(name.trim());
      name =
          (await profile.get(
                const GetOptions(source: Source.server),
              )).data()?['name']
              as String?;
    }
    if (name == null || name.trim().isEmpty) {
      name = (await ChatService.myName(cacheOnly: true))?.trim();
      name ??= 'Oyuncu-${uid.substring(0, uid.length < 6 ? uid.length : 6)}';
      if (name.isNotEmpty) {
        await ChatService.saveName(name);
        name =
            (await profile.get(
                  const GetOptions(source: Source.server),
                )).data()?['name']
                as String?;
      }
    }
    name = name?.trim();
    if (name == null || name.isEmpty) {
      throw StateError(
        'Puan kaydedilemedi. Önce sohbet profil adını kaydet ve yeniden dene.',
      );
    }

    final entry = _entries(game, null, await continuationSeason());
    final reference = entry.doc(uid);
    final current = await reference.get(
      const GetOptions(source: Source.server),
    );
    final best = (current.data()?['score'] as num?)?.toInt() ?? 0;
    final savedName = current.data()?['displayName'] as String?;
    if (best > score && savedName == name) return;
    await reference.set({
      'uid': uid,
      'displayName': name,
      'score': best > score ? best : score,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }
}
