// Konum paylaşımını başlatır, canlı konumu günceller ve bitirir.
import 'dart:async';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../core/notifications/notif_prefs.dart';
import '../account/ban_gate.dart' show banProbe;
import '../pair/couple_service.dart';
import 'offline_location_map.dart';

const locationPrefix = 'NEURAL_LOCATION:';

/// Canlı konum süreleri (dakika). Sunucu kuralları yalnızca bunları kabul eder.
const liveLocationDurations = {15: '15 dakika', 60: '1 saat', 480: '8 saat'};

Uri googleMapsUri(double latitude, double longitude) => Uri.https(
  'www.google.com',
  '/maps/search/',
  {'api': '1', 'query': '$latitude,$longitude'},
);

/// Paylaşımın biteceği an; eski kayıtlarda (liveMinutes yok) 1 saat.
DateTime locationExpiry(DateTime created, Object? liveMinutes) =>
    created.add(Duration(minutes: liveMinutes is int ? liveMinutes : 60));

String _clock(DateTime time) =>
    '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

class LocationShares {
  static const _channel = MethodChannel('app/location');
  static const _liveKey = 'live_location_shares';

  /// Bu cihazda süren canlı paylaşımlar: kimlik -> bitiş (ms).
  static final live = ValueNotifier<Map<String, int>>(const {});
  static Timer? _ticker;
  static bool _updating = false;
  static bool _serviceOn = false;

  /// "Durdur"a basıldı: silme başarısız olsa da konum gönderilmez.
  static bool _halted = false;

