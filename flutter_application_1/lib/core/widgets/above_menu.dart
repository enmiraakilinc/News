// Açılır menüyü basılan düğmenin hemen üstünde açar; yer yoksa altında.
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

/// [context] düğmenin kendi context'i olmalı.
Future<T?> showMenuAbove<T>(
  BuildContext context,
  List<PopupMenuEntry<T>> items, {
  T? selected,
}) {
  final navigator = Navigator.of(context);
  return navigator.push(
    _AboveMenuRoute<T>(
      anchor: context,
      items: items,
      selected: selected,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    ),
  );
}

/// PopupMenuButton yerine geçer.
class AboveMenuButton<T> extends StatelessWidget {
  const AboveMenuButton({
    super.key,
    required this.itemBuilder,
    this.onSelected,
    this.onOpened,
    this.onCanceled,
    this.enabled = true,
    this.tooltip,
    this.icon,
    this.child,
    this.initialValue,
  });
  final PopupMenuItemBuilder<T> itemBuilder;
  final ValueChanged<T>? onSelected;
  final VoidCallback? onOpened;
  final VoidCallback? onCanceled;
  final bool enabled;
  final String? tooltip;
  final Widget? icon;

  /// Verilirse simge düğmesi yerine bu gösterilir.
  final Widget? child;
  final T? initialValue;

  Future<void> _open(BuildContext context) async {
    final result = showMenuAbove<T>(
      context,
      itemBuilder(context),
      selected: initialValue,
    );
    onOpened?.call();
    final value = await result;
    if (!context.mounted) return;
    if (value == null) {
      onCanceled?.call();
    } else {
      onSelected?.call(value);
    }
  }

  @override
  Widget build(BuildContext context) => Builder(
    builder: (context) {
      final onTap = enabled ? () => _open(context) : null;
      if (child == null) {
        return IconButton(
          tooltip: tooltip,
          icon: icon ?? const Icon(Icons.more_vert),
          onPressed: onTap,
        );
      }
      return Tooltip(
        message: tooltip ?? '',
        child: InkWell(onTap: onTap, child: child),
      );
    },
  );
}

class _AboveMenuRoute<T> extends PopupRoute<T> {
  _AboveMenuRoute({
    required this.anchor,
    required this.items,
    required this.selected,
    required this.themes,
    required this.label,
  }) : super(requestFocus: false);
  final BuildContext anchor;
  final List<PopupMenuEntry<T>> items;
  final T? selected;
  final CapturedThemes themes;
  final String label;
  Rect _rect = Rect.zero;

  @override
  Color? get barrierColor => null;
  @override
  bool get barrierDismissible => true;
  @override
  String get barrierLabel => label;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 150);

  Rect _read() {
    if (!anchor.mounted) return _rect;
    final box = anchor.findRenderObject() as RenderBox;
    final overlay = navigator!.overlay!.context.findRenderObject();
    return box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  }

  @override
  Widget buildPage(BuildContext context, _, _) {
    final media = MediaQuery.of(context);
    return StatefulBuilder(
      builder: (context, setState) {
        // Klavye kapanırken düğme yer değiştirir; çizimden sonra yeniden ölç.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted && _read() != _rect) {
            setState(() => _rect = _read());
          }
        });
        if (_rect == Rect.zero) _rect = _read();
        return CustomSingleChildLayout(
          delegate: _AboveLayout(
            _rect,
            media.padding.top + 8,
            max(media.viewInsets.bottom, media.padding.bottom) + 8,
          ),
          // PopupMenuItem bir menü rolünün altında olmak zorunda.
          child: Semantics(
            role: SemanticsRole.menu,
            scopesRoute: true,
            namesRoute: true,
            explicitChildNodes: true,
            label: MaterialLocalizations.of(context).popupMenuLabel,
            child: themes.wrap(Builder(builder: _menu)),
          ),
        );
      },
    );
  }

  Widget _menu(BuildContext context) {
    final theme = PopupMenuTheme.of(context);
    return Material(
      color: theme.color ?? Theme.of(context).colorScheme.surfaceContainer,
      shape:
          theme.shape ??
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      elevation: theme.elevation ?? 3,
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 112, maxWidth: 280),
        child: IntrinsicWidth(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final item in items)
                  selected != null && item.represents(selected)
                      ? Ink(color: Theme.of(context).highlightColor, child: item)
                      : item,
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget buildTransitions(_, Animation<double> animation, _, Widget child) =>
      FadeTransition(opacity: animation, child: child);
}

class _AboveLayout extends SingleChildLayoutDelegate {
  _AboveLayout(this.anchor, this.top, this.bottomInset);
  final Rect anchor;
  final double top;
  final double bottomInset;
  static const gap = 0.0;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final above = anchor.top - gap - top;
    final below =
        constraints.maxHeight - bottomInset - anchor.bottom - gap;
    return BoxConstraints(
      maxWidth: max(0, constraints.maxWidth - 16),
      maxHeight: max(48, max(above, below)),
    );
  }

  @override
  Offset getPositionForChild(Size size, Size child) {
    final x = anchor.center.dx > size.width / 2
        ? anchor.right - child.width
        : anchor.left;
    var y = anchor.top - gap - child.height;
    if (y < top &&
        anchor.bottom + gap + child.height <= size.height - bottomInset) {
      y = anchor.bottom + gap;
    }
    return Offset(
      x.clamp(8, max(8, size.width - child.width - 8)),
      max(top, y),
    );
  }

  @override
  bool shouldRelayout(_AboveLayout old) =>
      old.anchor != anchor ||
      old.top != top ||
      old.bottomInset != bottomInset;
}
