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
    'dark': 'Karanlık',
    'light': 'Açık',
    'blue': 'Gece mavisi',
    'purple': 'Mor',
    'pastel': 'Pastel mavi • Krem',
    'moon': 'Ay ışığı',
    'rose': 'Pudra',
    'love': 'Love',
    'orange': 'Turuncu',
    'peach': 'Şeftali (soft)',
    'mint': 'Nane (soft)',
    'lilac': 'Leylak (soft)',
    'custom': 'Özel renk',
  };

  /// Kullanıcının hex koduyla seçtiği renk ('custom' teması). Varsayılan şeftali.
  static int customColor = defaultCustomColor;
  static const int defaultCustomColor = 0xffff9a76;
  static const _customKey = 'neural_chat_custom_color';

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

  static Future<void> chooseCustomColor(int color) async {
    customColor = 0xff000000 | color;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_customKey, customColor);
    selected.refresh();
  }

  static Future<void> load() => _loading ??= _load();
  static Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    accent = null;
    roundness = 14;
    customColor = prefs.getInt(_customKey) ?? defaultCustomColor;
    final saved = prefs.getString('neural_chat_theme');
    if (saved == 'mist') {
      selected.value = 'light';
      await prefs.setString('neural_chat_theme', 'light');
    } else if (names.containsKey(saved)) {
      selected.value = saved!;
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
        '$value:$accent:$roundness${value == 'custom' ? ':$customColor' : ''}';
    return _cache.putIfAbsent(key, () => _buildTheme(value));
  }

  static ThemeData conversationTheme(String value) {
    final base = theme(value);
    final scheme = value == 'purple'
        ? ColorScheme.fromSeed(seedColor: const Color(0xff614692)).copyWith(
            primary: const Color(0xff492e79),
            primaryContainer: const Color(0xff614692),
            onPrimaryContainer: Colors.white,
            surface: const Color(0xfffef7ff),
            surfaceContainerLowest: Colors.white,
          )
        : base.colorScheme;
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
        : value == 'peach'
        ? const Color(0xffffb59a)
        : value == 'mint'
        ? const Color(0xff8fd3b6)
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
        : value == 'purple'
        ? const Color(0xffab79cc)
        : const Color(0xff479c86);
    var scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: _isLight(value) ? Brightness.light : Brightness.dark,
      // Soft ve özel temalarda seçilen ton soluklaşmadan korunur.
      dynamicSchemeVariant: ['peach', 'mint', 'lilac', 'custom'].contains(value)
          ? DynamicSchemeVariant.fidelity
          : DynamicSchemeVariant.tonalSpot,
    );
    if (value == 'love') {
      scheme = scheme.copyWith(
        primary: const Color(0xfff26b75),
        onPrimary: const Color(0xff26090c),
        primaryContainer: const Color(0xff55242a),
        onPrimaryContainer: const Color(0xffffe2e4),
        surface: const Color(0xff171516),
        onSurface: const Color(0xfff3e9ea),
        surfaceContainerLowest: const Color(0xff100f10),
        surfaceContainerLow: const Color(0xff1d1a1b),
        surfaceContainer: const Color(0xff252122),
        surfaceContainerHigh: const Color(0xff302a2b),
      );
    }
    if (value == 'orange') {
      // Instagram'ın canlı, sıcak turuncusu (#F77737 çevresi); geniş zeminde
      // değil vurguda ve gönderilen balonda. Yazılar okunur kalacak şekilde
      // balon biraz koyu (beyaz yazı ile kontrast >= 4.5).
      scheme = scheme.copyWith(
        primary: const Color(0xffff7f3f),
        onPrimary: const Color(0xff2b1104),
        primaryContainer: const Color(0xffc2410c),
        onPrimaryContainer: Colors.white,
        surface: const Color(0xff171513),
        onSurface: const Color(0xfff4efe9),
        surfaceContainerLowest: const Color(0xff100f0e),
        surfaceContainerLow: const Color(0xff1d1a18),
        surfaceContainer: const Color(0xff26211e),
        surfaceContainerHigh: const Color(0xff322a26),
      );
    }
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: value == 'pastel'
          ? const Color(0xfffaf6ed)
          : scheme.surface,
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
            ? Colors.black
            : scheme.surfaceContainer,
        foregroundColor: scheme.onSurface,
      ),
    );
  }
}

bool _isLight(String value) {
  if (['light', 'pastel', 'rose', 'peach', 'mint', 'lilac'].contains(value)) {
    return true;
  }
  // Özel renk koyuysa koyu tema, açıksa açık tema kurulur.
  if (value == 'custom') {
    return Color(ChatThemes.customColor).computeLuminance() >= .18;
  }
  return false;
}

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
          body: widget.starsSource == null
              ? widget.body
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
                      Expanded(child: widget.body ?? const SizedBox.shrink()),
                    ],
                  ),
                ),
          bottomNavigationBar: widget.bottomNavigationBar,
        ),
      ),
    ),
  );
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
        children: [
          ...ChatThemes.names.entries.map(
            (entry) => SimpleDialogOption(
              onPressed: () async {
                Navigator.pop(ctx);
                if (entry.key == 'custom') {
                  final color = await showCustomColorDialog(context);
                  if (color == null) return;
                  await ChatThemes.chooseCustomColor(color);
                }
                await ChatThemes.choose(entry.key);
              },
              child: Text(
                '${ChatThemes.selected.value == entry.key ? '✓ ' : ''}${entry.value}',
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Özel renk penceresi: hex kodu yazılır veya hazır soft renklerden biri seçilir.
/// Geçersiz kodda kaydet düğmesi kapalı kalır; hiçbir şey zorla uygulanmaz.
Future<int?> showCustomColorDialog(BuildContext context) => showDialog<int>(
  context: context,
  builder: (_) => const CustomColorDialog(),
);

class CustomColorDialog extends StatefulWidget {
  const CustomColorDialog({super.key});
  static const suggestions = [
    0xffff9a76, // şeftali
    0xfff6a5c0, // pembe
    0xffb9a6e8, // leylak
    0xff8fd3b6, // nane
    0xff9ccbf0, // bebek mavisi
    0xffffd27f, // tereyağı
  ];
  @override
  State<CustomColorDialog> createState() => _CustomColorDialogState();
}

class _CustomColorDialogState extends State<CustomColorDialog> {
  late final _text = TextEditingController(
    text: ChatThemes.hexOf(ChatThemes.customColor),
  );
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
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final suggestion in CustomColorDialog.suggestions)
                Semantics(
                  button: true,
                  label: ChatThemes.hexOf(suggestion),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => setState(
                      () => _text.text = ChatThemes.hexOf(suggestion),
                    ),
                    child: CircleAvatar(
                      radius: 16,
                      backgroundColor: Color(suggestion),
                      child: color == suggestion
                          ? const Icon(
                              Icons.check,
                              size: 18,
                              color: Colors.black87,
                            )
                          : null,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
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
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Vazgeç'),
        ),
        FilledButton(
          onPressed: color == null ? null : () => Navigator.pop(context, color),
          child: const Text('Uygula'),
        ),
      ],
    );
  }
}
