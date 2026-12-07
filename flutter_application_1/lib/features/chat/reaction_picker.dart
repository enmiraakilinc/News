// Mesaja tepki seçme penceresi ve hızlı ifade barının listesi.
// Hızlı bar: varsayılan 6 emoji, en fazla 8 (HesapMakinesi'ndeki gibi).
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../core/widgets/emoji_picker.dart';
import '../pair/couple_service.dart';

/// Hızlı ifade barındaki en fazla emoji sayısı.
const kQuickReactionMax = 8;

/// İlk açılıştaki hızlı ifadeler.
const kDefaultQuickReactions = ['👍', '❤️', '😂', '😮', '😢', '🙏'];

/// Düzenleme ekranındaki seçilebilir emojiler (gruplu).
const kReactionCatalog = <(String, List<String>)>[
  (
    'Sık kullanılan',
    [
      '👍',
      '❤️',
      '😂',
      '😮',
      '😢',
      '🙏',
      '🔥',
      '👏',
      '🎉',
      '💯',
      '🥰',
      '😍',
      '😘',
      '😊',
      '😁',
      '🤣',
      '😭',
      '😡',
      '🤔',
      '👀',
    ],
  ),
  (
    'Yüzler',
    [
      '😀',
      '😃',
      '😄',
      '😆',
      '😅',
      '😉',
      '😇',
      '🤩',
      '😗',
      '😚',
      '😋',
      '😛',
      '😜',
      '🤪',
      '😝',
      '🤑',
      '🤗',
      '🤭',
      '🤫',
      '🫡',
      '😐',
      '😑',
      '😶',
      '😏',
      '😒',
      '🙄',
      '😬',
      '😌',
      '😔',
      '😪',
      '🤤',
      '😴',
      '😷',
      '🤒',
      '🤕',
      '🤢',
      '🥵',
      '🥶',
      '🥴',
      '🤯',
      '🤠',
      '🥳',
      '😎',
      '🤓',
      '😕',
      '😟',
      '🙁',
      '😯',
      '😲',
      '😳',
      '🥺',
      '🥹',
      '😨',
      '😰',
      '😥',
      '😱',
      '😖',
      '😣',
      '😞',
      '😓',
      '😩',
      '😫',
      '🥱',
      '😤',
      '😠',
      '🤬',
      '😈',
      '💀',
      '💩',
      '🤡',
    ],
  ),
  (
    'Eller',
    [
      '👎',
      '👊',
      '✊',
      '🤛',
      '🤜',
      '🙌',
      '🫶',
      '👐',
      '🤲',
      '🤝',
      '✍️',
      '💪',
      '✌️',
      '🤞',
      '🫰',
      '🤟',
      '🤘',
      '👌',
      '🤌',
      '🤏',
      '👈',
      '👉',
      '👆',
      '👇',
      '☝️',
      '✋',
      '🤚',
      '🖐️',
      '🖖',
      '👋',
      '🤙',
    ],
  ),
  (
    'Kalpler',
    [
      '🧡',
      '💛',
      '💚',
      '💙',
      '💜',
      '🖤',
      '🤍',
      '🤎',
      '💔',
      '❣️',
      '💕',
      '💞',
      '💓',
      '💗',
      '💖',
      '💘',
      '💝',
      '💟',
    ],
  ),
  (
    'Kutlama',
    [
      '✨',
      '⭐',
      '🌟',
      '💫',
      '⚡',
      '💥',
      '🎊',
      '🎈',
      '🎁',
      '🏆',
      '🥇',
      '🎯',
      '✅',
      '❌',
      '💤',
      '💬',
    ],
  ),
  (
    'Hayvanlar',
    [
      '🐶',
      '🐱',
      '🐭',
      '🐰',
      '🦊',
      '🐻',
      '🐼',
      '🐨',
      '🐯',
      '🦁',
      '🐮',
      '🐷',
      '🐸',
      '🐵',
      '🙈',
      '🙉',
      '🙊',
      '🐔',
      '🐧',
      '🦄',
    ],
  ),
  (
    'Yiyecek',
    [
      '🍎',
      '🍓',
      '🍕',
      '🍔',
      '🍟',
      '🌮',
      '🍣',
      '🍩',
      '🍰',
      '☕',
      '🍺',
      '🥂',
      '🧃',
    ],
  ),
];

String _favoritesKey() => 'reaction_favorites_${CoupleService.uid ?? 'local'}';

/// Tekrarları ve boşları atar, en fazla [kQuickReactionMax] emoji bırakır.
List<String> normalizeQuickReactions(Iterable<String> raw) {
  final seen = <String>{};
  final out = <String>[];
  for (final item in raw) {
    final emoji = item.trim();
    if (emoji.isEmpty || emoji.length > 64 || !seen.add(emoji)) continue;
    out.add(emoji);
    if (out.length == kQuickReactionMax) break;
  }
  return out;
}

Future<List<String>> loadReactionFavorites() async {
  final prefs = await SharedPreferences.getInstance();
  final saved = normalizeQuickReactions(
    prefs.getStringList(_favoritesKey()) ?? const [],
  );
  return saved.isEmpty ? List.of(kDefaultQuickReactions) : saved;
}

Future<void> saveReactionFavorites(List<String> emojis) async {
  final cleaned = normalizeQuickReactions(emojis);
  final prefs = await SharedPreferences.getInstance();
  final ok = await prefs.setStringList(
    _favoritesKey(),
    cleaned.isEmpty ? kDefaultQuickReactions : cleaned,
  );
  if (!ok) throw StateError('Hızlı ifadeler kaydedilemedi. Yeniden dene.');
}

