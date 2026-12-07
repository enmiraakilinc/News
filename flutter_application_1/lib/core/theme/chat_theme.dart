// Sohbet teması ve turuncu ana rengi tutar.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../features/starred/starred_messages.dart';
import '../../features/chat/chat_downloads.dart';
import '../../features/chat/message_selection.dart';
import '../../features/media/media_expiry_scope.dart';
import '../../features/contacts/chat_presence.dart';

class ThemeSelection extends ValueNotifier<String> {
  ThemeSelection(super.value);
  void refresh() => notifyListeners();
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
    'custom': 'Özel renk',
  };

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
    return names.containsKey(value) ? value : null;
  }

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
    final key =
        '$value:$accent:$roundness${value == 'custom' ? ':$customColor:$customDark' : ''}';
    return _cache.putIfAbsent(key, () => _buildTheme(value));
  }

  static ThemeData conversationTheme(String value) {
    final scheme = theme(value).colorScheme;
    // Build text/icon defaults from this scheme too: copying a dark theme and
    // only replacing its colors leaves white controls on the light reference.
    return ThemeData(useMaterial3: true, colorScheme: scheme).copyWith(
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

  static ThemeData _buildTheme(String value) {
    final seed = value == 'love'
        ? const Color(0xff420303)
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
    var scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: _isLight(value) ? Brightness.light : Brightness.dark,
      // Soft ve özel temalarda seçilen ton soluklaşmadan korunur.
      dynamicSchemeVariant: ['lilac', 'custom'].contains(value)
          ? DynamicSchemeVariant.fidelity
          : DynamicSchemeVariant.tonalSpot,
    );
    if (!_isLight(value)) scheme = _black(scheme);
    if (value == 'love') {
      // Koyu bordo / kizil (#2B0608) zemin; yazilar acik pembe-beyaz.
      scheme = scheme.copyWith(
        primary: const Color(0xffff7a86),
        onPrimary: const Color(0xff2b0608),
        primaryContainer: const Color(0xff7a1520),
        onPrimaryContainer: const Color(0xffffe4e6),
        secondaryContainer: const Color(0xff5a1018),
        onSecondaryContainer: const Color(0xffffdadd),
        surface: const Color(0xff2b0608),
        onSurface: const Color(0xfff8e9ea),
        onSurfaceVariant: const Color(0xffe2c4c6),
        surfaceContainerLowest: const Color(0xff1c0304),
        surfaceContainerLow: const Color(0xff340a0d),
        surfaceContainer: const Color(0xff3d0d11),
        surfaceContainerHigh: const Color(0xff481217),
        surfaceContainerHighest: const Color(0xff55171d),
        outlineVariant: const Color(0xff6b2a30),
      );
    }
    if (value == 'orange') {
      // Ana renk #D46F11. Gonderilen balon ayni tonun koyusu: beyaz yazi ve
      // "okundu" mavisi okunur kalir (#D46F11 uzerinde ikisi de okunmuyordu).
      scheme = scheme.copyWith(
        primary: const Color(0xffd46f11),
        onPrimary: const Color(0xff1f0e02),
        primaryContainer: const Color(0xff8a4507),
        onPrimaryContainer: Colors.white,
        secondaryContainer: const Color(0xff5c3006),
        onSecondaryContainer: const Color(0xffffdcc0),
      );
    }
    return ThemeData(
      useMaterial3: true,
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
        backgroundColor: value == 'love'
            ? scheme.surfaceContainerLowest
            : scheme.surfaceContainer,
        foregroundColor: scheme.onSurface,
      ),
    );
  }
}

bool _isLight(String value) => value == 'custom'
    ? !ChatThemes.customDark
    : ChatThemes.lightThemes.contains(value);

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
            if (value == 'custom') {
              final choice = await showCustomColorDialog(context);
              if (choice == null) return;
              await ChatThemes.chooseCustomColor(
                choice.color,
                dark: choice.dark,
              );
            }
            await ChatThemes.choose(value);
          },
        ),
      ),
    ),
  );
}

/// Tema secim listesi: "Aydinlik Temalar" ve "Karanlik Temalar" basliklari
/// altinda; ozel renk en altta (Karanlik / Aydinlik kendisi secilir).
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
    child: Text('${selected == key ? '✓ ' : ''}${ChatThemes.names[key]}'),
  );
  final themes = ChatThemes.names.keys.where((key) => key != 'custom');
  return [
    header('Aydınlık Temalar'),
    for (final key in themes.where(ChatThemes.lightThemes.contains))
      option(key),
    header('Karanlık Temalar'),
    for (final key in themes.where((k) => !ChatThemes.lightThemes.contains(k)))
      option(key),
    const Divider(),
    option('custom'),
    Padding(
      padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
      child: Text(
        'Renk kodunu yazarsın, Karanlık veya Aydınlık seçersin.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ),
  ];
}

/// Özel renk seçimi: hex kodu ve temanın Karanlık / Aydınlık olması.
class CustomThemeChoice {
  final int color;
  final bool dark;
  const CustomThemeChoice(this.color, {required this.dark});
}

/// Özel renk penceresi: yalnızca hex kodu yazılır ve Karanlık / Aydınlık
/// seçilir. Geçersiz kodda Uygula düğmesi kapalı kalır.
Future<CustomThemeChoice?> showCustomColorDialog(BuildContext context) =>
    showDialog<CustomThemeChoice>(
      context: context,
      builder: (_) => const CustomColorDialog(),
    );

class CustomColorDialog extends StatefulWidget {
  const CustomColorDialog({super.key});
  @override
  State<CustomColorDialog> createState() => _CustomColorDialogState();
}

class _CustomColorDialogState extends State<CustomColorDialog> {
  late final _text = TextEditingController(
    text: ChatThemes.hexOf(ChatThemes.customColor),
  );
  late bool _dark = ChatThemes.customDark;
  int? get _color => ChatThemes.parseHexColor(_text.text);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = _color;
    return AlertDialog(
      title: const Text('Özel renk'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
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
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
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
            onSelectionChanged: (value) => setState(() => _dark = value.first),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: color == null
              ? null
              : () => Navigator.pop(
                  context,
                  CustomThemeChoice(color, dark: _dark),
                ),
          child: const Text('Uygula'),
        ),
      ],
    );
  }
}
