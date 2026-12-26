// Sohbet teması ve turuncu ana rengi tutar.
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../features/starred/starred_messages.dart';
import '../../features/chat/chat_downloads.dart';
import '../../features/chat/message_selection.dart';
import '../../features/chat/conversation_style.dart';
import '../../features/media/media_expiry_scope.dart';
import '../../features/contacts/chat_presence.dart';

class ThemeSelection extends ValueNotifier<String> {
  ThemeSelection(super.value);
  void refresh() => notifyListeners();
}

/// Ozel temanin istege bagli ayrintilari; null olan alan "Otomatik" demektir.
class ThemeDetails {
  final int? sent, received, background;
  final double? radius, fontScale;
  const ThemeDetails({
    this.sent,
    this.received,
    this.background,
    this.radius,
    this.fontScale,
  });
  static const defaultRadius = 18.0;

  Map<String, dynamic> toJson() => {
    if (sent != null) 'sent': sent,
    if (received != null) 'received': received,
    if (background != null) 'background': background,
    if (radius != null) 'radius': radius,
    if (fontScale != null) 'fontScale': fontScale,
  };

  factory ThemeDetails.fromJson(Map raw) {
    int? color(String key) =>
        raw[key] is int ? 0xff000000 | (raw[key] as int) : null;
    double? number(String key, double min, double max) => raw[key] is num
        ? (raw[key] as num).toDouble().clamp(min, max).toDouble()
        : null;
    return ThemeDetails(
      sent: color('sent'),
      received: color('received'),
      background: color('background'),
      radius: number('radius', 0, 28),
      fontScale: number('fontScale', .85, 1.4),
    );
  }
}

/// Mesaj balonunun temadan gelen ayarlari.
class BubbleStyle extends ThemeExtension<BubbleStyle> {
  final Color? received;
  final double? radius, fontScale;
  const BubbleStyle({this.received, this.radius, this.fontScale});
  @override
  BubbleStyle copyWith({Color? received, double? radius, double? fontScale}) =>
      BubbleStyle(
        received: received ?? this.received,
        radius: radius ?? this.radius,
        fontScale: fontScale ?? this.fontScale,
      );
  @override
  BubbleStyle lerp(BubbleStyle? other, double t) =>
      t < .5 || other == null ? this : other;
}

/// Kullanicinin adlandirip kaydettigi ozel tema.
class SavedCustomTheme {
  final String id, name;
  final int color;
  final bool dark;
  final ThemeDetails details;
  const SavedCustomTheme({
    required this.id,
    required this.name,
    required this.color,
    required this.dark,
    this.details = const ThemeDetails(),
  });
  String get key => 'custom:$id';
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    'dark': dark,
    ...details.toJson(),
  };
  static SavedCustomTheme? fromJson(Object? raw) {
    if (raw is! Map ||
        raw['id'] is! String ||
        raw['name'] is! String ||
        raw['color'] is! int ||
        raw['dark'] is! bool) {
      return null;
    }
    return SavedCustomTheme(
      id: raw['id'] as String,
      name: raw['name'] as String,
      color: 0xff000000 | (raw['color'] as int),
      dark: raw['dark'] as bool,
      details: ThemeDetails.fromJson(raw),
    );
  }
}

class ChatThemes {
  static final selected = ThemeSelection('pastel');
  static int? accent;
  static double roundness = 14;
  static Future<void>? _loading;
  static final Map<String, ThemeData> _cache = {};
  static const names = {
    'lilac': 'Leylak',
    'pastel': 'Pastel mavi',
    'blue': 'Gece mavisi',
    'moon': 'Ay ışığı',
    'rose': 'Pudra',
    'love': 'Love',
    'orange': 'Turuncu',
  };

  /// Kaydedilen ozel temalar (menude adlariyla gorunur).
  static final customThemes = ValueNotifier<List<SavedCustomTheme>>(const []);
  static const _customThemesKey = 'neural_chat_custom_themes';
  static const maxCustomThemes = 20;

  static SavedCustomTheme? customTheme(String key) {
    if (!key.startsWith('custom:')) return null;
    final id = key.substring('custom:'.length);
    for (final theme in customThemes.value) {
      if (theme.id == id) return theme;
    }
    return null;
  }

  /// Menude gorunen ad (hazir tema veya kaydedilen ozel tema).
  static String displayName(String key) =>
      names[key] ??
      customTheme(key)?.name ??
      (key == 'custom' ? 'Özel renk' : key);

