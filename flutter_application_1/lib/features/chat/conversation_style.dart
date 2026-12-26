// Sohbet balonunun ölçü ve renk kuralıdır.
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'reaction_picker.dart';
import '../../core/theme/chat_theme.dart';

/// The supplied conversation reference, expressed through the active theme.
class ConversationColors {
  final ColorScheme scheme;
  final Color? receivedOverride;
  const ConversationColors(this.scheme, [this.receivedOverride]);
  Color get background => scheme.surface;
  Color get panel => scheme.surfaceContainerLowest;
  Color get sent => scheme.primaryContainer;
  Color get onSent => scheme.onPrimaryContainer;
  Color get received =>
      receivedOverride ??
      (scheme.brightness == Brightness.dark
          ? Color.alphaBlend(
              scheme.onSurface.withValues(alpha: .10),
              scheme.surface,
            )
          : panel);
  Color get onReceived => scheme.onSurface;
  Color get line => scheme.outlineVariant.withValues(alpha: .45);

  /// "✓✓ Okundu" rengi (WhatsApp mavisi gibi): gönderilen balonun zeminine
  /// göre en az 4.5 kontrastlı mavi seçilir; normal durum yazısından belirgin
  /// biçimde ayrılır.
  Color get read => readColorOn(sent, fallback: onSent);

  /// Hepsi mavi tonlari; tercih sirasina gore (WhatsApp mavisi once).
  static const readCandidates = [
    Color(0xff53bdeb), // WhatsApp mavisi
    Color(0xff7fd4ff), // acik mavi: koyu zemin
    Color(0xff0a63b8), // koyu mavi: acik zemin
    Color(0xffb3e5ff), // buz mavisi: orta tonlu koyu zemin
    Color(0xff003a75), // lacivert: orta tonlu acik zemin
    Color(0xff00224a), // gece mavisi: canli orta tonlu zemin
  ];

  static double contrast(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
  }

  static Color readColorOn(Color background, {required Color fallback}) {
    // Yazi kucuk (10 pt): once 4.5, olmazsa 3 kontrast saglayan ilk mavi.
    for (final minimum in [4.5, 3.0]) {
      for (final candidate in readCandidates) {
        if (contrast(candidate, background) >= minimum) return candidate;
      }
    }
    return fallback;
  }
}

class ConversationAction {
  final String value, label;
  final IconData icon;
  final bool destructive;
  const ConversationAction(
    this.value,
    this.label,
    this.icon, {
    this.destructive = false,
  });
}

/// HesapMakinesi'ndeki mesaj menüsü: ifade çubuğu mesajın üstünde, seçenekler
/// altında; altta yer yoksa seçenekler ifade çubuğunun üstüne çıkar.
Future<String?> showConversationActions(
  BuildContext context, {
  required bool mine,
  required List<ConversationAction> actions,
  bool reactions = false,
}) {
  final box = context.findRenderObject();
  final anchor = box is RenderBox && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
  return showDialog<String>(
    context: context,
    requestFocus: false,
    useSafeArea: false,
    animationStyle: AnimationStyle(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 120),
      reverseDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 100),
    ),
    barrierColor: Colors.transparent,
    builder: (context) => _ConversationActions(
      anchor: anchor,
      mine: mine,
      actions: actions,
      reactions: reactions,
    ),
  );
}

class _ConversationActions extends StatefulWidget {
  final Rect? anchor;
  final bool mine, reactions;
  final List<ConversationAction> actions;
  const _ConversationActions({
    required this.anchor,
    required this.mine,
    required this.actions,
    required this.reactions,
  });
  @override
  State<_ConversationActions> createState() => _ConversationActionsState();
}