  static bool get _resumed {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  /// Ön plan servisini paylaşım durumuna uydurur. Yalnızca uygulama öndeyken
  /// başlatır; durdurma her durumda yapılır.
  @visibleForTesting
  static Future<void> syncService() async {
    if (live.value.isEmpty || _halted) return _stopService();
    if (!_resumed) return;
    try {
      final text = await notifText(await liveLocationNotif());
      // Yazı okunurken paylaşım durmuş olabilir.
      if (live.value.isEmpty || _halted || !_resumed) return;
      final until = live.value.values.reduce((a, b) => a > b ? a : b);
      _serviceOn = true;
      await _channel.invokeMethod<void>('startService', {
        'text': text,
        'millis': until - DateTime.now().millisecondsSinceEpoch,
      });
    } catch (_) {
      _serviceOn = false;
    }
  }

  static Future<void> _stopService() async {
    _serviceOn = false;
    try {
      await _channel.invokeMethod<void>('stopService');
    } catch (_) {}
  }

  /// Çıkış ve ban: önce servis kapanır, paylaşımlar silinebildiği kadar silinir.
  static Future<void> shutdown() async {
    _halted = true;
    await _stopService();
    final ids = live.value.keys.toList();
    live.value = const {};
    _ticker?.cancel();
    _ticker = null;
    try {
      await (await SharedPreferences.getInstance()).remove(_liveKey);
    } catch (_) {}
    for (final id in ids) {
      try {
        await FirebaseFirestore.instance
            .collection('sharedLocations')
            .doc(id)
            .delete()
            .timeout(const Duration(seconds: 5));
      } catch (_) {}
    }
  }

  static Future<Map<String, dynamic>?> _current() async {
    try {
      // İzin penceresi de bu süreye dahil; konum arama sınırı yerel tarafta 20 sn.
      return await _channel
          .invokeMapMethod<String, dynamic>('current')
          .timeout(const Duration(seconds: 90));
    } on TimeoutException {
      await _channel.invokeMethod<void>('cancel').catchError((_) {});
      rethrow;
    }
  }

  static Future<void> send(
    BuildContext context, {
    String? chatId,
    String? coupleId,
    required Future<void> Function(String, DateTime?) onSend,
  }) async {
    // 0: şu anki konum, diğerleri canlı paylaşım süresi.
    final minutes = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Konum paylaş'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 0),
            child: const Text('Şu anki konum'),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 12, 24, 4),
            child: Text(
              'Canlı konum (uygulama arka plandayken de güncellenir)',
              style: TextStyle(fontSize: 12),
            ),
          ),
          for (final entry in liveLocationDurations.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, entry.key),
              child: Text('Canlı konum · ${entry.value}'),
            ),
        ],
      ),
    );
    if (minutes == null || !context.mounted) return;
    Map<String, dynamic>? point;
    try {
      point = await _current();
    } catch (error) {
      if (!context.mounted) return;
      final denied = error is PlatformException && error.code == 'denied';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            denied
                ? 'Konum izni verilmedi. Paylaşım yapılmadı.'
                : 'Konum alınamadı. Telefonun konum ayarını açıp yeniden dene.',
          ),
        ),
      );
      return;
    }
    if (point == null || !context.mounted) return;
    await CoupleService.ensureReady();
    final doc = FirebaseFirestore.instance.collection('sharedLocations').doc();
    await doc.set({
      'owner': CoupleService.uid,
      'chatId': chatId,
      'coupleId': coupleId,
      'latitude': point['latitude'],
      'longitude': point['longitude'],
      'createdAt': FieldValue.serverTimestamp(),
      if (minutes > 0) 'liveMinutes': minutes,
    });
    final now = DateTime.now().millisecondsSinceEpoch;
    // Store only a share ID and a time for eventual deletion, never coordinates.
    // cleanupExpired kayıttan 1 saat sonrasını siler; canlı paylaşımda zaman
    // buna göre kaydırılır.
    await (await SharedPreferences.getInstance()).setInt(
      'location_cleanup_${doc.id}',
      minutes > 0 ? now + (minutes - 60) * 60000 : now,
    );
    try {
      await onSend(locationPrefix + doc.id, null);
    } catch (_) {
      await remove(doc.id).catchError((_) {});
      rethrow;
    }
    if (minutes > 0) {
      live.value = {...live.value, doc.id: now + minutes * 60000};
      await _saveLive();
      _startTicker();
      _halted = false;
      await syncService();
    }
  }

  static Future<void> remove(String id) async {
    // Son paylaşımsa servis, silme sunucuyu beklerken açık kalmasın.
    if (live.value.length == 1 && live.value.containsKey(id)) {
      await _stopService();
    }
    await FirebaseFirestore.instance
        .collection('sharedLocations')
        .doc(id)
        .delete();
    if (live.value.containsKey(id)) await _forget(id);
  }

  static Future<void> stopAll() async {
    _halted = true;
    await _stopService();
    for (final id in live.value.keys.toList()) {
      try {
        await remove(id);
      } on FirebaseException catch (error) {
        if (error.code != 'not-found' && error.code != 'permission-denied') {
          rethrow;
        }
        await _forget(id);
      }
    }
  }

  static Future<void> _forget(String id) async {
    live.value = {...live.value}..remove(id);
    await _saveLive();
    if (live.value.isEmpty) {
      _ticker?.cancel();
      _ticker = null;
    }
    await syncService();
  }

  static Future<void> _saveLive() async =>
      (await SharedPreferences.getInstance()).setStringList(_liveKey, [
        for (final e in live.value.entries)
          '${CoupleService.uid}|${e.key}|${e.value}',
      ]);

  /// Uygulama yeniden açılınca süresi bitmemiş canlı paylaşımları sürdürür.
  static Future<void> restoreLive() async {
    final prefs = await SharedPreferences.getInstance();
    final now = DateTime.now().millisecondsSinceEpoch;
    final restored = <String, int>{};
    for (final row in prefs.getStringList(_liveKey) ?? const <String>[]) {
      final parts = row.split('|');
      if (parts.length != 3 || parts[0] != CoupleService.uid) continue;
      final until = int.tryParse(parts[2]);
      if (until != null && until > now) restored[parts[1]] = until;
    }
    live.value = restored;
    _halted = false;
    if (restored.isNotEmpty) _startTicker();
  }

  static void _startTicker() {
    _ticker ??= Timer.periodic(const Duration(seconds: 30), (_) => update());
  }

  /// Uygulama önde değilken yalnızca ön plan servisi açıksa konum gönderilir.
  static Future<void> update() async {
    if (_updating) return;
    _updating = true;
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      for (final entry in live.value.entries.toList()) {
        if (entry.value > now) continue;
        // Önce unutulur: çevrimdışıyken silme beklese de servis kapanır.
        await _forget(entry.key);
        await remove(entry.key).catchError((_) {});
      }
      if (live.value.isEmpty || _halted) return;
      // Gizli bölüm kapalıyken BanGate bakmaz; paylaşım sürerken burada bakılır.
      if ((await banProbe())?.banned == true) return await shutdown();
      await syncService();
      if (!_resumed && !_serviceOn) return;
      final point = await _current();
      if (point == null || _halted) return;
      for (final id in live.value.keys.toList()) {
        try {
          await FirebaseFirestore.instance
              .collection('sharedLocations')
              .doc(id)
              .update({
                'latitude': point['latitude'],
                'longitude': point['longitude'],
                'updatedAt': FieldValue.serverTimestamp(),
              });
        } on FirebaseException catch (error) {
          if (error.code == 'not-found' || error.code == 'permission-denied') {
            await _forget(id);
          }
        }
      }
    } on PlatformException catch (error) {
      // İzin geri alındıysa her turda yeniden izin penceresi açılmasın.
      if (error.code == 'denied') await stopAll().catchError((_) {});
      // Konum uygulama ayarlarından kapatıldı.
      if (error.code == 'disabled') await _stopService();
    } on TimeoutException {
      // Sonraki turda yeniden denenir.
    } finally {
      _updating = false;
    }
  }

  static Future<void> cleanupExpired() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final cutoff = DateTime.now()
        .subtract(const Duration(hours: 1))
        .millisecondsSinceEpoch;
    for (final key in prefs.getKeys().where(
      (key) => key.startsWith('location_cleanup_'),
    )) {
      if ((prefs.getInt(key) ?? 0) > cutoff) continue;
      try {
        await remove(key.substring('location_cleanup_'.length));
        await prefs.remove(key);
      } on FirebaseException catch (error) {
        if (error.code == 'permission-denied' || error.code == 'not-found') {
          await prefs.remove(key);
        }
      }
    }
  }
}