  static Future<void> _saveCustomThemes(List<SavedCustomTheme> list) async {
    customThemes.value = List.unmodifiable(list);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _customThemesKey,
      jsonEncode([for (final theme in list) theme.toJson()]),
    );
    _cache.removeWhere((key, _) => key.startsWith('custom:'));
  }

  /// Yeni ozel tema kaydeder veya [id] verilirse gunceller; tema anahtarini dondurur.
  static Future<String> saveCustomTheme({
    String? id,
    required String name,
    required int color,
    required bool dark,
    ThemeDetails details = const ThemeDetails(),
  }) async {
    final clean = name.trim();
    if (clean.isEmpty || clean.length > 30) {
      throw ArgumentError('Tema adı 1–30 karakter olmalı.');
    }
    final list = [...customThemes.value];
    final index = id == null ? -1 : list.indexWhere((t) => t.id == id);
    if (index < 0 && list.length >= maxCustomThemes) {
      throw StateError('En fazla $maxCustomThemes özel tema kaydedilebilir.');
    }
    final theme = SavedCustomTheme(
      id: index >= 0
          ? id!
          : DateTime.now().microsecondsSinceEpoch.toRadixString(36),
      name: clean,
      color: 0xff000000 | color,
      dark: dark,
      details: details,
    );
    if (index >= 0) {
      list[index] = theme;
    } else {
      list.add(theme);
    }
    await _saveCustomThemes(list);
    selected.refresh();
    return theme.key;
  }

  /// Ozel temayi siler; seciliyse hazir bir temaya donulur.
  static Future<void> deleteCustomTheme(String id) async {
    await _saveCustomThemes([
      for (final theme in customThemes.value)
        if (theme.id != id) theme,
    ]);
    if (selected.value == 'custom:$id') await choose(fallbackTheme);
    selected.refresh();
  }

  static const fallbackTheme = 'pastel';

  /// Kaldirilan temalar (1.18.8): kaydi bunlarda kalan kullanici en yakin
  /// temaya tasinir, uygulama bozulmaz.
  static const removedThemes = {
    'dark': 'blue',
    'light': 'lilac',
    'mist': 'lilac',
    'purple': 'moon',
    'peach': 'lilac',
    'mint': 'lilac',
  };

  /// Kayitli tema adini gecerli bir temaya cevirir (bilinmeyen: null).
  static String? validTheme(String? saved) {
    final value = removedThemes[saved] ?? saved;
    if (value == null) return null;
    if (names.containsKey(value)) return value;
    // Eski tek "Ozel renk" secimi, kaydedilen "Ozel renk" temasina tasinir.
    if (value == 'custom') {
      return customTheme(_legacyKey) != null ? _legacyKey : 'custom';
    }
    return customTheme(value) != null ? value : null;
  }

  static const _legacyKey = 'custom:legacy';

  /// Kullanıcının hex koduyla seçtiği renk ('custom' teması). Varsayılan şeftali.
  static int customColor = defaultCustomColor;
  static const int defaultCustomColor = 0xffff9a76;
  static const _customKey = 'neural_chat_custom_color';

  /// Özel temanın Karanlık mı Aydınlık mı kurulacağı (kullanıcı seçer).
  static bool customDark = false;
  static const _customDarkKey = 'neural_chat_custom_dark';

  /// Aydınlık kalan tek tema; geri kalanlar siyah/koyu yapıdadır.
  static const lightThemes = {'lilac'};

  /// "#FF8800", "ff8800", "#F80" biçimlerini kabul eder; saydamlık her zaman tam.
  static int? parseHexColor(String input) {
    var text = input.trim();
    if (text.startsWith('#')) text = text.substring(1);
    if (!RegExp(r'^([0-9a-fA-F]{3}|[0-9a-fA-F]{6})$').hasMatch(text)) {
      return null;
    }
    if (text.length == 3) text = text.split('').map((c) => '$c$c').join();
    return 0xff000000 | int.parse(text, radix: 16);
  }

  static String hexOf(int color) =>
      '#${(color & 0xffffff).toRadixString(16).padLeft(6, '0').toUpperCase()}';

  static Future<void> chooseCustomColor(int color, {bool? dark}) async {
    customColor = 0xff000000 | color;
    customDark = dark ?? Color(customColor).computeLuminance() < .18;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_customKey, customColor);
    await prefs.setBool(_customDarkKey, customDark);
    selected.refresh();
  }

  static Future<void> load() => _loading ??= _load();
  @visibleForTesting
  static Future<void> reloadForTest() => _loading = _load();
  static Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    accent = null;
    roundness = 14;
    customColor = prefs.getInt(_customKey) ?? defaultCustomColor;
    // Eski kayitlarda secim yok: rengin acikligina gore karar verilir.
    customDark =
        prefs.getBool(_customDarkKey) ??
        Color(customColor).computeLuminance() < .18;
    var list = <SavedCustomTheme>[];
    try {
      final raw = jsonDecode(prefs.getString(_customThemesKey) ?? '[]');
      if (raw is List) {
        list = raw
            .map(SavedCustomTheme.fromJson)
            .whereType<SavedCustomTheme>()
            .toList();
      }
    } catch (_) {}
    customThemes.value = List.unmodifiable(list);
    // 1.18.8 ve oncesi: tek "Ozel renk" secildiyse adli tema olarak kaydedilir.
    if (prefs.getString('neural_chat_theme') == 'custom' &&
        customTheme(_legacyKey) == null) {
      await _saveCustomThemes([
        ...list,
        SavedCustomTheme(
          id: 'legacy',
          name: 'Özel renk',
          color: customColor,
          dark: customDark,
        ),
      ]);
    }
    final saved = prefs.getString('neural_chat_theme');
    final valid = validTheme(saved);
    if (valid != null) {
      selected.value = valid;
      if (valid != saved) await prefs.setString('neural_chat_theme', valid);
    }
    selected.refresh();
  }

  static Future<void> choose(String value) async {
    selected.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('neural_chat_theme', value);
  }

  static ThemeData theme(String value) {
    final custom = customTheme(value);
    final key =
        '$value:$accent:$roundness${value == 'custom' ? ':$customColor:$customDark' : ''}'
        '${custom == null ? '' : ':${custom.color}:${custom.dark}'}';
    return _cache.putIfAbsent(key, () => _buildTheme(value));
  }

  static ThemeData conversationTheme(String value) {
    final scheme = theme(value).colorScheme;
    // Build text/icon defaults from this scheme too: copying a dark theme and
    // only replacing its colors leaves white controls on the light reference.
    return ThemeData(useMaterial3: true, colorScheme: scheme).copyWith(
      extensions: theme(value).extensions.values,
      scaffoldBackgroundColor: scheme.surface,
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 1,
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 18,
          fontWeight: FontWeight.w600,
        ),
        iconTheme: IconThemeData(color: scheme.primary),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerLowest,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    );
  }

  /// Kaydedilmemis taslagin temasi (canli onizleme icin).
  static ThemeData previewTheme(SavedCustomTheme draft) =>
      _buildTheme(draft.key, draft);

  static ThemeData _buildTheme(String requested, [SavedCustomTheme? draft]) {
    final saved = draft ?? customTheme(requested);
    // Silinmis bir ozel tema istenirse hazir tema kullanilir.
    final value = saved != null
        ? requested
        : requested.startsWith('custom:')
        ? fallbackTheme
        : requested;
    final seed = saved != null
        ? Color(saved.color)
        : value == 'love'
        ? const Color(0xff8a0a14)
        : value == 'orange'
        ? const Color(0xfff77737)
        : value == 'lilac'
        ? const Color(0xffb9a6e8)
        : value == 'custom'
        ? Color(customColor)
        : accent != null
        ? Color(accent!)
        : value == 'pastel'
        ? const Color(0xff83abc5)
        : value == 'moon'
        ? const Color(0xff9c86ed)
        : value == 'rose'
        ? const Color(0xffc68b9d)
        : value == 'blue'
        ? const Color(0xff608dcc)
        : const Color(0xff479c86);
    final light = saved != null ? !saved.dark : _isLight(value);
    var scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: light ? Brightness.light : Brightness.dark,
      // Soft ve özel temalarda seçilen ton soluklaşmadan korunur.
      dynamicSchemeVariant: ['lilac', 'custom'].contains(value) || saved != null
          ? DynamicSchemeVariant.fidelity
          : DynamicSchemeVariant.tonalSpot,
    );
    if (!light) scheme = _black(scheme);
    if (value == 'love') {
      // Ay isigi duzeni: siyah zemin, mor yerine koyu ve asil kan kirmizisi.
      // Vurgu #E5586A siyahta okunur (5.5), balon #7A0C17 beyaz yaziyla 11:1.
      scheme = scheme.copyWith(
        primary: const Color(0xffe5586a),
        onPrimary: Colors.black,
        primaryContainer: const Color(0xff7a0c17),
        secondaryContainer: const Color(0xff4a0a10),
      );
    }
    if (value == 'orange') {
      // Ana renk #D46F11 (siyahta canli ve okunur). Gonderilen balon soluk
      // kahverengi yerine canli koyu turuncu #A64007: beyaz yazi 6.3:1,
      // "okundu" mavisi 4.6:1; goz yormaz.
      scheme = scheme.copyWith(
        primary: const Color(0xffd46f11),
        onPrimary: const Color(0xff1f0e02),
        primaryContainer: const Color(0xffa64007),
        secondaryContainer: const Color(0xff6b2c05),
      );
    }
    // Karanlik temalarda yazilar beyaz, aydinlik temalarda siyah. Balon ve
    // gonder dugmesi zemini bu yaziyla en az 4.5 kontrasta getirilir.
    final text = light ? Colors.black : Colors.white;
    final details = saved?.details ?? const ThemeDetails();
    // Secilen renkler de yazi okunacak kadar acilir veya koyulastirilir.
    Color? readable(int? color) =>
        color == null ? null : _behind(Color(color), text);
    scheme = scheme.copyWith(
      surface: readable(details.background),
      onSurface: text,
      primaryContainer:
          readable(details.sent) ?? _behind(scheme.primaryContainer, text),
      onPrimaryContainer: text,
      secondaryContainer: _behind(scheme.secondaryContainer, text),
      onSecondaryContainer: text,
    );
    return ThemeData(
      useMaterial3: true,
      extensions: [
        BubbleStyle(
          received: readable(details.received),
          radius: details.radius,
          fontScale: details.fontScale,
        ),
      ],
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      cardTheme: CardThemeData(
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(roundness),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(roundness),
          ),
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surfaceContainer,
        foregroundColor: scheme.onSurface,
      ),
    );
  }
}

