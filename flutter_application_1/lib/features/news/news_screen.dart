// Haber listesini gösterir.
import '../updates/update_check_tile.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/news_theme.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/widgets/in_app_browser.dart';
import '../media/message_content.dart';
import 'news_notes.dart';
import '../games/sudoku_screen.dart';
import '../games/sliding_puzzle_screen.dart';
import '../games/block_blast_screen.dart';
import '../../core/notifications/notif_prefs.dart';
import '../../core/diagnostics/error_log.dart';
import 'dart:async';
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

class _NewsScreenState extends State<_NewsScreen> {
  String? _category;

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
    _newsNotifications().catchError((Object _) {});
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
                const UpdateCheckTile(),
                ListTile(
                  leading: const Icon(Icons.palette_outlined),
                  title: const Text('Tema'),
                  onTap: () {
                    Navigator.pop(context);
                    showNewsThemePicker(context);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.note_alt_outlined),
                  title: const Text('Kendime Notlar'),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push<void>(
                      context,
                      _newsRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(title: const Text('Kendime Notlar')),
                          body: const SingleChildScrollView(
                            padding: EdgeInsets.all(20),
                            child: NewsNotes(article: 0),
                          ),
                        ),
                      ),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.grid_on),
                  title: const Text('Sudoku'),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push<void>(
                      context,
                      _newsRoute(builder: (_) => const SudokuScreen()),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.view_module_outlined),
                  title: const Text('15 Taş Bulmacası'),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push<void>(
                      context,
                      _newsRoute(builder: (_) => const SlidingPuzzleScreen()),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.grid_view_outlined),
                  title: const Text('Blok Bulmacası'),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push<void>(
                      context,
                      _newsRoute(builder: (_) => const BlockBlastScreen()),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.folder_outlined),
                  title: const Text('Ders Notlarım'),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push<void>(
                      context,
                      _newsRoute(builder: (_) => const PersonalCoursesScreen()),
                    );
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: const Text('Haber ve hatırlatıcı ayarları'),
                  onTap: () {
                    Navigator.pop(context);
                    Navigator.push<void>(
                      context,
                      _newsRoute(
                        builder: (_) => Scaffold(
                          appBar: AppBar(
                            title: const Text('Haber ve hatırlatıcı ayarları'),
                          ),
                          body: const ListViewNewsSettings(),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
        appBar: AppBar(
          title: const Text('Neural Haber'),
          backgroundColor: newsTheme.colorScheme.surfaceContainer,
        ),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'Gündeme bir bakış',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: newsTheme.colorScheme.onSurface,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Bilim • Uzay • Keşif',
              style: TextStyle(color: newsTheme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 24),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Tümü'),
                  selected: _category == null,
                  onSelected: (_) => setState(() => _category = null),
                ),
                for (final category
                    in _articles.map((article) => article.$1).toSet())
                  ChoiceChip(
                    label: Text(category),
                    selected: _category == category,
                    onSelected: (_) => setState(() => _category = category),
                  ),
              ],
            ),
            const SizedBox(height: 20),
            for (var i = 0; i < _articles.length; i++)
              if (_category == null || _articles[i].$1 == _category)
                Card(
                  color: newsTheme.colorScheme.surfaceContainer,
                  margin: const EdgeInsets.only(bottom: 18),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () {
                      if (_articleOpen) return;
                      _articleOpen = true;
                      Navigator.of(context)
                          .push(
                            _newsRoute(
                              builder: (_) => Theme(
                                data: newsTheme,
                                child: _ArticlePage(
                                  index: i,
                                  onComment: widget.onComment,
                                ),
                              ),
                            ),
                          )
                          .whenComplete(() => _articleOpen = false);
                    },
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Image.asset(
                            _articles[i].$7,
                            height: 180,
                            width: double.infinity,
                            fit: BoxFit.cover,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'NASA • ${_articles[i].$5}',
                            style: TextStyle(
                              color: newsTheme.colorScheme.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _articles[i].$1.toUpperCase(),
                            style: TextStyle(
                              color: newsTheme.colorScheme.primary,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _articles[i].$2,
                            style: TextStyle(
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                              color: newsTheme.colorScheme.onSurface,
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Row(
                            children: [
                              Text('Devamını oku'),
                              Spacer(),
                              Icon(Icons.chat_bubble_outline, size: 18),
                              SizedBox(width: 6),
                              Text('Yorumlar'),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
          ],
        ),
      ),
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
  final int index;
  final bool Function(String) onComment;
  const _ArticlePage({required this.index, required this.onComment});
  @override
  State<_ArticlePage> createState() => _ArticlePageState();
}

class _ArticlePageState extends State<_ArticlePage> {
  final _controller = TextEditingController();
  List<String> _comments = [];
  bool _ready = false;
  late final Future<void> _loading;
  String get _key => 'neural_comments_${widget.index}';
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

  @override
  void dispose() {
    privateAreaOpen.removeListener(_closeIfPrivate);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final article = _articles[widget.index];
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    return Theme(
      data: newsTheme,
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('Neural Haber')),
          bottomNavigationBar: Padding(
            padding: EdgeInsets.only(bottom: keyboardInset),
            child: SafeArea(
              top: false,
              child: Padding(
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
                        decoration: const InputDecoration(
                          hintText: 'Yorumunuzu yazın',
                          border: OutlineInputBorder(),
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
            ),
          ),
          body: ListView(
            padding: EdgeInsets.fromLTRB(
              24,
              24,
              24,
              MediaQuery.viewPaddingOf(context).bottom + 40,
            ),
            children: [
              Image.asset(article.$7, height: 220, fit: BoxFit.cover),
              const SizedBox(height: 16),
              Text(
                'NASA • ${article.$5}',
                style: TextStyle(color: newsTheme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Text(
                article.$1,
                style: TextStyle(color: newsTheme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Text(
                article.$2,
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 24),
              Text(
                article.$3,
                style: const TextStyle(fontSize: 17, height: 1.7),
              ),
              const SizedBox(height: 16),
              const Text('Görsel: NASA / haber kaynağı. Türkçe özet.'),
              TextButton.icon(
                onPressed: () async {
                  final uri = Uri.tryParse(article.$6);
                  final opened =
                      uri != null && await openInAppBrowser(context, uri);
                  if (!opened && context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Kaynak açılamadı.')),
                    );
                  }
                },
                icon: const Icon(Icons.open_in_new),
                label: const Text('Kaynağı oku • NASA'),
              ),
              const SizedBox(height: 32),
              const SizedBox(height: 24),
              const Divider(),
              const Text(
                'Yorumlar',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              for (var i = 0; i < _comments.length; i++)
                ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.person_outline),
                  ),
                  title: const Text('Okuyucu'),
                  subtitle: Text(_comments[i]),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Yorumu sil',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _changeComment(i, true),
                      ),
                      PopupMenuButton<String>(
                        tooltip: 'Yorum seçenekleri',
                        onSelected: (value) =>
                            _changeComment(i, value == 'delete'),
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
            ],
          ),
        ),
      ),
    );
  }
}
