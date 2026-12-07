// Haber ekranının görünüşünü ayarlar.
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'chat_theme.dart';

/// Public appearance preference stays independent from the private area.
class NewsThemes {
  static final selected = ThemeSelection('blue');
  static Future<void>? _loading;
  static ThemeData get current => ChatThemes.theme(selected.value);
  static Future<void> load() => _loading ??= () async {
    // Kaydedilen ozel temalar once okunur (haber temasi onlardan biri olabilir).
    await ChatThemes.load();
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('neural_news_theme');
    final valid = ChatThemes.validTheme(saved);
    if (valid != null) {
      selected.value = valid;
      if (valid != saved) await prefs.setString('neural_news_theme', valid);
    }
  }();
  static Future<void> choose(String value) async {
    if (ChatThemes.validTheme(value) != value) return;
    selected.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('neural_news_theme', value);
  }
}

class NewsThemeScope extends StatelessWidget {
  final Widget child;
  const NewsThemeScope({super.key, required this.child});
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String>(
    valueListenable: NewsThemes.selected,
    builder: (_, _, _) => Theme(data: NewsThemes.current, child: child),
  );
}

Future<void> showNewsThemePicker(BuildContext context) => showDialog<void>(
  context: context,
  builder: (ctx) => SimpleDialog(
    title: const Text('Tema'),
    children: themePickerOptions(
      ctx,
      selected: NewsThemes.selected.value,
      onChoose: (value) async {
        Navigator.pop(ctx);
        await chooseThemeOption(context, value, NewsThemes.choose);
        // Ozel tema duzenlenince ayni anahtarla renk degisir; yine de yenilenir.
        NewsThemes.selected.refresh();
      },
    ),
  ),
);