bool _isLight(String value) {
  if (value == 'custom') return !ChatThemes.customDark;
  final saved = ChatThemes.customTheme(value);
  if (saved != null) return !saved.dark;
  return ChatThemes.lightThemes.contains(value);
}

/// [background] rengini, ustundeki [text] en az 4.5 kontrastla okunacak
/// kadar koyulastirir (beyaz yazi) veya acar (siyah yazi); ton korunur.
Color _behind(Color background, Color text) {
  double contrast(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
  }

  var hsl = HSLColor.fromColor(background);
  final darken = text.computeLuminance() > .5;
  for (var i = 0; i < 40 && contrast(hsl.toColor(), text) < 4.5; i++) {
    hsl = hsl.withLightness(
      (hsl.lightness + (darken ? -.02 : .02)).clamp(0.0, 1.0),
    );
  }
  return hsl.toColor();
}

/// Koyu temalarin ortak siyah yapisi: zemin ve paneller notr siyah tonlari,
/// renk yalnizca vurgu ve gonderilen balonda kalir (her koyu tema ayni gri
/// zeminde bogulmaz, ayrica OLED ekranda daha az pil harcar).
ColorScheme _black(ColorScheme scheme) => scheme.copyWith(
  surface: const Color(0xff0d0d0e),
  onSurface: const Color(0xfff1f1f2),
  onSurfaceVariant: const Color(0xffc4c4c8),
  surfaceContainerLowest: const Color(0xff060606),
  surfaceContainerLow: const Color(0xff131314),
  surfaceContainer: const Color(0xff19191b),
  surfaceContainerHigh: const Color(0xff222225),
  surfaceContainerHighest: const Color(0xff2c2c30),
  outlineVariant: const Color(0xff3a3a3f),
);