/// "İfade bırak": hızlı ifadeler + klavyeden herhangi bir emoji.
Future<String?> chooseReaction(BuildContext context) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _ReactionPicker(),
    );

/// Hızlı ifade barını düzenler: dokunarak ekle/çıkar, en fazla 8.
Future<void> showQuickReactionEditor(BuildContext context) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: .72,
        minChildSize: .4,
        maxChildSize: .92,
        builder: (context, controller) =>
            QuickReactionEditor(scrollController: controller),
      ),
    );

class _ReactionPicker extends StatefulWidget {
  const _ReactionPicker();
  @override
  State<_ReactionPicker> createState() => _ReactionPickerState();
}

class _ReactionPickerState extends State<_ReactionPicker> {
  List<String>? _emojis;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final emojis = await loadReactionFavorites();
      if (mounted) {
        setState(() {
          _emojis = emojis;
          _error = null;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Emoji listen açılamadı. Yeniden dene.');
      }
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'İfade bırak',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          if (_emojis == null && _error == null)
            const LinearProgressIndicator(),
          if (_error != null) Text(_error!),
          if (_emojis == null && _error != null)
            TextButton(onPressed: _load, child: const Text('Yeniden dene')),
          if (_emojis != null) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final emoji in _emojis!)
                  TextButton(
                    onPressed: () => Navigator.pop(context, emoji),
                    child: Text(emoji, style: const TextStyle(fontSize: 30)),
                  ),
              ],
            ),
            TextButton.icon(
              onPressed: () async {
                final emoji = await chooseEmoji(context);
                if (context.mounted && emoji != null) {
                  Navigator.pop(context, emoji);
                }
              },
              icon: const Icon(Icons.keyboard),
              label: const Text('Klavyeden emoji seç'),
            ),
            TextButton.icon(
              onPressed: () async {
                await showQuickReactionEditor(context);
                await _load();
              },
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Hızlı ifadeleri düzenle'),
            ),
          ],
        ],
      ),
    ),
  );
}

class QuickReactionEditor extends StatefulWidget {
  final ScrollController? scrollController;
  const QuickReactionEditor({super.key, this.scrollController});
  @override
  State<QuickReactionEditor> createState() => _QuickReactionEditorState();
}

class _QuickReactionEditorState extends State<QuickReactionEditor> {
  List<String>? _selected;
  String? _error;
  Future<void> _queue = Future<void>.value();

  @override
  void initState() {
    super.initState();
    loadReactionFavorites().then((value) {
      if (mounted) setState(() => _selected = value);
    });
  }

  void _save(List<String> next) {
    // Her dokunuş sırayla kaydedilir; pencere kapansa da son seçim yazılır.
    _queue = _queue.then((_) async {
      try {
        await saveReactionFavorites(next);
        if (mounted && _error != null) setState(() => _error = null);
      } catch (error) {
        if (mounted) {
          setState(
            () => _error = 'Hızlı ifadeler kaydedilemedi. Yeniden dene.',
          );
        }
      }
    });
  }

  void _toggle(String emoji) {
    final current = _selected;
    if (current == null) return;
    final next = [...current];
    if (next.contains(emoji)) {
      if (next.length == 1) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('En az 1 hızlı ifade kalmalı.')),
        );
        return;
      }
      next.remove(emoji);
    } else if (next.length >= kQuickReactionMax) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(
          content: Text(
            'En fazla $kQuickReactionMax hızlı ifade seçebilirsin.',
          ),
        ),
      );
      return;
    } else {
      next.add(emoji);
    }
    setState(() => _selected = next);
    _save(next);
  }

  Future<void> _addFromKeyboard() async {
    final emoji = await chooseEmoji(context);
    if (!mounted || emoji == null) return;
    final current = _selected ?? const <String>[];
    if (current.contains(emoji.trim())) return;
    _toggle(emoji.trim());
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    final scheme = Theme.of(context).colorScheme;
    if (selected == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: LinearProgressIndicator(),
      );
    }
    return ListView(
      controller: widget.scrollController,
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      children: [
        const Text(
          'Hızlı ifadeler',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(
          'Mesaja basılı tutunca üstteki barda görünür. '
          '${selected.length}/$kQuickReactionMax seçili. '
          'Dokunarak ekle veya çıkar.',
          key: const Key('quick-reaction-count'),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(_error!, style: TextStyle(color: scheme.error)),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final emoji in selected)
              _EmojiChoice(
                emoji: emoji,
                selected: true,
                onTap: () => _toggle(emoji),
              ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: selected.length >= kQuickReactionMax
                ? null
                : _addFromKeyboard,
            icon: const Icon(Icons.keyboard),
            label: const Text('Klavyeden ekle'),
          ),
        ),
        for (final group in kReactionCatalog) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
            child: Text(group.$1, style: TextStyle(color: scheme.outline)),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final emoji in group.$2)
                _EmojiChoice(
                  emoji: emoji,
                  selected: selected.contains(emoji),
                  onTap: () => _toggle(emoji),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

class _EmojiChoice extends StatelessWidget {
  final String emoji;
  final bool selected;
  final VoidCallback onTap;
  const _EmojiChoice({
    required this.emoji,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: selected ? '$emoji seçili' : emoji,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 44,
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? scheme.primaryContainer : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected ? scheme.primary : scheme.outlineVariant,
            ),
          ),
          child: Text(emoji, style: const TextStyle(fontSize: 22)),
        ),
      ),
    );
  }
}
