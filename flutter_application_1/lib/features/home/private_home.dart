// Çiftin ana sayfası ve özellik kısayollarıdır.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:io';
import 'dart:convert';
import 'dart:async';
import '../contacts/contacts_screen.dart';
import 'package:gal/gal.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import '../pair/couple_service.dart';
import '../../core/notifications/notif_prefs.dart';
import '../media/image_util.dart';
import 'hidden_image_vault_screen.dart';
import 'note_dialog.dart';
import 'together.dart';
import '../../core/widgets/date_input.dart';
import '../counter/counter_page.dart';
import 'entry_screen.dart';
import '../../core/theme/chat_theme.dart';
import '../../core/security/secure_screen.dart';
import '../questions/question_screen.dart';
import '../../core/theme/app_theme.dart';
import '../wishes/wishes_screen.dart';
import '../pair/badge_service.dart';
import '../../core/utils/sync_state.dart';
import '../chat/chat_unread.dart';
import '../settings/app_settings_screen.dart';
import '../account/admin_only.dart';
import '../study/course_screen.dart';

import '../../app/app_runtime.dart';
import '../../core/data/neural_endpoint.dart';
import '../../core/widgets/in_app_browser.dart';
import '../media/full_image_screen.dart';

class CounterScreen extends StatefulWidget {
  final DateTime startDate;
  final bool isNotifActive;
  final bool isDisguised;
  final Function(bool active, bool disguised) onSettingsChanged;
  final VoidCallback onBack;

  const CounterScreen({
    super.key,
    required this.startDate,
    required this.isNotifActive,
    required this.isDisguised,
    required this.onSettingsChanged,
    required this.onBack,
  });

  @override
  State<CounterScreen> createState() => _CounterScreenState();
}

class _CounterScreenState extends State<CounterScreen> {
  /// ESKİ, bu telefonda kalmış notlar (eşleşince otomatik paylaşıma taşınır).
  /// Her not: { "text": String, "emoji": String, "date": String? ("yyyy-MM-dd") }
  List<Map<String, dynamic>> _notes = [];

  /// ESKİ, bu telefonda kalmış gizli resimler (eşleşince otomatik paylaşılır).
  List<String> _hiddenImages = [];

  // Eşleşme — gizli bölümdeki her şey ikisinde de görünsün diye.
  String? _coupleId;
  String? _secret;
  Stream<List<CoupleNote>>? _notesStream;
  bool get _paired => _coupleId != null && _secret != null;

  /// Üstteki sayaç kartı notları ayrıca dinler.
  Stream<List<CoupleNote>>? _togetherStream;
  DateTime? _togetherStart;
  String _togetherKey = 'together_start_local';
  StreamSubscription<Object?>? _togetherStartSub;
  List<String> _pins = [];

  late bool _notifActive;
  late bool _disguised;
  String _notifTemplate = kDefaultNotifTemplate;
  String _notifTemplateDisguised = kDefaultDisguisedTemplate;

  /// Bildirim çubuğuna bildirim gönderilsin mi (varsayılan kapalı).

  /// Koleksiyon adı → görülmemiş yeni içerik sayısı. Kırmızı "+N" rozetleri.
  Map<String, int> _rozetler = {};

  /// Son sayım. "Görüldü" işaretlerken tekrar ağa çıkmamak için saklanır.
  Map<String, int> _sayimlar = {};

  @override
  void initState() {
    super.initState();
    _notifActive = widget.isNotifActive;
    _disguised = widget.isDisguised;
    SecureScreen.enable(); // gizli bölümde ekran görüntüsü engellensin
    _load();
    _rozetleriYenile();
  }

  /// Rozet sayaçlarını tazeler. Bildirim çubuğuna hiçbir şey göndermez.
  /// Sayım tek seferde alınır ve saklanır; "görüldü" işaretleri bunu kullanır.
  Future<void> _rozetleriYenile() async {
    final sayim = await BadgeService.partnerCounts();
    if (sayim.isEmpty) return;
    final r = await BadgeService.unseenFrom(sayim);
    if (mounted) {
      setState(() {
        _sayimlar = sayim;
        _rozetler = r;
      });
    }
  }

  int _rozet(ContentNotif n) => _rozetler[n.collection] ?? 0;

  /// İndirme izni akışı: gelen istekleri ve onaylanan kendi isteklerimi dinler.
  StreamSubscription? _reqSub;
  StreamSubscription? _approvedSub;
  bool _askingDownload = false;