/// Karttan açılan tam ekran harita. Belgeyi dinlediği için canlı konumda
/// işaret güncellenir, paylaşım bitince harita kapanır.
class _LocationMapScreen extends StatefulWidget {
  final String id;
  const _LocationMapScreen({required this.id});
  @override
  State<_LocationMapScreen> createState() => _LocationMapScreenState();
}

class _LocationMapScreenState extends State<_LocationMapScreen> {
  // Kartınkinden ayrı akış: yeni dinleyici güncel konumu hemen alır.
  late final _stream = FirebaseFirestore.instance
      .collection('sharedLocations')
      .doc(widget.id)
      .snapshots();
  // Bitiş saati geldiğinde sunucudan haber beklenmez.
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 15), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Konum')),
    body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _stream,
      builder: (_, snapshot) {
        final data = snapshot.data?.data();
        final created = data?['createdAt'];
        if (snapshot.hasError || (snapshot.hasData && data == null)) {
          return const Center(child: Text('Konum paylaşımı sona erdi'));
        }
        if (created is! Timestamp) {
          return const Center(child: CircularProgressIndicator());
        }
        final expires = locationExpiry(created.toDate(), data!['liveMinutes']);
        if (!expires.isAfter(DateTime.now())) {
          return const Center(child: Text('Konum paylaşımı sona erdi'));
        }
        return StreetLocationMap(
          latitude: (data['latitude'] as num).toDouble(),
          longitude: (data['longitude'] as num).toDouble(),
          expiresAt: expires,
        );
      },
    ),
  );
}

/// Canlı konum paylaşılırken tüm sayfaların üstünde duran şerit.
class LiveLocationBanner extends StatefulWidget {
  final Widget child;
  const LiveLocationBanner({super.key, required this.child});
  @override
  State<LiveLocationBanner> createState() => _LiveLocationBannerState();
}