class ChatScaffold extends StatefulWidget {
  final bool conversationStyle;
  final String? starsSource;
  final PreferredSizeWidget? appBar;
  final Widget? body;
  final Widget? bottomNavigationBar;
  final Color? backgroundColor;
  const ChatScaffold({
    super.key,
    this.conversationStyle = false,
    this.starsSource,
    this.appBar,
    this.body,
    this.bottomNavigationBar,
    this.backgroundColor,
  });
  @override
  State<ChatScaffold> createState() => _ChatScaffoldState();
}

class _ChatScaffoldState extends State<ChatScaffold> {
  @override
  void initState() {
    super.initState();
    ChatThemes.load();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: ChatThemes.selected,
    builder: (_, value, child) => Theme(
      data: widget.starsSource != null || widget.conversationStyle
          ? ChatThemes.conversationTheme(value)
          : ChatThemes.theme(value),
      child: _withStars(
        Scaffold(
          // The composer already reserves the keyboard inset below itself.
          resizeToAvoidBottomInset: widget.bottomNavigationBar == null,
          appBar: widget.appBar,
          // Yazi kutusu (imlec, harf girisi) ile mesaj listesi ayri katmanlarda
          // cizilir: her harfte/imlec yanip sondukce liste yeniden boyanmaz.
          body: widget.starsSource == null
              ? _layer(widget.body)
              : LayoutBuilder(
                  builder: (context, constraints) => Column(
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: constraints.maxHeight * .35,
                        ),
                        child: ChatDownloadRequests(
                          key: ValueKey(widget.starsSource),
                          sourceKey: widget.starsSource!,
                        ),
                      ),
                      Expanded(
                        child: _layer(widget.body) ?? const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
          bottomNavigationBar: _layer(widget.bottomNavigationBar),
        ),
      ),
    ),
  );
  static Widget? _layer(Widget? child) =>
      child == null ? null : RepaintBoundary(child: child);
  Widget _withStars(Widget child) => widget.starsSource == null
      ? child
      : MessageStarsScope(
          key: ValueKey(widget.starsSource),
          sourceKey: widget.starsSource!,
          child: MessageSelectionScope(
            key: ValueKey(widget.starsSource),
            child: MediaExpiryScope(
              key: ValueKey(widget.starsSource),
              source: widget.starsSource!,
              child: ChatPresenceSession(child: child),
            ),
          ),
        );
}

class ChatThemeButton extends StatelessWidget {
  const ChatThemeButton({super.key});
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Sohbet teması',
    icon: const Icon(Icons.palette_outlined),
    onPressed: () => showDialog<void>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Sohbet teması'),
        children: themePickerOptions(
          ctx,
          selected: ChatThemes.selected.value,
          onChoose: (value) async {
            Navigator.pop(ctx);
            await chooseThemeOption(context, value, ChatThemes.choose);
          },
        ),
      ),
    ),
  );
}

