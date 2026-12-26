// Haber listesini gösterir.
import '../updates/update_check_tile.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/news_theme.dart';
import '../../core/theme/chat_theme.dart';
import '../../core/utils/date_format.dart';
import '../home/together.dart' show togglePin;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/widgets/in_app_browser.dart';
import '../../core/widgets/above_menu.dart';
import '../media/message_content.dart';
import 'news_notes.dart';
import 'news_feed.dart';
import '../games/sudoku_screen.dart';
import '../games/sliding_puzzle_screen.dart';
import '../games/block_blast_screen.dart';
import '../../core/notifications/notif_prefs.dart';
import '../../core/diagnostics/error_log.dart';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../study/course_screen.dart';
import '../../core/notifications/incoming_call_settings.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Haber sayfalari arasi gecis. Varsayilan Android gecisi (yakinlasma),
/// arkada uygulamanin genel acik temasinin yuzeyini cizer; koyu haber
/// temasinda bu beyaz bir yanip sonme olarak gorunuyordu. Bu gecis yalnizca
/// haber temasinin rengini kullanir.
Route<T> _newsRoute<T>({required WidgetBuilder builder}) => PageRouteBuilder<T>(
  transitionDuration: const Duration(milliseconds: 220),
  reverseTransitionDuration: const Duration(milliseconds: 180),
  pageBuilder: (_, _, _) => NewsThemeScope(
    child: ColoredBox(
      color: NewsThemes.current.scaffoldBackgroundColor,
      child: Builder(builder: builder),
    ),
  ),
  transitionsBuilder: (_, animation, _, child) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween(
          begin: const Offset(0.06, 0),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  },
);

/// Gizli alan (sayac) acik mi. Giris ekrani PIN dogrulaninca true yapar.
/// Acikken ustte kalmis bir haber/yorum sayfasi kendini kapatir; boylece
/// gizli ekrandayken kullanici yorum sayfasina "atilmaz".
final privateAreaOpen = ValueNotifier<bool>(false);