class _LiveLocationBannerState extends State<LiveLocationBanner>
    with WidgetsBindingObserver {
  String? _owner;
  Timer? _first;

  Future<void> _resume() async {
    try {
      // Buradan oturum açılmaz; oturum yoksa sonraki öne gelişte bakılır.
      final uid = CoupleService.uid;
      if (uid != _owner) {
        await LocationShares.restoreLive();
        _owner = uid;
      }
      await LocationShares.update();
    } catch (_) {}
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Açılışta Firebase hazır olsun diye kısa gecikme.
    _first = Timer(const Duration(seconds: 5), () => unawaited(_resume()));
  }

  @override
  void dispose() {
    _first?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_resume());
  }

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<Map<String, int>>(
        valueListenable: LocationShares.live,
        child: widget.child,
        builder: (context, shares, child) => Column(
          children: [
            if (shares.isNotEmpty)
              Material(
                color: Theme.of(context).colorScheme.primaryContainer,
                child: SafeArea(
                  bottom: false,
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      const Icon(Icons.my_location, size: 18),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text('Canlı konum paylaşılıyor'),
                      ),
                      TextButton(
                        onPressed: () =>
                            LocationShares.stopAll().catchError((_) {}),
                        child: const Text('Durdur'),
                      ),
                    ],
                  ),
                ),
              ),
            // Ağaçtaki yer sabit kalır; şerit açılıp kapanınca sayfalar sıfırlanmaz.
            Expanded(
              key: const ValueKey('live-location-page'),
              child: MediaQuery.removePadding(
                context: context,
                removeTop: shares.isNotEmpty,
                child: child!,
              ),
            ),
          ],
        ),
      );
}

class LocationShareCard extends StatefulWidget {
  final String id;
  const LocationShareCard({super.key, required this.id});
  @override
  State<LocationShareCard> createState() => _LocationShareCardState();
}

class _LocationShareCardState extends State<LocationShareCard> {
  late Stream<DocumentSnapshot<Map<String, dynamic>>> _stream;
  Timer? _expiry;
  bool _expired = false;
  DateTime? _deadline;
  @override
  void initState() {
    super.initState();
    _stream = FirebaseFirestore.instance
        .collection('sharedLocations')
        .doc(widget.id)
        .snapshots();
  }

  @override
  void dispose() {
    _expiry?.cancel();
    super.dispose();
  }

  void _openMap() => Navigator.push<void>(
    context,
    MaterialPageRoute(builder: (_) => _LocationMapScreen(id: widget.id)),
  );

  @override
  Widget build(
    BuildContext context,
  ) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
    stream: _stream,
    builder: (_, snapshot) {
      final data = snapshot.data?.data();
      if (_expired ||
          (snapshot.hasData && data == null) ||
          (snapshot.error is FirebaseException &&
              (snapshot.error as FirebaseException).code ==
                  'permission-denied')) {
        return const Text('📍 Konum paylaşımı sona erdi');
      }
      if (snapshot.hasError) {
        return const Text(
          '📍 Konum yüklenemedi. İnternet bağlantını kontrol et.',
        );
      }
      final created = data?['createdAt'];
      if (created is! Timestamp) return const Text('📍 Konum yükleniyor…');
      final isLive = data!['liveMinutes'] is int;
      final expires = locationExpiry(created.toDate(), data['liveMinutes']);
      if (!expires.isAfter(DateTime.now())) {
        return const Text('📍 Konum paylaşımı sona erdi');
      }
      if (_deadline != expires) {
        _deadline = expires;
        _expiry?.cancel();
        _expiry = Timer(expires.difference(DateTime.now()), () {
          if (mounted) setState(() => _expired = true);
          LocationShares.remove(widget.id).catchError((_) {});
        });
      }
      final latitude = (data['latitude'] as num).toDouble();
      final longitude = (data['longitude'] as num).toDouble();
      final updated = data['updatedAt'];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            isLive ? '📍 Canlı konum' : '📍 Konum',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Semantics(
            button: true,
            label: 'Konumu haritada aç',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _openMap,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: SizedBox(
                  width: 240,
                  height: 160,
                  child: AbsorbPointer(
                    child: StreetLocationMap(
                      latitude: latitude,
                      longitude: longitude,
                      expiresAt: expires,
                      preview: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const Text('Haritayı büyütmek için dokun'),
          if (isLive)
            Text(
              'Son güncelleme: ${_clock((updated is Timestamp ? updated : created).toDate())}',
            ),
          Text('Bitiş: ${_clock(expires)}'),
          if (data['owner'] == CoupleService.uid)
            TextButton(
              onPressed: () async {
                try {
                  await LocationShares.remove(widget.id);
                  if (mounted) setState(() => _expired = true);
                } catch (_) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Paylaşım durdurulamadı. Yeniden dene.'),
                      ),
                    );
                  }
                }
              },
              child: const Text('Paylaşımı durdur'),
            ),
        ],
      );
    },
  );
}