/// Tema secim listesi: "Aydinlik Temalar" ve "Karanlik Temalar" basliklari
/// altinda hazir temalar ve kaydedilen ozel temalar (adlariyla); en altta
/// "Yeni özel tema". Ozel temanin yanindaki kalemle duzenlenir veya silinir.
/// [onChoose] secilen anahtari alir: tema anahtari, 'custom' (yeni) veya
/// `edit:<id>`. Islemi [chooseThemeOption] yapar.
List<Widget> themePickerOptions(
  BuildContext context, {
  required String selected,
  required Future<void> Function(String value) onChoose,
}) {
  final style = Theme.of(context).textTheme.labelLarge?.copyWith(
    color: Theme.of(context).colorScheme.primary,
    fontWeight: FontWeight.w700,
  );
  Widget header(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
    child: Text(text, style: style),
  );
  Widget option(String key) => SimpleDialogOption(
    key: Key('theme-option-$key'),
    onPressed: () => onChoose(key),
    child: Text('${selected == key ? '✓ ' : ''}${ChatThemes.displayName(key)}'),
  );
  Widget custom(SavedCustomTheme theme) => SimpleDialogOption(
    key: Key('theme-option-${theme.key}'),
    onPressed: () => onChoose(theme.key),
    child: Row(
      children: [
        CircleAvatar(radius: 8, backgroundColor: Color(theme.color)),
        const SizedBox(width: 10),
        Expanded(
          child: Text('${selected == theme.key ? '✓ ' : ''}${theme.name}'),
        ),
        IconButton(
          key: Key('theme-edit-${theme.id}'),
          tooltip: 'Düzenle veya sil',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.edit_outlined, size: 18),
          onPressed: () => onChoose('edit:${theme.id}'),
        ),
      ],
    ),
  );
  final customs = ChatThemes.customThemes.value;
  return [
    header('Aydınlık Temalar'),
    for (final key in ChatThemes.names.keys.where(
      ChatThemes.lightThemes.contains,
    ))
      option(key),
    for (final theme in customs.where((t) => !t.dark)) custom(theme),
    header('Karanlık Temalar'),
    for (final key in ChatThemes.names.keys.where(
      (k) => !ChatThemes.lightThemes.contains(k),
    ))
      option(key),
    for (final theme in customs.where((t) => t.dark)) custom(theme),
    const Divider(),
    SimpleDialogOption(
      key: const Key('theme-option-custom'),
      onPressed: () => onChoose('custom'),
      child: const Row(
        children: [
          Icon(Icons.add, size: 18),
          SizedBox(width: 8),
          Text('Yeni özel tema'),
        ],
      ),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      child: Text(
        'Ad verirsin, rengi seçer veya kodunu yazarsın, Karanlık ya da Aydınlık seçersin; kaydedilen tema bu listede kalır.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ),
  ];
}

Future<bool> confirmThemeDelete(BuildContext context, String name) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Temayı sil'),
        content: Text('"$name" teması silinecek. Emin misin?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Vazgeç'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Sil', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    ) ==
    true;

/// Menudeki secimi uygular: hazir/ozel temayi secer, yeni ozel tema kaydeder
/// ya da var olani duzenler/siler. [apply] secilen tema anahtarini kaydeder.
Future<void> chooseThemeOption(
  BuildContext context,
  String value,
  Future<void> Function(String key) apply,
) async {
  if (value != 'custom' && !value.startsWith('edit:')) return apply(value);
  final editing = value.startsWith('edit:')
      ? ChatThemes.customTheme('custom:${value.substring(5)}')
      : null;
  final choice = await showCustomColorDialog(context, initial: editing);
  if (choice == null) return;
  if (choice.delete) {
    if (editing == null || !context.mounted) return;
    if (await confirmThemeDelete(context, editing.name)) {
      await ChatThemes.deleteCustomTheme(editing.id);
    }
    return;
  }
  try {
    final key = await ChatThemes.saveCustomTheme(
      id: editing?.id,
      name: choice.name,
      color: choice.color,
      dark: choice.dark,
      details: choice.details,
    );
    await apply(key);
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            '$error'.replaceFirst(RegExp(r'^\w+(Error|Exception): '), ''),
          ),
        ),
      );
    }
  }
}