class _ConversationActionsState extends State<_ConversationActions> {
  late final _favorites = loadReactionFavorites();
  @override
  Widget build(BuildContext context) {
    final colors = ConversationColors(
      Theme.of(context).colorScheme,
      Theme.of(context).extension<BubbleStyle>()?.received,
    );
    final scheme = colors.scheme;
    final media = MediaQuery.of(context);
    final row = MediaQuery.textScalerOf(context).scale(15) * 1.4 + 19;
    final menuHeight =
        widget.actions.fold<double>(
          14,
          (sum, action) => sum + row + (action.destructive ? 9 : 0),
        );
    final tray = widget.reactions
        ? FutureBuilder<List<String>>(
            future: _favorites,
            builder: (context, snapshot) => Material(
              color: colors.panel,
              borderRadius: BorderRadius.circular(28),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: FittedBox(
                  // Dar ekranda bar iki satira dusmez, gerekirse hafifce kuculur.
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Kaydedilen hizli ifadelerin hepsi (en fazla 8) ve sonda
                      // duzenleme kalemi; HesapMakinesi'ndeki tepsiyle ayni duzen.
                      for (final emoji in snapshot.data ?? const <String>[])
                        ConversationPressFeedback(
                          child: IconButton(
                            style: IconButton.styleFrom(
                              minimumSize: const Size(38, 44),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            tooltip: '$emoji ifadesini bırak',
                            onPressed: () =>
                                Navigator.pop(context, 'emoji:$emoji'),
                            icon: Text(
                              emoji,
                              style: const TextStyle(fontSize: 22),
                            ),
                            constraints: const BoxConstraints(
                              minWidth: 38,
                              minHeight: 44,
                            ),
                            padding: const EdgeInsets.all(5),
                          ),
                        ),
                      ConversationPressFeedback(
                        child: IconButton(
                          key: const Key('quick-reaction-edit'),
                          style: IconButton.styleFrom(
                            minimumSize: const Size(38, 44),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          tooltip: 'Hızlı ifadeleri düzenle',
                          onPressed: () =>
                              Navigator.pop(context, 'reaction-edit'),
                          icon: Icon(
                            Icons.edit_outlined,
                            size: 19,
                            color: scheme.onSurfaceVariant,
                          ),
                          constraints: const BoxConstraints(
                            minWidth: 38,
                            minHeight: 44,
                          ),
                          padding: const EdgeInsets.all(5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        : null;
    final menu = widget.actions.isEmpty
        ? null
        : Material(
            color: colors.panel,
            elevation: 6,
            shadowColor: scheme.shadow.withValues(alpha: .3),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: colors.line),
            ),
            clipBehavior: Clip.antiAlias,
            child: IntrinsicWidth(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final action in widget.actions) ...[
                      if (action.destructive)
                        Divider(height: 9, color: colors.line),
                      InkWell(
                        onTap: () => Navigator.pop(context, action.value),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 9.5,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                action.icon,
                                size: 19,
                                color: action.destructive
                                    ? scheme.error
                                    : scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 12),
                              Flexible(
                                child: Text(
                                  action.label,
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: action.destructive
                                        ? scheme.error
                                        : scheme.onSurface,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );

    const trayHeight = 56.0;
    final top = media.padding.top + 4;
    final bottom =
        media.size.height -
        math.max(media.padding.bottom, media.viewInsets.bottom) -
        8;
    final anchor =
        widget.anchor ??
        Rect.fromLTWH(0, media.size.height * .35, media.size.width, 48);
    final trayTop = (anchor.top - trayHeight - 6)
        .clamp(top, math.max(top, bottom - trayHeight))
        .toDouble();
    var menuTop = math.max(anchor.bottom + 6, trayTop + trayHeight + 6);
    var menuMax = bottom - menuTop;
    if (menuMax < menuHeight) {
      final above = trayTop - 6 - top;
      if (above >= menuHeight) {
        menuMax = menuHeight;
        menuTop = trayTop - 6 - menuHeight;
      } else {
        // İki yanda da yer yoksa ifade çubuğunun altında kaydırılır.
        menuTop = math.max(
          trayTop + trayHeight + 6,
          bottom - menuHeight,
        );
        menuMax = math.max(row, bottom - menuTop);
      }
    }
    final left = widget.mine ? null : 10.0;
    final right = widget.mine ? 10.0 : null;
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => Navigator.pop(context),
          ),
        ),
        if (tray != null)
          Positioned(
            top: trayTop,
            left: left,
            right: right,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: media.size.width - 20),
              child: tray,
            ),
          ),
        if (menu != null)
          Positioned(
            top: menuTop,
            left: left,
            right: right,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: menuMax,
                maxWidth: media.size.width - 20,
              ),
              child: menu,
            ),
          ),
      ],
    );
  }
}

class ConversationSection extends StatelessWidget {
  final List<Widget> children;
  const ConversationSection({super.key, required this.children});
  @override
  Widget build(BuildContext context) {
    final colors = ConversationColors(Theme.of(context).colorScheme);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        color: colors.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: colors.line),
        ),
        // Text and large accessibility fonts must not be clipped by card corners.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    );
  }
}

/// A small paint-only response; no timers, loops, list animations or layout work.
class ConversationPressFeedback extends StatefulWidget {
  final Widget child;
  const ConversationPressFeedback({super.key, required this.child});
  @override
  State<ConversationPressFeedback> createState() =>
      _ConversationPressFeedbackState();
}

class _ConversationPressFeedbackState extends State<ConversationPressFeedback> {
  bool _pressed = false;
  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: !reduced && _pressed ? .96 : 1,
        duration: reduced ? Duration.zero : const Duration(milliseconds: 90),
        curve: Curves.easeOut,
        child: widget.child,
      ),
    );
  }
}

class ConversationMenuLabel extends StatelessWidget {
  final IconData icon;
  final String label;
  const ConversationMenuLabel({
    super.key,
    required this.icon,
    required this.label,
  });
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 21, color: Theme.of(context).colorScheme.primary),
      const SizedBox(width: 12),
      Flexible(child: Text(label, style: const TextStyle(fontSize: 14))),
    ],
  );
}