const _articles = [
  (
    "Bilim",
    "Webb, gezegen çarpışmalarının izlerini araştırdı",
    "James Webb Uzay Teleskobu, genç yıldızların çevresindeki sıcak toz disklerini inceleyerek büyük çarpışmaların izlerini araştırdı. Bulgular, kayalık gezegenlerin oluşumuna yeni bir pencere açıyor.\n\nAraştırmada Webb ve Spitzer verilerinden 21 disk incelendi. Tozun mineral yapısı, bazı sistemlerde daha yüksek enerjili çarpışmalar yaşanmış olabileceğini gösteriyor.\n\nBu gözlemler, Dünya ve Ay’ın erken dönemini anlamaya yardımcı olabilir. Araştırmacılar sonuçları daha fazla sistemle sınamak istiyor.",
    Icons.public,
    "1 Ekim 2026",
    "https://science.nasa.gov/missions/webb/nasas-webb-provides-crash-course-on-planet-shattering-collisions/",
    "assets/news/0.jpg",
  ),
  (
    "Uzay",
    "James Webb’in ilk görüntüleri evrene yeni bir pencere açtı",
    "NASA, James Webb Uzay Teleskobu’nun ilk bilim görüntülerini Temmuz 2022’de yayımladı. Görüntülerde yıldız oluşum bölgeleri, bulutsular ve uzak galaksiler yer aldı.\n\nKızılötesi gözlemler, görünür ışıkta fark edilmeyen ayrıntıların araştırılmasını sağlıyor. Bu sayede bilim insanları yıldızların doğuşunu ve evrenin geçmişini inceleyebiliyor.\n\nİlk görüntüler, uluslararası teleskop programının bilim çalışmalarındaki önemli başlangıç noktalarından biri oldu.",
    Icons.public,
    "12 Temmuz 2022 · Arşiv",
    "https://science.nasa.gov/mission/webb/webbs-first-images/",
    "assets/news/1.jpg",
  ),
  (
    "Keşif",
    "Perseverance, Mars’ta Jezero Krateri’ne indi",
    "NASA’nın Perseverance keşif aracı, 18 Şubat 2021’de Mars’a başarıyla indi. İniş noktası olarak Jezero Krateri seçildi.\n\nGörevin hedefleri arasında Mars’ın geçmiş ortamını araştırmak ve eski mikrobiyal yaşamın olası izlerini incelemek bulunuyor. Araç, bilimsel ölçümlerle birlikte kaya örnekleri toplamak için tasarlandı.\n\nBaşarılı iniş, Mars’ın jeolojik geçmişini daha yakından araştıracak uzun soluklu bir görevin başlangıcı oldu.",
    Icons.public,
    "18 Şubat 2021 · Arşiv",
    "https://www.nasa.gov/news-release/touchdown-nasas-mars-perseverance-rover-safely-lands-on-red-planet/",
    "assets/news/2.jpg",
  ),
  (
    'Bilim',
    'SPHEREx, kahverengi cücelerin atmosferlerini inceliyor',
    'SPHEREx verileriyle 37 yakın kahverengi cücenin atmosferleri karşılaştırıldı. Kızılötesi ölçümlerde su, metan ve karbon içeren moleküllerin izleri görüldü.\n\nBu gökcisimleri yıldızlar gibi oluşsa da çekirdeklerinde uzun süreli hidrojen füzyonu başlatacak kadar büyük değiller. Araştırmacılar, farklı sıcaklıklardaki örnekleri inceleyerek atmosferlerinin nasıl değiştiğini anlamaya çalışıyor.',
    Icons.auto_awesome,
    '8 Ekim 2026',
    'https://www.nasa.gov/missions/spherex/nasas-spherex-telescope-sees-menagerie-of-brown-dwarfs/',
    'assets/news/3.jpg',
  ),
  (
    'Keşif',
    'Curiosity, Mars sabahını yeni bir panoramayla gösterdi',
    'NASA, Curiosity’nin 11 Ağustos 2026’da çektiği altı kareden oluşturulan Mars panoramasını yayımladı. Görüntü, rüzgârın şekillendirdiği uzak kayalıkları sabah ışığında gösteriyor.\n\nSharp Dağı çevresindeki bu oluşumlar, Mars yüzeyinin geçmişini anlamak için inceleniyor. Yeni panorama, aracın yaklaşmayı sürdürdüğü kayalık tabakanın yapısını uzaktan değerlendirmeye yardımcı oluyor.',
    Icons.landscape,
    '6 Ekim 2026',
    'https://www.nasa.gov/missions/mars-science-laboratory/curiosity-rover/nasas-curiosity-rover-catches-stunning-martian-dawn/',
    'assets/news/4.jpg',
  ),
  (
    'Uzay',
    'Roman Uzay Teleskobu yolculuğuna başladı',
    'Nancy Grace Roman Uzay Teleskobu, 30 Ağustos 2026’da Florida’dan Falcon Heavy roketiyle fırlatıldı. Görevin hedefleri arasında karanlık enerji, karanlık madde ve Güneş Sistemi dışındaki gezegenlerin araştırılması bulunuyor.\n\nGeniş alanı kızılötesinde tarayacak teleskobun bilim gözlemleri öncesinde cihaz testleri ve kalibrasyonları yapılacak. Fırlatma, görevin hazırlık sürecindeki önemli bir aşamayı tamamladı.',
    Icons.rocket_launch,
    '30 Ağustos 2026',
    'https://www.nasa.gov/news-release/nasas-dark-universe-seeking-nancy-grace-roman-space-telescope-launches/',
    'assets/news/5.jpg',
  ),
  (
    'Keşif',
    'DART çarpışmasının Güneş çevresindeki yörüngeye etkisi ölçüldü',
    '2022’deki DART çarpışmasını inceleyen araştırmacılar, Didymos ve Dimorphos sisteminin Güneş çevresindeki hareketinde de çok küçük bir değişim ölçtü. Çiftin yaklaşık 770 günlük yörünge süresindeki fark 0,15 saniye olarak bildirildi.\n\nSonuçlar, bir gökcisminin hareketini çarpışmayla değiştirme yöntemini değerlendirmeye yardımcı oluyor. Bu asteroit sistemi Dünya’ya çarpışma rotasında değildi.',
    Icons.public,
    '6 Mart 2026',
    'https://www.nasa.gov/missions/dart/nasas-dart-mission-changed-orbit-of-asteroid-didymos-around-sun/',
    'assets/news/6.jpg',
  ),
];

/// Gomulu haberler; id'leri sira numarasidir, eski yorumlar yerinde kalir.
final List<FeedItem> _builtIn = [
  for (var i = 0; i < _articles.length; i++)
    (
      id: i,
      category: _articles[i].$1,
      title: _articles[i].$2,
      body: _articles[i].$3,
      date: 'NASA • ${_articles[i].$5}',
      url: _articles[i].$6,
      image: _articles[i].$7,
    ),
];