/// Özel tema penceresinin sonucu.
class CustomThemeChoice {
  final int color;
  final bool dark;
  final String name;
  final bool delete;
  final ThemeDetails details;
  const CustomThemeChoice(
    this.color, {
    required this.dark,
    this.name = 'Özel tema',
    this.delete = false,
    this.details = const ThemeDetails(),
  });
}

/// Özel tema penceresi: ad, renk (hex kodu veya görsel renk seçici) ve
/// Karanlık / Aydınlık. Geçersiz kodda veya ad boşken Kaydet kapalı kalır.
Future<CustomThemeChoice?> showCustomColorDialog(
  BuildContext context, {
  SavedCustomTheme? initial,
}) => showDialog<CustomThemeChoice>(
  context: context,
  builder: (_) => CustomColorDialog(initial: initial),
);

class CustomColorDialog extends StatefulWidget {
  final SavedCustomTheme? initial;
  const CustomColorDialog({super.key, this.initial});
  @override
  State<CustomColorDialog> createState() => _CustomColorDialogState();
}

class _CustomColorDialogState extends State<CustomColorDialog> {
  late final _name = TextEditingController(text: widget.initial?.name ?? '');
  late final _text = TextEditingController(
    text: ChatThemes.hexOf(widget.initial?.color ?? ChatThemes.customColor),
  );
  late bool _dark = widget.initial?.dark ?? ChatThemes.customDark;
  late HSVColor _hsv = HSVColor.fromColor(
    Color(widget.initial?.color ?? ChatThemes.customColor),
  );
  int? get _color => ChatThemes.parseHexColor(_text.text);

  late final _initial = widget.initial?.details ?? const ThemeDetails();
  late int? _sent = _initial.sent;
  late int? _received = _initial.received;
  late int? _background = _initial.background;
  late double? _radius = _initial.radius;
  late double? _fontScale = _initial.fontScale;

  /// Renk secicisi acik olan satir.
  String? _open;

  /// Acik satirin kod kutusu; ayni anda tek satir acik oldugu icin tek yeter.
  final _detailText = TextEditingController();

  bool get _detailInvalid =>
      _open != null &&
      _detailText.text.trim().isNotEmpty &&
      ChatThemes.parseHexColor(_detailText.text) == null;

  // Pencere acildigindaki renkler; "Sifirla" bunlara doner.
  late final int _startColor =
      widget.initial?.color ?? ChatThemes.customColor;
  late final bool _startDark = widget.initial?.dark ?? ChatThemes.customDark;

  bool get _colorsChanged =>
      _text.text != ChatThemes.hexOf(_startColor) ||
      _dark != _startDark ||
      _sent != _initial.sent ||
      _received != _initial.received ||
      _background != _initial.background ||
      _detailInvalid;

  void _reset() => setState(() {
    _text.text = ChatThemes.hexOf(_startColor);
    _hsv = HSVColor.fromColor(Color(_startColor));
    _dark = _startDark;
    _sent = _initial.sent;
    _received = _initial.received;
    _background = _initial.background;
    _open = null;
  });

  ThemeDetails get _details => ThemeDetails(
    sent: _sent,
    received: _received,
    background: _background,
    radius: _radius,
    fontScale: _fontScale,
  );