  @override
  void dispose() {
    _reqSub?.cancel();
    _approvedSub?.cancel();
    _togetherStartSub?.cancel();
    // Bu ekranda doğrudan listelenen bölümler (gizli resimler, notlar)
    // görülmüş sayılır — rozetleri bir sonraki girişte temiz olsun.
    BadgeService.markSeenWith(_sayimlar, const [kNotifHidden, kNotifNotes]);
    _settingsTick.dispose();
    // Ekran korumasi hicbir zaman kapanmaz (bkz. SecureScreen).
    SecureScreen.enable();
    super.dispose();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    var localHiddenImages = prefs.getStringList('hidden_images') ?? [];
    if (prefs.getBool('timeline_local_photos_migrated_v1') != true) {
      try {
        final legacy = jsonDecode(prefs.getString('timeline_v1') ?? '[]');
        if (legacy is List) {
          for (final item in legacy) {
            if (item is! Map || item['path'] is! String) continue;
            final path = (item['path'] as String).trim();
            if (path.isNotEmpty &&
                !localHiddenImages.contains(path) &&
                await File(path).exists()) {
              localHiddenImages.add(path);
            }
          }
          await prefs.setStringList('hidden_images', localHiddenImages);
          await prefs.setBool('timeline_local_photos_migrated_v1', true);
        }
      } catch (_) {
        // Keep malformed legacy data intact and retry on the next launch.
      }
    }
    final String? raw = prefs.getString('my_notes_v2');

    List<Map<String, dynamic>> notes = [];
    if (raw != null && raw.isNotEmpty) {
      notes = (jsonDecode(raw) as List)
          .map(
            (e) => <String, dynamic>{
              'text': (e['text'] ?? '').toString(),
              'emoji': (e['emoji'] ?? '📌').toString(),
              'date': e['date'], // null olabilir
            },
          )
          .toList();
    } else {
      // Eski surumden gecis: duz metin notlari yeni bicime tasi, kaybolmasin.
      final List<String> eski = prefs.getStringList('my_notes') ?? [];
      notes = eski
          .map((t) => <String, dynamic>{'text': t, 'emoji': '📌', 'date': null})
          .toList();
      if (notes.isNotEmpty) {
        await prefs.setString('my_notes_v2', jsonEncode(notes));
      }
    }

    final String tmpl = (prefs.getString('notif_template') ?? '').trim();
    final String dTmpl = (prefs.getString('notif_template_disguised') ?? '')
        .trim();

    final togetherKey =
        'together_start_${prefs.getString('my_uid') ?? 'local'}';

    final cid = await CoupleService.coupleId();
    final sec = await CoupleService.secret();
    if (!mounted) return;

    setState(() {
      _togetherKey = togetherKey;
      _togetherStart = DateTime.tryParse(prefs.getString(togetherKey) ?? '');
      _pins = prefs.getStringList(kHomePinsKey) ?? [];
      _notes = notes;
      _hiddenImages = localHiddenImages;
      if (_coupleId != cid || _secret != sec) {
        _notesStream = cid == null || sec == null
            ? null
            : CoupleService.notesStream(cid, sec);
        _togetherStream = cid == null || sec == null
            ? null
            : CoupleService.notesStream(cid, sec);
      }
      _coupleId = cid;
      _secret = sec;
      _notifTemplate = tmpl.isEmpty ? kDefaultNotifTemplate : tmpl;
      _notifTemplateDisguised = dTmpl.isEmpty
          ? kDefaultDisguisedTemplate
          : dTmpl;
    });

    // Eşleşme varsa bu telefonda kalmış eski içerikleri sessizce paylaşıma taşı.
    if (_paired) {
      unawaited(_prepareSecretLogin());
      unawaited(_autoShareLegacy());
      unawaited(
        CoupleService.migrateTimelinePhotosToVault(
          cid!,
        ).then<void>((_) {}).catchError((Object error) {
          debugPrint('Legacy photo migration will retry in the vault: $error');
        }),
      );
      _startDownloadWatchers();
      _watchTogetherStart(cid);
    }
  }

  /// Ortak başlangıç tarihini dinler; eşin değiştirdiği tarih buraya da yansır.
  /// Telefondaki kopya, internetsiz açılışta gösterilmek üzere güncel tutulur.
  void _watchTogetherStart(String coupleId) {
    _togetherStartSub?.cancel();
    _togetherStartSub = CoupleService.togetherStartStream(coupleId).listen(
      (shared) async {
        final prefs = await SharedPreferences.getInstance();
        if (!mounted) return;
        final (:start, :upload) = resolveTogetherStart(
          shared,
          prefs.getString(_togetherKey),
        );
        setState(() => _togetherStart = start);
        try {
          if (upload != null) {
            await CoupleService.shareTogetherStartIfEmpty(upload);
          } else if (start != null) {
            await prefs.setString(_togetherKey, formatIsoDate(start));
          }
        } catch (error) {
          debugPrint('Together start sync will retry: $error');
        }
      },
      onError: (Object error) {
        debugPrint('Together start could not be read: $error');
      },
    );
  }