Widget _newsImage(
  String source,
  double height, [
  double width = double.infinity,
]) => source.startsWith('https://')
    ? Image(
        image: _CachedNewsImage(source),
        height: height,
        width: width,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => SizedBox(height: height, width: width),
      )
    : Image.asset(source, height: height, width: width, fit: BoxFit.cover);

/// Haber görselini bir kez indirir, sonraki açılışlarda diskten okur.
// shortcut: aynı adresteki görsel değişirse eski kalır ve boyut sınırı yoktur
// (sistem geçici klasörü temizler); sorun olursa süre veya sınır eklenmeli.
class _CachedNewsImage extends ImageProvider<_CachedNewsImage> {
  const _CachedNewsImage(this.url);
  final String url;

  @override
  Future<_CachedNewsImage> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(
    _CachedNewsImage key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(codec: _load(decode), scale: 1);

  Future<ui.Codec> _load(ImageDecoderCallback decode) async {
    File? file;
    try {
      try {
        final folder = (await getTemporaryDirectory()).path;
        file = File('$folder/news_images/${sha256.convert(url.codeUnits)}');
      } catch (_) {}
      Uint8List bytes;
      if (file != null && await file.exists()) {
        bytes = await file.readAsBytes();
      } else {
        final response = await http
            .get(Uri.parse(url))
            .timeout(const Duration(seconds: 30));
        if (response.statusCode != 200) {
          throw HttpException('${response.statusCode}');
        }
        bytes = response.bodyBytes;
        try {
          await file?.parent.create(recursive: true);
          // Yarım yazılan dosya önbellek sayılmasın.
          final part = await File('${file?.path}.tmp').writeAsBytes(bytes);
          if (file != null) await part.rename(file.path);
        } catch (_) {}
      }
      return await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
    } catch (_) {
      // Bozuk kopya kalmasın, hata bellekte de tutulmasın.
      try {
        await file?.delete();
      } catch (_) {}
      scheduleMicrotask(() => PaintingBinding.instance.imageCache.evict(this));
      rethrow;
    }
  }

  @override
  bool operator ==(Object other) =>
      other is _CachedNewsImage && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

/// "Kaynak • tarih". Sunucu tarihe kaynak adini eklemediyse adresin alan adi
/// kaynak sayilir.
String _newsMeta(FeedItem article) {
  if (article.date.contains('•')) return article.date;
  final host = Uri.tryParse(article.url)?.host.replaceFirst('www.', '') ?? '';
  return host.isEmpty ? article.date : '$host • ${article.date}';
}

const _headline = TextStyle(
  fontFamily: 'serif',
  fontWeight: FontWeight.w700,
  height: 1.25,
);

/// Gosterilen metnin okuma suresi (dakikada 200 kelime, en az 1 dk).
int readingMinutes(String text) =>
    (RegExp(r'\S+').allMatches(text).length / 200).ceil().clamp(1, 99);

/// Sunucudan haber okuma; testler degistirebilir.
@visibleForTesting
Future<List<FeedItem>?> Function() newsFetcher = fetchFeed;

class NewsScreen extends StatelessWidget {
  final bool Function(String) onComment;
  const NewsScreen({super.key, required this.onComment});
  @override
  Widget build(BuildContext context) =>
      NewsThemeScope(child: _NewsScreen(onComment: onComment));
}

class _NewsScreen extends StatefulWidget {
  final bool Function(String) onComment;
  const _NewsScreen({required this.onComment});
  @override
  State<_NewsScreen> createState() => _NewsScreenState();
}

/// Turkce I/İ ayrimi korunarak kucuk harfe cevirir.
String _lower(String text) =>
    text.replaceAll('İ', 'i').replaceAll('I', 'ı').toLowerCase();

class _NewsScreenState extends State<_NewsScreen> {
  String? _category;
  String? _query; // null: arama kapali
  List<FeedItem> _remote = [];
  // Webb haberi her zaman en üstte.
  List<FeedItem> get _feed => [
    _builtIn.first,
    ..._remote,
    ..._builtIn.skip(1),
  ];

  /// Sunucuya ulasilamadi; ustte serit gosterilir.
  bool _offline = false;
  DateTime? _cacheTime;

  Future<void> _loadFeed() async {
    final cached = await cachedFeed();
    if (mounted && cached.isNotEmpty) setState(() => _remote = cached);
    await _refresh();
  }

  Future<void> _refresh() async {
    final fresh = await newsFetcher();
    final time = fresh == null ? await cachedFeedTime() : null;
    if (!mounted) return;
    setState(() {
      _offline = fresh == null;
      _cacheTime = time;
      if (fresh != null) _remote = fresh;
    });
  }

  /// Habere hizli iki kez dokunmak iki yorum sayfasi aciyordu; PIN biriyle
  /// kapaninca digeri gizli ekranin ustunde kaliyordu.
  bool _articleOpen = false;
  bool _imagesWarm = false;

  /// Haber resimleri (toplam ~700 KB) once bellege alinir: yorum sayfasi
  /// acilinca resim sonradan belirip sayfa "yeniden yukleniyor" gibi gorunmez.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_imagesWarm) return;
    _imagesWarm = true;
    for (final article in _articles) {
      precacheImage(AssetImage(article.$7), context).catchError((Object _) {});
    }
  }

  @override
  void initState() {
    super.initState();
    NewsThemes.load();
    _loadFeed().catchError((Object _) {});
    _newsNotifications().catchError((Object _) {});
    _loadPins().catchError((Object _) {});
  }

  static const _pinsKey = 'news_menu_pins';
  List<String> _pins = [];

  Future<void> _loadPins() async {
    final prefs = await SharedPreferences.getInstance();
    final pins = prefs.getStringList(_pinsKey);
    if (mounted && pins != null) setState(() => _pins = pins);
  }

  Future<void> _togglePin(BuildContext context, String id) async {
    final next = togglePin(_pins, id);
    if (next == null) {
      // SnackBar acik menunun altinda kaliyor; uyari pencereyle gosterilir.
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          content: const Text('En fazla 3 öğe sabitlenebilir.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Tamam'),
            ),
          ],
        ),
      );
      return;
    }
    HapticFeedback.mediumImpact();
    setState(() => _pins = next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_pinsKey, next);
  }

  Widget _menuTile(
    BuildContext context,
    String id,
    IconData icon,
    String title,
    VoidCallback onTap,
  ) => ListTile(
    key: ValueKey('news-menu-$id'),
    leading: Icon(icon),
    title: Text(title),
    trailing: _pins.contains(id)
        ? const Icon(Icons.push_pin, size: 16, semanticLabel: 'Sabitlendi')
        : null,
    onTap: onTap,
    onLongPress: () => _togglePin(context, id),
  );

  /// Sabitlenenler ustte, digerleri eski sirasiyla altta; hicbiri gizlenmez.
  List<Widget> _menuItems(BuildContext context) {
    void open(WidgetBuilder builder) {
      Navigator.pop(context);
      Navigator.push<void>(context, _newsRoute(builder: builder));
    }

    final items = <String, Widget>{
      'update': UpdateCheckTile(
        key: const ValueKey('news-menu-update'),
        pinned: _pins.contains('update'),
        onLongPress: () => _togglePin(context, 'update'),
      ),
      'theme': _menuTile(
        context,
        'theme',
        Icons.palette_outlined,
        'Tema',
        () {
          Navigator.pop(context);
          showNewsThemePicker(context);
        },
      ),
      'notes': _menuTile(
        context,
        'notes',
        Icons.note_alt_outlined,
        'Kendime Notlar',
        () => open(
          (_) => Scaffold(
            appBar: AppBar(title: const Text('Kendime Notlar')),
            body: const SingleChildScrollView(
              padding: EdgeInsets.all(20),
              child: NewsNotes(article: 0),
            ),
          ),
        ),
      ),
      'sudoku': _menuTile(
        context,
        'sudoku',
        Icons.grid_on,
        'Sudoku',
        () => open((_) => const SudokuScreen()),
      ),
      'puzzle': _menuTile(
        context,
        'puzzle',
        Icons.view_module_outlined,
        '15 Taş Bulmacası',
        () => open((_) => const SlidingPuzzleScreen()),
      ),
      'blocks': _menuTile(
        context,
        'blocks',
        Icons.grid_view_outlined,
        'Blok Bulmacası',
        () => open((_) => const BlockBlastScreen()),
      ),
      'courses': _menuTile(
        context,
        'courses',
        Icons.folder_outlined,
        'Ders Notlarım',
        () => open((_) => const PersonalCoursesScreen()),
      ),
      'settings': _menuTile(
        context,
        'settings',
        Icons.notifications_outlined,
        'Haber ve hatırlatıcı ayarları',
        () => open(
          (_) => Scaffold(
            appBar: AppBar(title: const Text('Haber ve hatırlatıcı ayarları')),
            body: const ListViewNewsSettings(),
          ),
        ),
      ),
    };
    final pinned = _pins.where(items.containsKey).toList();
    return [
      for (final id in pinned) items[id]!,
      if (pinned.isNotEmpty) const Divider(),
      for (final id in items.keys)
        if (!pinned.contains(id)) items[id]!,
    ];
  }

  Future<void> _newsNotifications() async {
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getInt(kNotifNews.seenKey);
    await prefs.setInt(kNotifNews.seenKey, _articles.length);
    // Bu ekran aciksa haberler zaten gorunuyor: bildirim/titresim verilmez.
    final visible =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (previous != null &&
        previous < _articles.length &&
        !visible &&
        await contentNotificationEnabled(kNotifNews)) {
      if (await morseVibrationEnabled()) {
        await playMorseVibration();
        return;
      }
      await FlutterLocalNotificationsPlugin().show(
        kNotifNews.id,
        'Haberler',
        'Yeni haberler eklendi.',
        const NotificationDetails(
          android: AndroidNotificationDetails('news', 'Haberler'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: Theme.of(context),
    child: Builder(
      builder: (context) => Scaffold(
        backgroundColor: newsTheme.scaffoldBackgroundColor,
        drawer: Drawer(
          child: SafeArea(
            child: ListView(
              children: [
                // Menu acikken sol ustte geri oku: menuyu kapatir (kaydirarak
                // kapatma da calisir).
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 16, 16, 12),
                  child: Row(
                    children: [
                      IconButton(
                        key: const Key('news-drawer-close'),
                        tooltip: 'Menüyü kapat',
                        icon: const Icon(Icons.arrow_back),
                        onPressed: () => Navigator.pop(context),
                      ),
                      const SizedBox(width: 4),
                      const Expanded(
                        child: Text(
                          'Neural Haber',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 24),
                        ),
                      ),
                    ],
                  ),
                ),
                ..._menuItems(context),
              ],
            ),
          ),
        ),
        appBar: AppBar(
          title: _query == null
              ? Text(
                  formatMastheadDate(DateTime.now()),
                  style: const TextStyle(fontSize: 13),
                )
              : TextField(
                  key: const Key('news-search'),
                  autofocus: true,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: 'Haberlerde ara',
                    border: InputBorder.none,
                  ),
                  onChanged: (value) => setState(() => _query = value),
                ),
          actions: [
            IconButton(
              tooltip: _query == null ? 'Haberlerde ara' : 'Aramayı kapat',
              icon: Icon(_query == null ? Icons.search : Icons.close),
              onPressed: () =>
                  setState(() => _query = _query == null ? '' : null),
            ),
          ],
          centerTitle: true,
          backgroundColor: newsTheme.scaffoldBackgroundColor,
        ),
        body: Column(
          children: [
            _masthead(),
            _categoryTabs(),
            if (_offline) _offlineStrip(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: _newsList(context),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _masthead() {
    final line = Divider(height: 1, color: newsTheme.colorScheme.onSurface);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          Text(
            'Neural Haber',
            textAlign: TextAlign.center,
            style: _headline.copyWith(
              fontSize: 32,
              color: newsTheme.colorScheme.onSurface,
            ),
          ),
          const SizedBox(height: 4),
          line,
          const SizedBox(height: 2),
          line,
        ],
      ),
    );
  }

  Widget _offlineStrip() {
    final colors = newsTheme.colorScheme;
    final time = _cacheTime;
    return Material(
      color: colors.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
        child: Row(
          children: [
            Icon(Icons.cloud_off_outlined, color: colors.onPrimaryContainer),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                time == null
                    ? 'Bağlantı yok. Kayıtlı haberler gösteriliyor.'
                    : 'Bağlantı yok. Son kayıtlı haberler, '
                          '${chatDayLabel(time)} ${formatClock(time)}.',
                style: TextStyle(
                  fontSize: 13,
                  color: colors.onPrimaryContainer,
                ),
              ),
            ),
            TextButton(
              onPressed: _refresh,
              style: TextButton.styleFrom(
                foregroundColor: colors.onPrimaryContainer,
              ),
              child: const Text(
                'Yenile',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openArticle(BuildContext context, FeedItem article) {
    if (_articleOpen) return;
    _articleOpen = true;
    Navigator.of(context)
        .push(
          _newsRoute(
            builder: (_) =>
                _ArticlePage(article: article, onComment: widget.onComment),
          ),
        )
        .whenComplete(() => _articleOpen = false);
  }

  Widget _categoryTabs() {
    final colors = newsTheme.colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: colors.onSurface)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final category in <String?>[
                  null,
                  ..._feed.map((article) => article.category).toSet(),
                ])
                  Semantics(
                    selected: _category == category,
                    button: true,
                    child: InkWell(
                      key: Key('news-tab-${category ?? 'Tümü'}'),
                      onTap: () => setState(() => _category = category),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 14,
                        ),
                        child: Text(
                          category ?? 'Tümü',
                          style: TextStyle(
                            fontWeight: _category == category
                                ? FontWeight.w800
                                : FontWeight.w500,
                            color: _category == category
                                ? colors.primary
                                : colors.onSurface,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Akis: bir buyuk kart, ardindan uc kucuk resimli satirlik bir kart.
  Widget _newsList(BuildContext context) {
    final colors = newsTheme.colorScheme;
    final query = _lower(_query?.trim() ?? '');
    final shown = [
      for (final article in _feed)
        if ((_category == null || article.category == _category) &&
            _lower('${article.title} ${article.body}').contains(query))
          article,
    ];
    if (shown.isEmpty) {
      // Liste olarak kalir ki asagi cekip yenileme calissin.
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(32),
        children: const [
          Text('Haber bulunamadı.', textAlign: TextAlign.center),
        ],
      );
    }
    final blocks = <List<FeedItem>>[];
    for (var i = 0; i < shown.length;) {
      final size = blocks.length.isEven ? 1 : 3;
      blocks.add(shown.skip(i).take(size).toList());
      i += size;
    }
    return ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(10, 10, 10, 32),
      itemCount: blocks.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) => Card(
        margin: EdgeInsets.zero,
        elevation: 0,
        color: colors.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: index.isEven
            ? _leadStory(context, blocks[index].single)
            : Column(
                children: [
                  for (final article in blocks[index]) ...[
                    if (article != blocks[index].first)
                      Divider(height: 1, color: colors.outlineVariant),
                    _storyRow(context, article),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _storyText(BuildContext context, FeedItem article, double size) {
    final colors = newsTheme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          article.title,
          style: _headline.copyWith(fontSize: size, color: colors.onSurface),
        ),
        const SizedBox(height: 6),
        Text(
          '${article.category}, ${readingMinutes(article.body)} dk okuma\n'
          '${_newsMeta(article)}',
          style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
        ),
      ],
    );
  }

  Widget _commentsButton(BuildContext context, FeedItem article) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      style: TextButton.styleFrom(
        foregroundColor: newsTheme.colorScheme.onSurfaceVariant,
      ),
      onPressed: () => _openArticle(context, article),
      icon: const Icon(Icons.chat_bubble_outline, size: 16),
      label: const Text('Yorumlar'),
    ),
  );

  Widget _leadStory(BuildContext context, FeedItem article) => InkWell(
    onTap: () => _openArticle(context, article),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _newsImage(article.image, 190),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: _storyText(context, article, 21),
        ),
        _commentsButton(context, article),
      ],
    ),
  );

  Widget _storyRow(BuildContext context, FeedItem article) => InkWell(
    onTap: () => _openArticle(context, article),
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _storyText(context, article, 16)),
              const SizedBox(width: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: _newsImage(article.image, 76, 76),
              ),
            ],
          ),
        ),
        _commentsButton(context, article),
      ],
    ),
  );
}