  Widget _preview() {
    final theme = ChatThemes.previewTheme(
      SavedCustomTheme(
        id: 'preview',
        name: '',
        color: _color ?? _hsv.toColor().toARGB32(),
        dark: _dark,
        details: _details,
      ),
    );
    final style = theme.extension<BubbleStyle>()!;
    final colors = ConversationColors(theme.colorScheme, style.received);
    final radius = Radius.circular(style.radius ?? ThemeDetails.defaultRadius);
    final tail = Radius.circular(
      (style.radius ?? ThemeDetails.defaultRadius).clamp(0, 4).toDouble(),
    );
    Widget bubble(String text, {required bool mine}) => Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 3),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: mine ? colors.sent : colors.received,
          borderRadius: BorderRadius.only(
            topLeft: radius,
            topRight: radius,
            bottomLeft: mine ? radius : tail,
            bottomRight: mine ? tail : radius,
          ),
        ),
        child: Text(
          text,
          style: TextStyle(
            color: mine ? colors.onSent : colors.onReceived,
            fontSize: 15 * (style.fontScale ?? 1),
          ),
        ),
      ),
    );
    return Container(
      key: const Key('custom-theme-preview'),
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: colors.background,
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          bubble('Akşam ne yapalım?', mine: false),
          bubble('Film seçme sırası sende', mine: true),
        ],
      ),
    );
  }

  Widget _colorRow(
    String id,
    String label,
    int? value,
    ValueChanged<int?> set,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ListTile(
        key: Key('custom-theme-$id'),
        contentPadding: EdgeInsets.zero,
        leading: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: value == null ? null : Color(value),
            border: Border.all(color: Theme.of(context).colorScheme.outline),
          ),
        ),
        title: Text(label),
        subtitle: Text(value == null ? 'Otomatik' : ChatThemes.hexOf(value)),
        trailing: Icon(_open == id ? Icons.expand_less : Icons.expand_more),
        onTap: () => setState(() {
          _open = _open == id ? null : id;
          _detailText.text = value == null ? '' : ChatThemes.hexOf(value);
        }),
      ),
      if (_open == id) ...[
        TextField(
          key: Key('custom-theme-$id-hex'),
          controller: _detailText,
          maxLength: 7,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: 'Renk kodu (hex)',
            hintText: '#FF9A76',
            counterText: '',
            errorText: _detailInvalid ? 'Örnek: #FF9A76 veya #F97' : null,
          ),
          onChanged: (text) => setState(() {
            final parsed = ChatThemes.parseHexColor(text);
            if (parsed != null) set(parsed);
          }),
        ),
        const SizedBox(height: 8),
        HsvColorPicker(
          value: HSVColor.fromColor(Color(value ?? _color ?? 0xff83abc5)),
          onChanged: (hsv) => setState(() {
            final picked = hsv.toColor().toARGB32();
            set(picked);
            _detailText.text = ChatThemes.hexOf(picked);
          }),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: value == null && !_detailInvalid
                ? null
                : () => setState(() {
                    set(null);
                    _detailText.clear();
                  }),
            child: const Text('Otomatiğe dön'),
          ),
        ),
      ],
    ],
  );

  @override
  void initState() {
    super.initState();
    _name.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _name.dispose();
    _text.dispose();
    _detailText.dispose();
    super.dispose();
  }

  void _pick(HSVColor hsv) => setState(() {
    _hsv = hsv;
    _text.text = ChatThemes.hexOf(hsv.toColor().toARGB32());
  });

  @override
  Widget build(BuildContext context) {
    final color = _color;
    final name = _name.text.trim();
    // Yeterli yukseklik varsa onizleme ustte sabit kalir, yoksa kayar.
    final pinned =
        MediaQuery.sizeOf(context).height -
            MediaQuery.viewInsetsOf(context).bottom >=
        700;
    final form = SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const Key('custom-theme-name'),
              controller: _name,
              maxLength: 30,
              decoration: const InputDecoration(
                labelText: 'Tema adı',
                hintText: 'Örnek: Gece turuncusu',
              ),
            ),
            TextField(
              key: const Key('custom-color-hex'),
              controller: _text,
              maxLength: 7,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Renk kodu (hex)',
                hintText: '#FF9A76',
                counterText: '',
                errorText: color == null ? 'Örnek: #FF9A76 veya #F97' : null,
                suffixIcon: Padding(
                  padding: const EdgeInsets.all(10),
                  child: CircleAvatar(
                    radius: 10,
                    backgroundColor: color == null
                        ? Colors.transparent
                        : Color(color),
                  ),
                ),
              ),
              onChanged: (_) => setState(() {
                final parsed = _color;
                if (parsed != null) _hsv = HSVColor.fromColor(Color(parsed));
              }),
            ),
            const SizedBox(height: 12),
            HsvColorPicker(value: _hsv, onChanged: _pick),
            const SizedBox(height: 12),
            const Text('Tema nasıl olsun?'),
            const SizedBox(height: 8),
            SegmentedButton<bool>(
              key: const Key('custom-theme-mode'),
              segments: const [
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.dark_mode_outlined),
                  label: Text('Karanlık'),
                ),
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.light_mode_outlined),
                  label: Text('Aydınlık'),
                ),
              ],
              selected: {_dark},
              onSelectionChanged: (value) =>
                  setState(() => _dark = value.first),
            ),
            const SizedBox(height: 16),
            const Text('Ayrıntılar'),
            Text(
              'Yazı okunsun diye renk gerekirse açılır veya koyulaştırılır.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            _colorRow('sent', 'Gönderdiğin balon', _sent, (v) => _sent = v),
            _colorRow(
              'received',
              'Gelen balon',
              _received,
              (v) => _received = v,
            ),
            _colorRow(
              'background',
              'Arka plan',
              _background,
              (v) => _background = v,
            ),
            const SizedBox(height: 8),
            Text(
              'Balon köşe yuvarlaklığı: '
              '${(_radius ?? ThemeDetails.defaultRadius).round()}',
            ),
            Slider(
              key: const Key('custom-theme-radius'),
              max: 28,
              divisions: 14,
              value: _radius ?? ThemeDetails.defaultRadius,
              onChanged: (v) => setState(() => _radius = v),
            ),
            Text(
              'Mesaj yazı boyutu: %${((_fontScale ?? 1) * 100).round()}',
            ),
            Slider(
              key: const Key('custom-theme-font'),
              min: .85,
              max: 1.4,
              divisions: 11,
              value: _fontScale ?? 1,
              onChanged: (v) => setState(() => _fontScale = v),
            ),
            if (!pinned) _preview(),
          ],
        ),
    );
    return AlertDialog(
      title: Row(
        children: [
          Expanded(
            child: Text(
              widget.initial == null ? 'Yeni özel tema' : 'Özel temayı düzenle',
            ),
          ),
          TextButton(
            key: const Key('custom-theme-reset'),
            onPressed: _colorsChanged ? _reset : null,
            child: const Text('Sıfırla'),
          ),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pinned) _preview(),
          Flexible(child: form),
        ],
      ),
      actions: [
        if (widget.initial != null)
          TextButton(
            key: const Key('custom-theme-delete'),
            onPressed: () => Navigator.pop(
              context,
              CustomThemeChoice(
                widget.initial!.color,
                dark: widget.initial!.dark,
                delete: true,
              ),
            ),
            child: const Text('Sil'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: color == null || name.isEmpty || _detailInvalid
              ? null
              : () => Navigator.pop(
                  context,
                  CustomThemeChoice(
                    color,
                    dark: _dark,
                    name: name,
                    details: _details,
                  ),
                ),
          child: const Text('Kaydet'),
        ),
      ],
    );
  }
}