  Future<void> _prepareSecretLogin() async {
    try {
      await CoupleService.enableSecretLogin();
      final prefs = await SharedPreferences.getInstance();
      if (mounted && prefs.getString('secret_login_ready') != _coupleId) {
        await prefs.setString('secret_login_ready', _coupleId!);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Gizli kelimeyle yeniden giriş hazır. Yeniden kurulumda davet koduna ihtiyacın yok.',
            ),
          ),
        );
      }
    } catch (error) {
      // Arka plan hazirligidir; kullaniciyi hata mesajiyla durdurmaz. Bir
      // sonraki giriste kendiliginden yeniden denenir.
      debugPrint('Secret login preparation will retry: $error');
    }
  }

  /// Eski yerel gizli resimleri ve notları paylaşıma yükler. Kullanıcı hiçbir
  /// şey yapmasın diye arka planda, en iyi çabayla. Sığmayan resim yerelde kalır.
  Future<void> _autoShareLegacy() async {
    // Gizli resimler
    for (final path in List<String>.from(_hiddenImages)) {
      try {
        final f = File(path);
        if (!await f.exists()) {
          await _dropLegacyHidden(path);
          continue;
        }
        final bytes = await f.readAsBytes();
        try {
          await CoupleService.addHiddenImage(bytes);
        } catch (e) {
          if (!e.toString().contains('büyük')) rethrow;
          await CoupleService.addHiddenImage(await _downscale(bytes));
        }
        await _dropLegacyHidden(path);
        try {
          await f.delete();
        } catch (_) {}
      } catch (_) {
        // Sığmadı/hata — yerelde kalsın.
      }
    }
    // Notlar / özel günler
    for (final n in List<Map<String, dynamic>>.from(_notes)) {
      try {
        await CoupleService.addNote(
          text: (n['text'] ?? '').toString(),
          emoji: (n['emoji'] ?? '📌').toString(),
          date: n['date'] as String?,
        );
        if (!mounted) return;
        setState(() => _notes.remove(n));
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('my_notes_v2', jsonEncode(_notes));
      } catch (_) {}
    }
  }

  Future<void> _dropLegacyHidden(String path) async {
    if (!mounted) return;
    setState(() => _hiddenImages.remove(path));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('hidden_images', _hiddenImages);
  }

  /// Sığıyorsa orijinali korur; sığmıyorsa sığacak en iyi kaliteye indirir.
  Future<Uint8List> _downscale(Uint8List src) => compressToFit(src);

  /// Bildirim yazısını kullanıcı düzenler. [disguised] hangi modun yazısı
  /// olduğunu belirler. "{gun}" -> gün sayısı.
  Future<void> _editNotifText(bool disguised) async {
    final mevcut = disguised ? _notifTemplateDisguised : _notifTemplate;
    final varsayilan = disguised
        ? kDefaultDisguisedTemplate
        : kDefaultNotifTemplate;
    final anahtar = disguised ? 'notif_template_disguised' : 'notif_template';

    final c = TextEditingController(text: mevcut);
    final kaydet = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(disguised ? "Gizleme Bildirimi" : "Bildirim Yazısı"),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              disguised
                  ? "Gizleme modunda görünecek masum yazı. {gun} yazdığın "
                        "yere gün sayısı gelir."
                  : "Gerçek modda üst çubukta görünecek yazı. {gun} yazdığın "
                        "yere gün sayısı gelir.",
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: c,
              autofocus: true,
              maxLines: 3,
              minLines: 1,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                border: const OutlineInputBorder(),
                hintText: disguised
                    ? "örn: Yedekleme {gun} gün önce yapıldı."
                    : "örn: {gun} gündür seninleyim 💜",
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("İptal"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Kaydet"),
          ),
        ],
      ),
    );

    if (kaydet == true) {
      final yeni = c.text.trim().isEmpty ? varsayilan : c.text.trim();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(anahtar, yeni);
      setState(() {
        if (disguised) {
          _notifTemplateDisguised = yeni;
        } else {
          _notifTemplate = yeni;
        }
      });
      // Ayarları parent'a bildir → bildirim yeni yazıyla tazelenir.
      widget.onSettingsChanged(_notifActive, _disguised);
    }
  }

  Future<void> _saveNotes() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('my_notes_v2', jsonEncode(_notes));
  }

  Future<void> _deleteNote(Map<String, dynamic> n) async {
    setState(() => _notes.remove(n));
    await _saveNotes();
  }

  Widget _kartYazisi(String baslik, {int satir = 1}) => Text(
    baslik,
    maxLines: satir,
    overflow: TextOverflow.ellipsis,
    textAlign: TextAlign.center,
    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
  );

  Future<void> _pickTogetherStart() async {
    final now = DateTime.now();
    final date = await pickDate(
      context: context,
      initialDate: _togetherStart ?? now,
      firstDate: DateTime(1900),
      lastDate: now,
    );
    if (date == null || !mounted) return;
    setState(() => _togetherStart = date);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_togetherKey, formatIsoDate(date));
    if (_paired) {
      await _trySharedNote(() => CoupleService.setTogetherStart(date));
    }
  }

  Widget _togetherSection() {
    Widget card(List<CoupleNote> shared) => TogetherCard(
      start: _togetherStart,
      days: [
        for (final n in shared)
          if (n.date != null)
            (title: n.text, emoji: n.emoji, date: n.date!),
        for (final n in _ozelGunler)
          (
            title: n['text'].toString(),
            emoji: n['emoji'].toString(),
            date: n['date'] as String,
          ),
      ],
      disguised: _disguised,
      disguisedTemplate: _notifTemplateDisguised,
      onPick: _pickTogetherStart,
    );
    if (!_paired) return card(const []);
    return StreamBuilder<List<CoupleNote>>(
      stream: _togetherStream,
      builder: (context, snap) => card(snap.data ?? const []),
    );
  }

  Future<void> _togglePin(String id) async {
    final next = togglePin(_pins, id);
    if (next == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('En fazla 3 öğe sabitlenebilir.')),
      );
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() => _pins = next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(kHomePinsKey, next);
  }

  /// Sabitlenenler üstte tam genişlikte; diğerleri eski yerinde kalır.
  Widget _ozellikMenusu() {
    final items = <String, (String, String, Widget, ContentNotif?)>{
      'chats': ('💬', 'Sohbetler', const ContactsScreen(), kNotifLetters),
      'counter': (
        '🗓️',
        'Sayaç',
        CounterPage(onChanged: showCounterNotification),
        null,
      ),
      'question': (
        '❓',
        'Günün Sorusu',
        const QuestionScreen(),
        kNotifQuestions,
      ),
      'wishes': ('🌠', 'Ortak Dilekler', const WishesScreen(), kNotifWishes),
      'courses': ('📚', 'Ders Notları', const SharedCoursesScreen(), null),
    };
    Widget kart(String id, {bool satir = false}) {
      final (emoji, baslik, ekran, notif) = items[id]!;
      return _ozellikKart(
        emoji,
        baslik,
        ekran,
        notif: notif,
        satir: satir,
        sabit: _pins.contains(id),
        onLongPress: () => _togglePin(id),
      );
    }

    Widget genis(String id) => ConstrainedBox(
      key: ValueKey('home-item-$id'),
      constraints: const BoxConstraints(
        minHeight: 60,
        minWidth: double.infinity,
      ),
      child: kart(id, satir: true),
    );

    final pinned = _pins.where(items.containsKey).toList();
    final grid = [
      for (final id in items.keys)
        if (id != 'chats' && !pinned.contains(id)) id,
    ];
    return Column(
      children: [
        for (final id in pinned) ...[genis(id), const SizedBox(height: 12)],
        if (!pinned.contains('chats')) ...[
          genis('chats'),
          const SizedBox(height: 12),
        ],
        GridView(
          // Buyuk yazi ayarinda kartlar tasmasin diye yukseklik yazi
          // olcegiyle buyur (simge + iki satir baslik).
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            mainAxisExtent:
                30 +
                MediaQuery.textScalerOf(context).scale(24) * 1.5 +
                MediaQuery.textScalerOf(context).scale(14) * 3,
          ),
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          // Kenardaki gölgeler kırpılmasın.
          clipBehavior: Clip.none,
          children: [
            for (final id in grid)
              KeyedSubtree(key: ValueKey('home-item-$id'), child: kart(id)),
          ],
        ),
      ],
    );
  }

  Widget _ozellikKart(
    String emoji,
    String baslik,
    Widget ekran, {
    ContentNotif? notif,
    required bool satir,
    required bool sabit,
    required VoidCallback onLongPress,
  }) {
    final int yeni = notif == null ? 0 : _rozet(notif);
    final renkler = Theme.of(context).colorScheme;
    final sohbet = ekran is ContactsScreen;
    final simge = Text(emoji, style: const TextStyle(fontSize: 24));
    return Material(
      color: sohbet ? renkler.primaryContainer : renkler.surfaceContainerHigh,
      elevation: 5,
      shadowColor: renkler.shadow,
      // Koyu temada gölge zor seçiliyor; ince kenar düğmeyi belli eder.
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: renkler.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onLongPress: onLongPress,
        onTap: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => ekran),
          );
          final sayim = await BadgeService.partnerCounts();
          if (notif != null && sayim.isNotEmpty) {
            await BadgeService.markSeenWith(sayim, [notif]);
          }
          final r = sayim.isEmpty
              ? <String, int>{}
              : await BadgeService.unseenFrom(sayim);
          if (mounted) {
            setState(() {
              _sayimlar = sayim;
              _rozetler = r;
            });
          }
        },
        child: satir
            // Tam genislikteki tek satir: simge ve yazi solda, rozet ile ok sagda.
            ? Padding(
                padding: const EdgeInsets.fromLTRB(18, 12, 10, 12),
                child: Row(
                  children: [
                    simge,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: _kartYazisi(baslik),
                      ),
                    ),
                    if (sabit) const Icon(Icons.push_pin, size: 16),
                    if (sohbet)
                      ChatTotalBadge(baseCount: yeni)
                    else
                      YeniRozet(yeni),
                    const Icon(Icons.chevron_right),
                  ],
                ),
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        simge,
                        const SizedBox(height: 4),
                        _kartYazisi(baslik, satir: 2),
                      ],
                    ),
                  ),
                  Positioned(right: 6, top: 6, child: YeniRozet(yeni)),
                ],
              ),
      ),
    );
  }

  /// Tarihi olan kayitlar = ozel gunler (tarihe gore sirali).
  List<Map<String, dynamic>> get _ozelGunler {
    final list = _notes.where((n) => n['date'] != null).toList();
    list.sort((a, b) => (a['date'] as String).compareTo(b['date'] as String));
    return list;
  }

  /// Tarihi olmayanlar = sirdan notlar.
  List<Map<String, dynamic>> get _duzNotlar =>
      _notes.where((n) => n['date'] == null).toList();

  /// Özel gün kartı — hem paylaşımlı hem eski yerel kayıtlar bunu kullanır.
  Widget _ozelGunKarti({
    required String emoji,
    required String text,
    required String dateIso,
    required VoidCallback? onEdit,
    required VoidCallback onDelete,
  }) {
    final DateTime d = DateTime.parse(dateIso);
    final DateTime bugun = DateTime.now();
    final int gun = DateTime(
      bugun.year,
      bugun.month,
      bugun.day,
    ).difference(DateTime(d.year, d.month, d.day)).inDays;

    final String sayac = gun == 0
        ? "Bugün! 🎉"
        : gun > 0
        ? "$gun gündür"
        : "${-gun} gün kaldı";

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      elevation: 0,
      color: Theme.of(context).colorScheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: ListTile(
        leading: Text(emoji, style: const TextStyle(fontSize: 28)),
        title: Text(text, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text("${formatDisplayDate(d)}  ·  $sayac"),
        trailing: _notDugmeleri(onEdit, onDelete),
      ),
    );
  }

  Widget _notDugmeleri(VoidCallback? onEdit, VoidCallback onDelete) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      IconButton(
        tooltip: 'Düzenle',
        icon: const Icon(Icons.edit_outlined),
        onPressed: onEdit,
      ),
      IconButton(
        tooltip: 'Sil',
        icon: const Icon(Icons.delete_outline),
        onPressed: onDelete,
      ),
    ],
  );

  /// Düz not satırı — hem paylaşımlı hem eski yerel kayıtlar bunu kullanır.
  Widget _duzNotSatiri({
    required String emoji,
    required String text,
    required VoidCallback? onEdit,
    required VoidCallback onDelete,
  }) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Text(emoji, style: const TextStyle(fontSize: 22)),
      title: Text(text),
      trailing: _notDugmeleri(onEdit, onDelete),
    );
  }

  Widget _bosYazi(String s) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(s, style: const TextStyle(color: Colors.grey)),
  );

  Future<void> _saveToGallery(Uint8List? bytes) async {
    if (bytes == null) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (!await Gal.hasAccess()) await Gal.requestAccess();
      await Gal.putImageBytes(bytes);
      messenger.showSnackBar(
        const SnackBar(content: Text("Galeriye kaydedildi ✅")),
      );
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text("Kaydedilemedi: $e")));
    }
  }

  /// Sahibi ben olan istekleri dinler (onay sorar) ve onaylanan kendi
  /// isteklerimi otomatik galeriye kaydeder.
  void _startDownloadWatchers() {
    final cid = _coupleId;
    if (cid == null) return;

    _reqSub?.cancel();
    _reqSub = CoupleService.incomingDownloadRequests(cid).listen((list) async {
      if (list.isEmpty || _askingDownload || !mounted) return;
      _askingDownload = true;
      final r = list.first;

      // HANGİ içerik için izin istendiğini göster — körlemesine onay olmasın.
      final Uint8List? onizleme = r.kind == 'hiddenimage'
          ? await CoupleService.fetchHiddenImageBytes(r.itemId)
          : await CoupleService.fetchTimelineImageBytes(r.itemId);
      final String nereden = r.kind == 'hiddenimage'
          ? 'Gizli Resimler'
          : 'Eski fotoğraf kaydı';
      if (!mounted) {
        _askingDownload = false;
        return;
      }

      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text("İndirme izni"),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                "Eşin şu içeriği indirmek istiyor · $nereden",
                style: const TextStyle(fontSize: 13),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              if (onizleme != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    onizleme,
                    height: 200,
                    fit: BoxFit.contain,
                    cacheWidth: kDetailMaxSide,
                  ),
                )
              else
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    "(Önizleme yüklenemedi)",
                    style: TextStyle(color: Colors.grey),
                  ),
                ),
              const SizedBox(height: 12),
              const Text("Kabul ediyor musun?"),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text("Hayır"),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text("Evet"),
            ),
          ],
        ),
      );
      await CoupleService.respondDownload(r.id, ok == true);
      if (ok != true) await CoupleService.clearDownloadRequest(r.id);
      _askingDownload = false;
    });

    _approvedSub?.cancel();
    _approvedSub = CoupleService.myApprovedDownloads(cid).listen((list) async {
      for (final r in list) {
        final bytes = r.kind == 'hiddenimage'
            ? await CoupleService.fetchHiddenImageBytes(r.itemId)
            : await CoupleService.fetchTimelineImageBytes(r.itemId);
        await _saveToGallery(bytes);
        await CoupleService.clearDownloadRequest(r.id);
      }
    });
  }

  // ── Gizli resimler bölümü ──
  Widget _hiddenImagesSection() {
    if (!_paired) {
      if (_hiddenImages.isEmpty) return _bosYazi("Henüz gizli resim yok.");
      return _hiddenStrip([
        for (int i = 0; i < _hiddenImages.length; i++) _legacyHiddenTile(i),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_hiddenImages.isNotEmpty)
          _hiddenStrip([
            for (int i = 0; i < _hiddenImages.length; i++) _legacyHiddenTile(i),
          ]),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: _coupleId == null || _secret == null
                ? null
                : () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                      builder: (_) => HiddenImageVaultScreen(
                        coupleId: _coupleId!,
                        secret: _secret!,
                      ),
                    ),
                  ),
            icon: const Icon(Icons.lock_outline),
            label: const Text('Şifreli kasayı aç (sayfa sayfa yükle)'),
          ),
        ),
      ],
    );
  }

  Widget _hiddenStrip(List<Widget> children) => SizedBox(
    height: 130,
    child: ListView(scrollDirection: Axis.horizontal, children: children),
  );

  Widget _legacyHiddenTile(int i) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: SizedBox(
        width: 120,
        child: Stack(
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: GestureDetector(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => FullImageScreen(
                        imagePath: _hiddenImages[i],
                        onDelete: () => _deleteHiddenImage(i),
                      ),
                    ),
                  ),
                  child: Image.file(
                    File(_hiddenImages[i]),
                    fit: BoxFit.contain,
                    cacheWidth: kThumbMaxSide,
                  ),
                ),
              ),
            ),
            Positioned(
              right: 4,
              top: 4,
              child: PhotoActionButton(
                icon: Icons.close,
                onTap: () => _confirmDeleteHidden(i),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Özel günler & notlar bölümü ──
  Widget _notesSection() {
    if (!_paired) {
      return _notesBody(
        [
          for (final n in _ozelGunler)
            _ozelGunKarti(
              emoji: n['emoji'].toString(),
              text: n['text'].toString(),
              dateIso: n['date'] as String,
              onEdit: () => _editNote(n),
              onDelete: () => _deleteNote(n),
            ),
        ],
        [
          for (final n in _duzNotlar)
            _duzNotSatiri(
              emoji: n['emoji'].toString(),
              text: n['text'].toString(),
              onEdit: () => _editNote(n),
              onDelete: () => _deleteNote(n),
            ),
        ],
        _notes.isEmpty,
      );
    }
    return StreamBuilder<List<CoupleNote>>(
      stream: _notesStream,
      builder: (context, snap) {
        if (snap.hasError) {
          return SyncError(
            label: 'Notlar',
            error: snap.error,
            onRetry: () {
              final cid = _coupleId;
              final sec = _secret;
              if (cid == null || sec == null) return;
              CoupleService.resetConnection();
              setState(
                () => _notesStream = CoupleService.notesStream(cid, sec),
              );
            },
          );
        }
        if (snap.connectionState == ConnectionState.waiting && !snap.hasData) {
          return const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final all = snap.data ?? [];
        final ozel = all.where((n) => n.date != null).toList()
          ..sort((a, b) => a.date!.compareTo(b.date!));
        final duz = all.where((n) => n.date == null).toList();
        return _notesBody(
          [
            for (final n in ozel)
              _ozelGunKarti(
                emoji: n.emoji,
                text: n.text,
                dateIso: n.date!,
                // Çözülemeyen yazı düzenlenirse asıl şifreli metin ezilir.
                onEdit: n.text == CoupleNote.unreadable
                    ? null
                    : () => _editSharedNote(n),
                onDelete: () => CoupleService.deleteNote(n.id),
              ),
            for (final n in _ozelGunler)
              _ozelGunKarti(
                emoji: n['emoji'].toString(),
                text: n['text'].toString(),
                dateIso: n['date'] as String,
                onEdit: () => _editNote(n),
                onDelete: () => _deleteNote(n),
              ),
          ],
          [
            for (final n in duz)
              _duzNotSatiri(
                emoji: n.emoji,
                text: n.text,
                onEdit: n.text == CoupleNote.unreadable
                    ? null
                    : () => _editSharedNote(n),
                onDelete: () => CoupleService.deleteNote(n.id),
              ),
            for (final n in _duzNotlar)
              _duzNotSatiri(
                emoji: n['emoji'].toString(),
                text: n['text'].toString(),
                onEdit: () => _editNote(n),
                onDelete: () => _deleteNote(n),
              ),
          ],
          all.isEmpty && _notes.isEmpty,
        );
      },
    );
  }

  Widget _notesBody(List<Widget> ozelGunler, List<Widget> duzNotlar, bool bos) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (bos) _bosYazi("Henüz kayıt yok. + ile özel gün veya not ekle."),
        if (ozelGunler.isNotEmpty) ...[
          const SizedBox(height: 4),
          const Text(
            "Özel Günler",
            style: TextStyle(fontSize: 11, color: Colors.grey),
          ),
          const SizedBox(height: 6),
          ...ozelGunler,
          const SizedBox(height: 10),
        ],
        if (duzNotlar.isNotEmpty) ...[
          const Text(
            "Notlar",
            style: TextStyle(fontSize: 11, color: Colors.grey),
          ),
          ...duzNotlar,
        ],
      ],
    );
  }

  Future<void> _addNote() async {
    final note = await showNoteDialog(context);
    if (note == null) return;

    if (_paired) {
      await _trySharedNote(
        () => CoupleService.addNote(
          text: note.text,
          emoji: note.emoji,
          date: note.date,
        ),
      );
      return;
    }

    setState(
      () => _notes.add({
        'text': note.text,
        'emoji': note.emoji,
        'date': note.date,
      }),
    );
    await _saveNotes();
  }

  /// Bu telefonda kalmış (henüz paylaşıma taşınmamış) kaydı düzenler.
  Future<void> _editNote(Map<String, dynamic> n) async {
    final note = await showNoteDialog(
      context,
      initial: (
        text: n['text'].toString(),
        emoji: n['emoji'].toString(),
        date: n['date'] as String?,
      ),
    );
    final i = _notes.indexOf(n);
    // Pencere açıkken kayıt paylaşıma taşınmış olabilir.
    if (note == null || i < 0) return;
    setState(
      () => _notes[i] = {
        ...n,
        'text': note.text,
        'emoji': note.emoji,
        'date': note.date,
      },
    );
    await _saveNotes();
  }

  Future<void> _editSharedNote(CoupleNote n) async {
    final note = await showNoteDialog(
      context,
      initial: (text: n.text, emoji: n.emoji, date: n.date),
    );
    if (note == null) return;
    await _trySharedNote(
      () => CoupleService.updateNote(
        n.id,
        text: note.text,
        emoji: note.emoji,
        date: note.date,
      ),
    );
  }

  Future<void> _trySharedNote(Future<void> Function() write) async {
    try {
      await write();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
    }
  }

  /// Ayarlar ekrani ayri bir sayfa oldugu icin bu ekranin degisikliklerini
  /// buradan haber alir.
  final _settingsTick = ValueNotifier<int>(0);

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    _settingsTick.value++;
  }

  Widget _ayarGrubu(List<Widget> children) => Card(
    margin: const EdgeInsets.symmetric(horizontal: 12),
    elevation: 0,
    clipBehavior: Clip.antiAlias,
    color: Theme.of(context).colorScheme.surfaceContainer,
    child: Column(children: children),
  );

  Widget _bildirimAyarlari() => _ayarGrubu([
    const ChatNotificationsSwitch(),
    SwitchListTile(
      title: const Text('Üst çubukta sürekli göster'),
      value: _notifActive,
      onChanged: (v) {
        setState(() => _notifActive = v);
        widget.onSettingsChanged(_notifActive, _disguised);
      },
    ),
  ]);

  Widget _ayarBolumu() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SettingsHeader('Görünüm modu'),
      _ayarGrubu([
        SwitchListTile(
          title: const Text('Bildirimlerde gizle'),
          subtitle: Text(
            _disguised
                ? '📳 "Sistem Güncellemesi": $_notifTemplateDisguised'
                : '📳 "Sayaç": $_notifTemplate',
          ),
          value: _disguised,
          onChanged: (v) {
            setState(() => _disguised = v);
            widget.onSettingsChanged(_notifActive, v);
          },
        ),
        ListTile(
          title: Text(
            _disguised ? 'Gizleme yazısını düzenle' : 'Yazıyı düzenle',
          ),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => _editNotifText(_disguised),
        ),
      ]),
      const SettingsHeader('Güvenlik'),
      _ayarGrubu([
        ListTile(
          title: const Text('PIN değiştir'),
          trailing: const Icon(Icons.chevron_right),
          onTap: _changePin,
        ),
        // Web yönetim paneli yalnizca yoneticiye gorunur. Sayfa ayrica panel
        // sifresiyle korunur; adrese oturum bilgisi eklenmez.
        AdminOnly(
          child: ListTile(
            title: const Text('Web yönetim paneli'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              final base = neuralPublicUrl();
              if (base == null) return;
              openInAppBrowser(context, Uri.parse('$base/admin/'));
            },
          ),
        ),
      ]),
    ],
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Kendi alanın"),
        actions: [
          const ChatThemeButton(),
          IconButton(
            tooltip: 'Ayarlar',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => AppSettingsScreen(
                  notifications: ListenableBuilder(
                    listenable: _settingsTick,
                    builder: (_, _) => _bildirimAyarlari(),
                  ),
                  extra: ListenableBuilder(
                    listenable: _settingsTick,
                    builder: (_, _) => _ayarBolumu(),
                  ),
                ),
              ),
            ),
          ),
        ],
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: widget.onBack,
        ),
      ),
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: PastelBackground(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _togetherSection(),
              const SizedBox(height: 12),
              // Uzun basınca öğe üste sabitlenir veya sabitlemesi kalkar.
              _ozellikMenusu(),
              const SizedBox(height: 20),

              // ── Gizli Resimler ──────────────────────────
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    "Gizli resimler",
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  YeniRozet(_rozet(kNotifHidden)),
                  const Spacer(),
                  // Bildirimi kapali (kSuspendedContentNotifs); yazi dugmesi gizli.
                  if (!contentNotificationSuspended(kNotifHidden))
                    IconButton(
                      icon: const Icon(Icons.notifications_outlined),
                      tooltip: "Bildirim yazısı",
                      onPressed: () => editNotifText(context, kNotifHidden),
                    ),
                  IconButton.filledTonal(
                    icon: const Icon(Icons.add_a_photo),
                    tooltip: 'Resim ekle',
                    onPressed: _addHiddenImage,
                  ),
                ],
              ),
              // Eşliyse paylaşımlı akış + varsa eski yereller, değilse yerel.
              _hiddenImagesSection(),

              const SizedBox(height: 20),

              // ── Özel Günler & Notlar ────────────────────
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    "Özel günler ve notlar",
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                  ),
                  YeniRozet(_rozet(kNotifNotes)),
                  const Spacer(),
                  if (!contentNotificationSuspended(kNotifNotes))
                    IconButton(
                      icon: const Icon(Icons.notifications_outlined),
                      tooltip: "Bildirim yazısı",
                      onPressed: () => editNotifText(context, kNotifNotes),
                    ),
                  IconButton.filledTonal(
                    icon: const Icon(Icons.note_add),
                    tooltip: 'Not ekle',
                    onPressed: _addNote,
                  ),
                ],
              ),

              // Eşliyse paylaşımlı akış, değilse yerel — ikisi de aynı kartları kullanır.
              _notesSection(),

              const SizedBox(height: 80), // Alt navigasyon çubuğu boşluğu
            ],
          ),
        ),
      ),
    );
  }

  /// Resmi listeden ve diskten siler. Diskten silmezsek dosya cihazda
  /// kalmaya devam eder — gizlilik acisindan bu kabul edilemez.
  Future<void> _deleteHiddenImage(int i) async {
    if (i < 0 || i >= _hiddenImages.length) return;
    final String path = _hiddenImages[i];
    setState(() => _hiddenImages.removeAt(i));

    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('hidden_images', _hiddenImages);

    try {
      final f = File(path);
      if (await f.exists()) await f.delete();
    } catch (_) {
      // Dosya zaten yoksa sorun degil; liste guncellendi.
    }
  }

  Future<void> _confirmDeleteHidden(int i) async {
    final bool? ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Resmi sil"),
        content: const Text("Bu resim kalıcı olarak silinecek. Emin misin?"),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text("Vazgeç"),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text("Sil", style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (ok == true) await _deleteHiddenImage(i);
  }

  Future<void> _addHiddenImage() async {
    final picker = ImagePicker();
    // Küçültülmüş seç ki paylaşımlı hâli Firestore sınırına sığsın.
    // Orijinali al; sığmazsa compressToFit en iyi kaliteye indirir.
    final XFile? image = await picker.pickImage(source: ImageSource.gallery);
    if (image == null || !mounted) return;

    if (_paired) {
      final messenger = ScaffoldMessenger.of(context);
      try {
        await CoupleService.addHiddenImage(
          await compressToFit(await image.readAsBytes()),
        );
      } catch (e) {
        messenger.showSnackBar(
          SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
        );
      }
      return;
    }

    // Eşleşme yok — eskisi gibi yalnız bu cihazda tut.
    final directory = await getApplicationDocumentsDirectory();
    final File local = await File(
      image.path,
    ).copy('${directory.path}/h_${DateTime.now().millisecondsSinceEpoch}.png');
    setState(() => _hiddenImages.add(local.path));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('hidden_images', _hiddenImages);
  }

  Future<void> _changePin() async {
    final pin = await showDialog<String>(
      context: context,
      builder: (_) => const PinChangeDialog(),
    );
    if (pin == null || !isValidPin(pin)) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('real_pin', hashPin(pin));
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('PIN değiştirildi.')));
    }
  }
}

/// Giris PIN'i tam 4 rakamdir; haber yorum kutusundaki karsilastirma
/// (pinMatches) yalnizca rakam kabul eder.
bool isValidPin(String value) => RegExp(r'^[0-9]{4}$').hasMatch(value);

/// Yeni PIN penceresi: yalnizca rakam yazilabilir, en fazla 4 hane; 4 haneden
/// kisa giris kaydedilmez ve uyari gosterilir.
class PinChangeDialog extends StatefulWidget {
  const PinChangeDialog({super.key});
  @override
  State<PinChangeDialog> createState() => _PinChangeDialogState();
}

class _PinChangeDialogState extends State<PinChangeDialog> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _save() {
    final value = _controller.text;
    if (!isValidPin(value)) {
      setState(() => _error = 'PIN tam 4 rakam olmalı.');
      return;
    }
    Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text("Yeni PIN"),
    content: TextField(
      controller: _controller,
      keyboardType: TextInputType.number,
      obscureText: true,
      maxLength: 4,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(4),
      ],
      decoration: InputDecoration(errorText: _error),
      onSubmitted: (_) => _save(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text("Vazgeç"),
      ),
      FilledButton(onPressed: _save, child: const Text("Kaydet")),
    ],
  );
}
