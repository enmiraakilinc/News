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
  };
  static Future<void> load() => _loading ??= _load();
  static Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    accent = null;
    roundness = 14;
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
    final key = '$value:$accent:$roundness';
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
        ? const Color(0xffc8754d)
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
      brightness: ['light', 'pastel', 'rose'].contains(value)
          ? Brightness.light
          : Brightness.dark,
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
      // Instagram turuncusu, geniş zeminde değil yalnızca vurguda.
      scheme = scheme.copyWith(
        primary: const Color(0xffd9855d),
        onPrimary: Colors.white,
        primaryContainer: const Color(0xff593522),
        onPrimaryContainer: const Color(0xffffe6d5),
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
              onPressed: () {
                ChatThemes.choose(entry.key);
                Navigator.pop(ctx);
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