class ListViewNewsSettings extends StatelessWidget {
  const ListViewNewsSettings({super.key});
  @override
  Widget build(BuildContext context) => ListView(
    children: const [
      FeatureNotificationSwitch(kind: kNotifNews),
      NotificationPreferenceSwitch(
        preference: 'personal_reminders_enabled',
        title: 'Not hatırlatıcıları',
        description:
            'Kendi notlarına kurduğun alarmlar. Sohbet ve ortak alan bildirimlerini değiştirmez.',
      ),
    ],
  );
}

class _ArticlePage extends StatefulWidget {
  final FeedItem article;
  final bool Function(String) onComment;
  const _ArticlePage({required this.article, required this.onComment});
  @override
  State<_ArticlePage> createState() => _ArticlePageState();
}

class _ArticlePageState extends State<_ArticlePage> {
  final _controller = TextEditingController();
  List<String> _comments = [];
  bool _ready = false;
  static const _sizes = [15.0, 17.0, 20.0, 23.0, 26.0];
  int _size = 1;
  late final Future<void> _loading;
  String get _key => 'neural_comments_${widget.article.id}';
  @override
  void initState() {
    super.initState();
    _loading = _load();
    privateAreaOpen.addListener(_closeIfPrivate);
    WidgetsBinding.instance.addPostFrameCallback((_) => _closeIfPrivate());
  }