/// Gorsel renk secici: ton (gokkusagi), doygunluk ve parlaklik kaydiricilari.
/// Hex alaniyla iki yonlu baglidir.
class HsvColorPicker extends StatelessWidget {
  final HSVColor value;
  final ValueChanged<HSVColor> onChanged;
  const HsvColorPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });

  Widget _bar(List<Color> colors) => Container(
    height: 10,
    margin: const EdgeInsets.symmetric(horizontal: 24),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(5),
      gradient: LinearGradient(colors: colors),
    ),
  );

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Container(
        height: 36,
        decoration: BoxDecoration(
          color: value.toColor(),
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      const SizedBox(height: 8),
      const Text('Ton'),
      _bar([
        for (var h = 0; h <= 360; h += 60)
          HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor(),
      ]),
      Slider(
        key: const Key('custom-color-hue'),
        max: 360,
        value: value.hue,
        onChanged: (v) => onChanged(value.withHue(v)),
      ),
      const Text('Doygunluk'),
      _bar([
        value.withSaturation(0).toColor(),
        value.withSaturation(1).toColor(),
      ]),
      Slider(
        key: const Key('custom-color-saturation'),
        value: value.saturation,
        onChanged: (v) => onChanged(value.withSaturation(v)),
      ),
      const Text('Parlaklık'),
      _bar([value.withValue(0).toColor(), value.withValue(1).toColor()]),
      Slider(
        key: const Key('custom-color-value'),
        value: value.value,
        onChanged: (v) => onChanged(value.withValue(v)),
      ),
    ],
  );
}