  /// Gizli alan acikken bu sayfa ekranda kalmaz (ustte veya altta olsun).
  void _closeIfPrivate() {
    if (!privateAreaOpen.value || !mounted) return;
    final route = ModalRoute.of(context);
    if (route != null && route.isActive) {
      Navigator.of(context).removeRoute(route);
    }
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _comments = prefs.getStringList(_key) ?? [];
        _size = (prefs.getInt('neural_reading_size') ?? 1).clamp(
          0,
          _sizes.length - 1,
        );
        _ready = true;
      });
    }
  }

  Future<void> _submit() async {
    final text = _controller.text.trim();
    if (text.isEmpty) {
      // Bos kutuda sessiz kalinmaz; dugme "calismiyor" gibi gorunuyordu.
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(content: Text('Önce yorumunu yaz.')));
      return;
    }
    // PIN hiçbir zaman yorum olarak kaydedilmez veya gönderilmez. Yorumların
    // yüklenmesini beklemez; buton bu yüzden hiç soluk/basılamaz kalmaz.
    // Klavye once kapanir, sayfa gecisini giris ekrani yapar (onComment).
    FocusManager.instance.primaryFocus?.unfocus();
    bool handled;
    try {
      handled = widget.onComment(text);
    } catch (error, stack) {
      // Gecis hata verirse dugme sessiz kalmaz; hata Ayarlar'da gorulur.
      unawaited(ErrorLog.record(error, stack, where: 'yorum PIN'));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('İşlem tamamlanamadı. Yeniden dene.')),
        );
      }
      return;
    }
    if (handled) {
      if (mounted) _controller.clear();
      return;
    }
    if (!_ready) await _loading;
    if (!mounted) return;
    setState(() => _comments.add(text));
    _controller.clear();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, _comments);
  }

  Future<void> _changeComment(int index, bool remove) async {
    final original = _comments[index];
    final text = remove
        ? null
        : await editMessage(context, original, title: 'Yorumu düzenle');
    if (!mounted || (!remove && text == null)) return;
    // Düzenleme yoluyla da gizli giriş kodları yorumlara kaydedilmez.
    if (!remove && widget.onComment(text!)) {
      FocusManager.instance.primaryFocus?.unfocus();
      return;
    }
    if (index >= _comments.length || _comments[index] != original) return;
    setState(() {
      if (remove) {
        _comments.removeAt(index);
      } else {
        _comments[index] = text!;
      }
    });
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_key, List.of(_comments));
  }

  Future<void> _resize(int step) async {
    setState(() => _size += step);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('neural_reading_size', _size);
  }

  /// Acik ve koyu haber temasi arasinda gecer; secili koyu tema hatirlanir.
  Future<void> _toggleDark() async {
    final prefs = await SharedPreferences.getInstance();
    final current = NewsThemes.selected.value;
    final light = ChatThemes.lightThemes.contains(current);
    if (!light) await prefs.setString('neural_news_dark_theme', current);
    await NewsThemes.choose(
      light ? prefs.getString('neural_news_dark_theme') ?? 'blue' : 'lilac',
    );
    if (mounted) setState(() {});
  }

  Widget _readingTools(ColorScheme colors) {
    final light = colors.brightness == Brightness.light;
    final style = TextButton.styleFrom(
      foregroundColor: colors.onSurface,
      minimumSize: const Size(88, 44),
    );
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          TextButton(
            style: style,
            onPressed: _size > 0 ? () => _resize(-1) : null,
            child: const Text(
              'A−',
              semanticsLabel: 'Yazıyı küçült',
              style: TextStyle(fontFamily: 'serif', fontSize: 16),
            ),
          ),
          TextButton(
            style: style,
            onPressed: _size < _sizes.length - 1 ? () => _resize(1) : null,
            child: const Text(
              'A+',
              semanticsLabel: 'Yazıyı büyüt',
              style: TextStyle(fontFamily: 'serif', fontSize: 22),
            ),
          ),
          TextButton.icon(
            style: style,
            onPressed: _toggleDark,
            icon: Icon(
              light ? Icons.dark_mode_outlined : Icons.light_mode_outlined,
            ),
            label: Text(light ? 'Koyu' : 'Açık'),
          ),
        ],
      ),
    );
  }

  /// Buyuk fotograf, basligi ustunde.
  Widget _hero(FeedItem article) => ConstrainedBox(
    constraints: const BoxConstraints(
      minHeight: 280,
      minWidth: double.infinity,
    ),
    child: Stack(
      alignment: Alignment.bottomLeft,
      children: [
        const Positioned.fill(child: ColoredBox(color: Color(0xff15181d))),
        Positioned.fill(child: _newsImage(article.image, double.infinity)),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 64, 16, 14),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Colors.transparent, Color(0xf005080c)],
              stops: [0, .75],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                article.title,
                style: _headline.copyWith(
                  fontSize: 26,
                  color: Colors.white,
                  shadows: const [Shadow(blurRadius: 8)],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '${article.category}, ${readingMinutes(article.body)} dk okuma',
                style: const TextStyle(color: Colors.white, fontSize: 13),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  @override
  void dispose() {
    privateAreaOpen.removeListener(_closeIfPrivate);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final article = widget.article;
    // id 100 ve üstü sunucudan gelir; kaynağı NASA olmayabilir.
    final builtIn = article.id < 100;
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    return Theme(
      data: newsTheme,
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            title: const Text('Neural Haber', style: _headline),
            centerTitle: true,
          ),
          bottomNavigationBar: Padding(
            padding: EdgeInsets.only(bottom: keyboardInset),
            child: SafeArea(
              top: false,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Klavye acikken yer kalsin diye okuma dugmeleri gizlenir.
                  if (keyboardInset == 0)
                    _readingTools(Theme.of(context).colorScheme),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _controller,
                            minLines: 1,
                            maxLines: 3,
                            scrollPadding: const EdgeInsets.only(bottom: 120),
                            decoration: InputDecoration(
                              hintText: 'Yorumunuzu yazın',
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: _submit,
                          child: const Text('Yorum yap'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          body: ListView(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewPaddingOf(context).bottom + 40,
            ),
            children: [
              _hero(article),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: _articleText(context, article, builtIn),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _articleText(
    BuildContext context,
    FeedItem article,
    bool builtIn,
  ) {
    final colors = Theme.of(context).colorScheme;
    return [
      const SizedBox(height: 20),
      Text(
        article.body,
        style: TextStyle(
          fontFamily: 'serif',
          fontSize: _sizes[_size],
          height: 1.7,
        ),
      ),
      const SizedBox(height: 16),
      Text(
        builtIn
            ? '${_newsMeta(article)} · Türkçe özet\nGörsel: NASA / haber kaynağı.'
            : '${_newsMeta(article)}\nGörsel: haber kaynağı.',
        style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
      ),
      TextButton.icon(
        style: TextButton.styleFrom(padding: EdgeInsets.zero),
        onPressed: () async {
          final uri = Uri.tryParse(article.url);
          final opened = uri != null && await openInAppBrowser(context, uri);
          if (!opened && context.mounted) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('Kaynak açılamadı.')));
          }
        },
        icon: const Icon(Icons.open_in_new, size: 18),
        label: const Text(
          'Kaynakta oku',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      const SizedBox(height: 24),
      Container(
        width: double.infinity,
        padding: const EdgeInsets.only(bottom: 4),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(width: 2, color: colors.onSurface)),
        ),
        child: Text(
          'Yorumlar (${_comments.length})',
          style: _headline.copyWith(fontSize: 20),
        ),
      ),
      for (var i = 0; i < _comments.length; i++)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const CircleAvatar(
                radius: 17,
                child: Icon(Icons.person_outline, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Okuyucu',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(_comments[i]),
                  ],
                ),
              ),
              AboveMenuButton<String>(
                tooltip: 'Yorum seçenekleri',
                onSelected: (value) => _changeComment(i, value == 'delete'),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'edit', child: Text('Düzenle')),
                  PopupMenuItem(value: 'delete', child: Text('Sil')),
                ],
              ),
            ],
          ),
        ),
      if (_comments.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 16),
          child: Text('İlk yorumu sen yaz.'),
        ),
    ];
  }
}
