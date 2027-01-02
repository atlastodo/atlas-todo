import 'dart:async';

import 'sheet.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/store.dart';
import '../nav.dart';

import '../theme.dart';
import '../../core/strings.dart';

/// Rebuilds with whether the pointer is over [child].
class Hover extends StatefulWidget {
  const Hover({
    super.key,
    required this.builder,
    this.cursor = SystemMouseCursors.basic,
  });
  final Widget Function(BuildContext context, bool hovered) builder;
  final MouseCursor cursor;

  @override
  State<Hover> createState() => _HoverState();
}

class _HoverState extends State<Hover> {
  bool _hover = false;
  @override
  Widget build(BuildContext context) => MouseRegion(
    cursor: widget.cursor,
    onEnter: (_) => setState(() => _hover = true),
    onExit: (_) => setState(() => _hover = false),
    child: widget.builder(context, _hover),
  );
}

/// A small, muted icon button.
class IconBtn extends StatelessWidget {
  const IconBtn({
    super.key,
    required this.icon,
    required this.onTap,
    required this.tooltip,
    this.size = 20,
    this.color,
    this.active = false,
  });
  final IconData icon;
  final VoidCallback? onTap;

  /// N-22: the button's name, shown on hover and read by screen readers.
  final String tooltip;
  final double size;
  final Color? color;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    // HV-1: the hover is the button's own rounded square; a disabled one has none.
    final on = onTap != null;
    final btn = Hover(
      cursor: on ? SystemMouseCursors.click : SystemMouseCursors.basic,
      builder: (_, hovered) => _Focusable(
        onTap: onTap,
        builder: (focused) => AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            // HV-2: fades from a clear grey, never through transparent black.
            color: ((hovered || focused) && on) || active
                ? c.selected
                : c.selected.withValues(alpha: 0),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            size: size,
            color: on
                ? color ?? (active ? c.accent : c.muted)
                : c.faint.withValues(alpha: 0.6),
          ),
        ),
      ),
    );
    // N-22: a button to assistive technology, named by its tooltip.
    return Tooltip(
      message: tooltip,
      child: Semantics(
        button: true,
        enabled: on,
        onTap: onTap,
        child: ExcludeSemantics(child: btn),
      ),
    );
  }
}

/// N-22: any tappable area as a button: Tab reaches it, Enter or Space presses it, and assistive
/// technology hears a button, named by [label] (else by the text inside it) and, where given,
/// [selected] or [checked]. [builder] gets whether it is hovered and whether it shows the keyboard
/// focus; draw both alike. [tooltip], if any, shows on hover. A named target hides what is inside
/// it from assistive technology unless [keepChildren] (buttons of their own in it).
class TapTarget extends StatelessWidget {
  const TapTarget({
    super.key,
    required this.onTap,
    required this.builder,
    this.label,
    this.tooltip,
    this.selected,
    this.checked,
    this.keepChildren = false,
  });
  final bool keepChildren;
  final VoidCallback? onTap;
  final Widget Function(bool hovered, bool focused) builder;
  final String? label;
  final String? tooltip;
  final bool? selected;
  final bool? checked;

  @override
  Widget build(BuildContext context) {
    final on = onTap != null;
    final Widget area = Hover(
      cursor: on ? SystemMouseCursors.click : SystemMouseCursors.basic,
      builder: (_, hovered) => _Focusable(
        onTap: onTap,
        builder: (focused) => builder(hovered && on, focused),
      ),
    );
    final named = label ?? tooltip;
    final Widget button = Semantics(
      // Its own node where buttons inside stay theirs; else one with its tooltip.
      container: keepChildren,
      button: true,
      enabled: on,
      selected: selected,
      checked: checked,
      label: named,
      onTap: onTap,
      child: named == null || keepChildren
          ? area
          : ExcludeSemantics(child: area),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// N-22: Tab reaches the button and Enter or Space presses it; [builder] gets whether it shows
/// the keyboard focus. Not focusable while [onTap] is null.
class _Focusable extends StatefulWidget {
  const _Focusable({required this.onTap, required this.builder});
  final VoidCallback? onTap;
  final Widget Function(bool focused) builder;

  @override
  State<_Focusable> createState() => _FocusableState();
}

class _FocusableState extends State<_Focusable> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap;
    return FocusableActionDetector(
      enabled: onTap != null,
      onShowFocusHighlight: (v) => setState(() => _focused = v),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            onTap?.call();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // N-22: [TapTarget] offers the tap; a second one here would split it into two nodes, the
        // button without its name.
        excludeFromSemantics: true,
        onTap: onTap,
        child: widget.builder(_focused && onTap != null),
      ),
    );
  }
}

/// HV-1: opens [items] as a menu just under the widget [context] belongs to, as a menu button's
/// would; the chosen value, or null when dismissed.
Future<T?> showMenuBelow<T>(
  BuildContext context,
  List<PopupMenuEntry<T>> items,
) {
  final box = context.findRenderObject()! as RenderBox;
  final overlay =
      Overlay.of(context, rootOverlay: true).context.findRenderObject()!
          as RenderBox;
  final rect = Rect.fromPoints(
    box.localToGlobal(Offset(0, box.size.height), ancestor: overlay),
    box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
  );
  return showAppMenu<T>(
    context: context,
    useRootNavigator: true,
    position: RelativeRect.fromRect(rect, Offset.zero & overlay.size),
    items: items,
  );
}

/// N-23: [showMenu], over a dimmed page, so it reads as a layer over the tasks that a tap outside
/// closes. Every menu in the app opens through this.
Future<T?> showAppMenu<T>({
  required BuildContext context,
  required RelativeRect position,
  required List<PopupMenuEntry<T>> items,
  bool useRootNavigator = false,
}) async {
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final dark = Theme.of(context).brightness == Brightness.dark;
  final scrim = _MenuScrim(Colors.black.withValues(alpha: dark ? 0.45 : 0.18));
  unawaited(navigator.push(scrim));
  try {
    return await showMenu<T>(
      context: context,
      useRootNavigator: useRootNavigator,
      position: position,
      items: items,
    );
  } finally {
    if (scrim.isCurrent) {
      navigator.pop();
    } else if (scrim.isActive) {
      navigator.removeRoute(scrim);
    }
  }
}

/// N-23: the dimmed page under a menu; the menu's own barrier takes the taps.
class _MenuScrim extends PopupRoute<void> {
  _MenuScrim(this._color);
  final Color _color;
  @override
  Color? get barrierColor => _color;
  @override
  bool get barrierDismissible => false;
  @override
  String? get barrierLabel => null;
  @override
  Duration get transitionDuration => const Duration(milliseconds: 150);
  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => const SizedBox.shrink();
}

/// HV-1: an [IconBtn] that opens a menu under itself. Every icon that opens a menu uses this,
/// so it looks and hovers like the icon buttons beside it.
class MenuBtn<T> extends StatelessWidget {
  const MenuBtn({
    super.key,
    required this.icon,
    required this.itemBuilder,
    required this.onSelected,
    required this.tooltip,
    this.size = 20,
    this.color,
    this.enabled = true,
  });
  final IconData icon;
  final List<PopupMenuEntry<T>> Function(BuildContext) itemBuilder;
  final ValueChanged<T> onSelected;

  /// N-22: the button's name.
  final String tooltip;
  final double size;
  final Color? color;
  final bool enabled;

  @override
  Widget build(BuildContext context) => Builder(
    builder: (ctx) => IconBtn(
      icon: icon,
      tooltip: tooltip,
      size: size,
      color: color,
      onTap: !enabled
          ? null
          : () async {
              final v = await showMenuBelow<T>(ctx, itemBuilder(ctx));
              if (v != null) onSelected(v);
            },
    ),
  );
}

/// A segmented control in the original's style (List | Board, Month | Week).
class Segmented<T> extends StatelessWidget {
  const Segmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.expand = false,
    this.names = const {},
  });
  final T value;
  final List<(T, String)> options;

  /// N-22: what a screen reader calls the options shown as symbols.
  final Map<T, String> names;
  final ValueChanged<T> onChanged;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget seg((T, String) o) {
      final sel = o.$1 == value;
      final child = GestureDetector(
        onTap: () => onChanged(o.$1),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: sel ? c.accent : c.accent.withValues(alpha: 0),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              o.$2,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w500,
                color: sel ? Colors.white : c.muted,
              ),
            ),
          ),
        ),
      );
      final button = Semantics(
        container: true,
        button: true,
        selected: sel,
        label: names[o.$1] ?? o.$2,
        onTap: () => onChanged(o.$1),
        excludeSemantics: true,
        child: child,
      );
      return expand ? Expanded(child: button) : button;
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.raised,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: c.border),
      ),
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [for (final o in options) seg(o)],
      ),
    );
  }
}

class Dot extends StatelessWidget {
  const Dot(this.color, {super.key, this.size = 8});
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// "DESIGN 6"-style small caps label.
class Caps extends StatelessWidget {
  const Caps(this.text, {super.key, this.color, this.trailing});
  final String text;
  final Color? color;
  final String? trailing;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: text.toUpperCase()),
          if (trailing != null)
            TextSpan(
              text: '  $trailing',
              style: TextStyle(color: c.faint, fontWeight: FontWeight.w500),
            ),
        ],
      ),
      style: TextStyle(
        fontSize: 12.5,
        letterSpacing: 0.8,
        fontWeight: FontWeight.w600,
        color: color ?? c.muted,
      ),
    );
  }
}

/// A rounded tinted chip: labels, date chips on cards.
/// SE-1b: one option in a row of choices. The chosen one is a solid accent fill with white text
/// (and a white [icon]); the others are outlined, with [icon] in its own [iconColor].
class ChoicePill extends StatelessWidget {
  const ChoicePill({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.iconColor,
  });
  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final IconData? icon;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final on = onTap != null;
    return Semantics(
      button: true,
      enabled: on,
      selected: selected,
      child: Hover(
        cursor: on ? SystemMouseCursors.click : SystemMouseCursors.basic,
        builder: (_, h) => GestureDetector(
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: selected ? c.accent : (h && on ? c.hover : c.surface),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: selected ? c.accent : c.border),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(
                    icon,
                    size: 17,
                    color: selected ? Colors.white : (iconColor ?? c.muted),
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    softWrap: false,
                    style: TextStyle(
                      fontSize: 14,
                      color: selected ? Colors.white : c.text,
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
}

class Pill extends StatelessWidget {
  const Pill({
    super.key,
    required this.child,
    this.color,
    this.onTap,
    this.padding,
  });
  final Widget child;
  final Color? color;
  final VoidCallback? onTap;
  final EdgeInsets? padding;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final body = Container(
      padding:
          padding ?? const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color ?? c.selected,
        borderRadius: BorderRadius.circular(6),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(fontSize: 12.5, color: c.muted),
        child: child,
      ),
    );
    if (onTap == null) return body;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(onTap: onTap, child: body),
    );
  }
}

class LabelPill extends StatelessWidget {
  const LabelPill({
    super.key,
    required this.name,
    required this.color,
    this.onRemove,
  });
  final String name;
  final Color color;
  final VoidCallback? onRemove;
  @override
  Widget build(BuildContext context) => Pill(
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Dot(color, size: 7),
        const SizedBox(width: 5),
        Text(name),
        if (onRemove != null) ...[
          const SizedBox(width: 4),
          // N-22: a named button.
          TapTarget(
            onTap: onRemove,
            tooltip: tr('Remove label {{name}}', {'name': name}),
            builder: (h, f) => Icon(
              Icons.close,
              size: 13,
              color: h || f ? context.c.text : context.c.faint,
            ),
          ),
        ],
      ],
    ),
  );
}

/// The page title row every screen starts with. On phones the actions move to a toolbar row under
/// the title, the way the original lays out "Plan day · Select · ≡" (spec N-3).
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    this.leading,
    this.actions = const [],
    this.subtitle,
    this.toolbarLeading,
  });
  final String title;
  final Widget? leading;
  final List<Widget> actions;
  final String? subtitle;

  /// An action that leads the toolbar (Plan day on Today).
  final Widget? toolbarLeading;

  // N-2d: the title's line is as tall as the tallest button, so it sits at one height everywhere.
  static const _top = 14.0, _line = 48.0;

  /// N-2d: how far down the page the title's middle is, outside the phone layout.
  static const titleCenter = _top + _line / 2;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final narrow = isPhone(context);
    final nav = Nav.maybeOf(context);
    const wideSize = 24.0, wideHeight = 34 / 24;
    // N-2d: centres the title on its line; the subtitle follows right under it.
    final titlePad = narrow
        ? 0.0
        : (_line -
                  MediaQuery.textScalerOf(context).scale(wideSize) *
                      wideHeight) /
              2;
    final titleBlock = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (titlePad > 0) SizedBox(height: titlePad),
          Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: narrow ? 26 : wideSize,
              height: narrow ? null : wideHeight,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
          if (subtitle != null)
            Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: c.muted, fontSize: 13),
            ),
        ],
      ),
    );
    if (!narrow) {
      final sidebarHidden = nav?.sidebarHidden ?? false;
      return Padding(
        padding: EdgeInsets.fromLTRB(sidebarHidden ? 56 : 28, _top, 20, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (leading != null)
              SizedBox(
                height: _line,
                child: Center(widthFactor: 1, child: leading),
              ),
            if (leading != null) const SizedBox(width: 10),
            titleBlock,
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: _line),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [?toolbarLeading, ...actions],
              ),
            ),
          ],
        ),
      );
    }
    final hasToolbar = toolbarLeading != null || actions.isNotEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 14, 10, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 10)],
              titleBlock,
              if (nav != null && nav.current.kind != DestKind.search)
                IconBtn(
                  icon: Icons.search,
                  size: 24,
                  tooltip: tr('Search'),
                  onTap: () => nav.go(const Destination(DestKind.search)),
                ),
            ],
          ),
          if (hasToolbar)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  ?toolbarLeading,
                  const Spacer(),
                  Flexible(
                    flex: 100,
                    child: SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      reverse: true,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: actions,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Centred column with the original's reading width.
/// PERF-1: rows a [ListPage] builds as they scroll into view (elsewhere, a column of them).
class LazyRows extends StatelessWidget {
  const LazyRows({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: children,
  );
}

/// PERF-1: one row of a lazy list, at the content's width (as a stretched [Column] child would be).
class ContentRow extends StatelessWidget {
  const ContentRow({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => ContentWidth(
    child: SizedBox(width: double.infinity, child: child),
  );
}

class ContentWidth extends StatelessWidget {
  const ContentWidth({super.key, required this.child, this.maxWidth = 880});
  final Widget child;
  final double maxWidth;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: child,
    ),
  );
}

/// C-10, S-6, P-8: a one-line hint where a screen has nothing to show yet, leaving the screen
/// itself (a calendar grid, the charts, Add task) in place.
class InlineHint extends StatelessWidget {
  const InlineHint(this.text, {super.key, this.icon = Icons.info_outline});
  final String text;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Icon(icon, size: 18, color: c.faint),
          const SizedBox(width: 10),
          Expanded(
            child: Text(text, style: TextStyle(color: c.muted)),
          ),
        ],
      ),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
  });
  final IconData icon;
  final String title;
  final String? message;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 56, horizontal: 24),
      child: Column(
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: c.accentSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 30, color: c.accent),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          if (message != null) ...[
            const SizedBox(height: 4),
            Text(
              message!,
              textAlign: TextAlign.center,
              style: TextStyle(color: c.muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// A dashed "+ Add …" button (Add habit, Add task on a board column).
class DashedAddButton extends StatelessWidget {
  const DashedAddButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon = Icons.add,
  });
  final String label;
  final VoidCallback onTap;
  final IconData icon;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return TapTarget(
      onTap: onTap,
      builder: (h, f) => CustomPaint(
        painter: _DashedBorder(h || f ? c.accent : c.border),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 12),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: c.accentText),
              const SizedBox(width: 8),
              // N-15: a long label wraps rather than overflowing.
              Flexible(
                child: Text(
                  label,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: c.accentText,
                    fontWeight: FontWeight.w500,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  _DashedBorder(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)),
      );
    for (final metric in path.computeMetrics()) {
      for (double d = 0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => old.color != color;
}

/// Prompt for a line of text (new project, rename section, …).
Future<String?> promptText(
  BuildContext context, {
  required String title,
  String initial = '',
  String hint = '',
  String? action,
  bool obscure = false,
  String? message,
  Key? fieldKey,
}) {
  final ctrl = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        title,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (message != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(message),
              ),
            TextField(
              key: fieldKey,
              controller: ctrl,
              autofocus: true,
              obscureText: obscure,
              decoration: InputDecoration(hintText: hint),
              onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
          child: Text(action ?? tr('Save')),
        ),
      ],
    ),
  );
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String? action,
}) async {
  final label = action ?? tr('Delete');
  final r = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        title,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      content: SizedBox(width: 380, child: Text(message)),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: ctx.c.danger),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(label),
        ),
      ],
    ),
  );
  return r ?? false;
}

/// Undo with its toast (spec/history.md HI-6): "Undone" offers Redo, and the other way round.
void undoWithToast(BuildContext context) {
  final store = context.readStore;
  if (!store.undo()) return toast(context, tr('Nothing to undo'));
  toast(
    context,
    tr('Undone'),
    action: tr('Redo'),
    onAction: () => store.redo(),
  );
}

void redoWithToast(BuildContext context) {
  final store = context.readStore;
  if (!store.redo()) return toast(context, tr('Nothing to redo'));
  toast(
    context,
    tr('Redone'),
    action: tr('Undo'),
    onAction: () => store.undo(),
  );
}

/// The toast on screen, replaced by the next one (TO-1).
OverlayEntry? _toastEntry;

/// Vertical lift (toast height + gap) the phone + button and focus bar take to clear a toast (TO-1).
final _toastLift = ValueNotifier<double>(0);
ValueListenable<double> get toastLift => _toastLift;

const _toastFabGap = 12.0;

/// TO-1…2: a toast at the bottom centre, after atlas-todo's `ToastProvider.tsx`: on phones the full
/// width just above the bottom bar, pushing the + button up above it, else up to 384 px wide; it
/// rises from the bottom, wraps to three lines, has ✕, and a bar that drains over the toast
/// duration (SE-3). [action] (Undo) and [secondary] (Open, shown first) run and close it.
void toast(
  BuildContext context,
  String message, {
  String? action,
  VoidCallback? onAction,
  String? secondary,
  VoidCallback? onSecondary,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  final seconds = StoreScope.maybeOf(context)?.prefs.toastSeconds ?? 4;
  final old = _toastEntry;
  final previousLift = (old?.mounted ?? false) ? _toastLift.value : 0.0;
  late final OverlayEntry entry;
  final key = UniqueKey(); // one state for the toast's life, however often the overlay rebuilds
  entry = OverlayEntry(
    builder: (_) => _Toast(
      key: key,
      message: message,
      duration: Duration(seconds: seconds),
      previousLift: previousLift,
      onLift: (lift) {
        if (identical(_toastEntry, entry)) _toastLift.value = lift;
      },
      actions: [
        if (secondary != null) (secondary, onSecondary ?? () {}),
        if (action != null) (action, onAction ?? () {}),
      ],
      onDone: () {
        if (entry.mounted) entry.remove();
        if (identical(_toastEntry, entry)) {
          _toastEntry = null;
          _toastLift.value = 0;
        }
      },
      onDispose: () {
        if (identical(_toastEntry, entry)) {
          _toastEntry = null;
          scheduleMicrotask(() {
            if (_toastEntry == null) _toastLift.value = 0;
          });
        }
      },
    ),
  );
  _toastEntry = entry;
  if (old?.mounted ?? false) old!.remove();
  overlay.insert(entry);
}

class _Toast extends StatefulWidget {
  const _Toast({
    super.key,
    required this.message,
    required this.duration,
    required this.previousLift,
    required this.onLift,
    required this.actions,
    required this.onDone,
    required this.onDispose,
  });
  final String message;
  final Duration duration;
  final double previousLift;
  final ValueChanged<double> onLift;
  final List<(String, VoidCallback)> actions;
  final VoidCallback onDone;
  final VoidCallback onDispose;

  @override
  State<_Toast> createState() => _ToastState();
}

class _ToastState extends State<_Toast> with TickerProviderStateMixin {
  final _cardKey = GlobalKey();
  late final _show = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
  );
  late final _curve = CurvedAnimation(
    parent: _show,
    curve: Curves.easeOutCubic,
  );
  // TO-1: the drain is the toast's clock, so it keeps real time when the system asks for less
  // motion (which shortens every other animation, N-26).
  late final _drain = AnimationController(
    vsync: this,
    duration: widget.duration,
    animationBehavior: AnimationBehavior.preserve,
  )..forward().whenComplete(_close);
  bool _closing = false;
  double? _targetLift;
  double _currentLift = 0;
  double _closeFromLift = 0;
  double _closeFromCurve = 1;

  @override
  void initState() {
    super.initState();
    _currentLift = widget.previousLift;
    _show.addListener(_syncLift);
    _show.forward();
    // N-27: a screen reader says the toast; its actions are reachable as buttons.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _measure();
      announce(context, widget.message);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measure();
    });
  }

  void _measure() {
    final box = _cardKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final next = box.size.height + _toastFabGap;
    if (_targetLift == next) return;
    _targetLift = next;
    _syncLift();
  }

  void _syncLift() {
    final target = _targetLift;
    if (target == null) return;
    final t = _curve.value;
    final lift = _closing
        ? _closeFromLift * (_closeFromCurve > 0 ? t / _closeFromCurve : 0)
        : widget.previousLift + (target - widget.previousLift) * t;
    _currentLift = lift;
    widget.onLift(lift);
  }

  Future<void> _close() async {
    if (_closing || !mounted) return;
    _closing = true;
    _closeFromLift = _currentLift;
    _closeFromCurve = _curve.value;
    _drain.stop();
    await _show.reverse();
    widget.onDone();
  }

  @override
  void dispose() {
    _show.removeListener(_syncLift);
    _curve.dispose();
    _show.dispose();
    _drain.dispose();
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final phone = isPhone(context);
    final mq = MediaQuery.of(context);
    final fg = dark ? c.text : Colors.white;
    final bottom =
        mq.viewInsets.bottom +
        mq.viewPadding.bottom +
        // Phones: 16 px above the 64 px bottom bar; the + button lifts above the toast (TO-1).
        (phone ? 64 + 16 : 24);
    return Positioned(
      left: 16,
      right: 16,
      bottom: bottom,
      child: Center(
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.6),
            end: Offset.zero,
          ).animate(_curve),
          child: FadeTransition(
            opacity: _curve,
            child: ConstrainedBox(
              key: _cardKey,
              constraints: BoxConstraints(
                maxWidth: phone ? double.infinity : 384,
              ),
              child: Semantics(
                liveRegion: true,
                child: Material(
                  key: const ValueKey('toast'),
                  color: dark ? c.selected : c.text,
                  elevation: 6,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: dark ? c.border : c.text),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(14, 6, 4, 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                widget.message,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: fg, fontSize: 13.5),
                              ),
                            ),
                            for (final (i, (label, run))
                                in widget.actions.indexed)
                              TextButton(
                                key: ValueKey(
                                  i == widget.actions.length - 1
                                      ? 'toast-action'
                                      : 'toast-secondary',
                                ),
                                style: TextButton.styleFrom(
                                  foregroundColor: dark
                                      ? c.accentText
                                      : c.accentSoft,
                                  visualDensity: VisualDensity.compact,
                                ),
                                onPressed: () {
                                  run();
                                  _close();
                                },
                                child: Text(
                                  label,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            IconButton(
                              key: const ValueKey('toast-close'),
                              tooltip: tr('Close'),
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.close,
                                size: 16,
                                color: fg.withValues(alpha: 0.7),
                              ),
                              onPressed: _close,
                            ),
                          ],
                        ),
                      ),
                      // The time Undo stays available, draining right to left.
                      AnimatedBuilder(
                        animation: _drain,
                        builder: (_, _) => Align(
                          alignment: Alignment.centerLeft,
                          child: FractionallySizedBox(
                            widthFactor: 1 - _drain.value,
                            child: Container(
                              height: 2,
                              color: c.accent.withValues(alpha: 0.8),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// L10N-2: the name of an accent (`blue`) or of one of [projectColors] (`#3b82f6`), for assistive
/// technology and tooltips.
String colorName(String key) => switch (key.toLowerCase()) {
  'indigo' || '#6366f1' => tr('Indigo'),
  'blue' || '#3b82f6' => tr('Blue'),
  '#06b6d4' => tr('Cyan'),
  'emerald' || '#10b981' => tr('Emerald'),
  '#84cc16' => tr('Lime'),
  'amber' || '#f59e0b' => tr('Amber'),
  '#f97316' => tr('Orange'),
  '#ef4444' => tr('Red'),
  'rose' || '#ec4899' => tr('Pink'),
  'violet' || '#8b5cf6' => tr('Violet'),
  '#14b8a6' => tr('Teal'),
  '#a855f7' => tr('Purple'),
  _ => key,
};

/// N-22: one colour of a choice, as a button named by its colour that says whether it is chosen.
class ColorSwatchButton extends StatelessWidget {
  const ColorSwatchButton({
    super.key,
    required this.color,
    required this.name,
    required this.selected,
    required this.onTap,
    this.size = 28,
  });
  final Color color;
  final String name;
  final bool selected;
  final VoidCallback onTap;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return TapTarget(
      tooltip: name,
      selected: selected,
      onTap: onTap,
      builder: (h, f) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected
                ? c.text
                : f || h
                ? c.muted
                : Colors.transparent,
            width: 2,
          ),
        ),
        child: selected
            ? Icon(Icons.check, size: size * 0.57, color: Colors.white)
            : null,
      ),
    );
  }
}

/// N-27: says [message] through the screen reader, if one is on; politely, after what it is
/// reading.
void announce(BuildContext context, String message) {
  SemanticsService.sendAnnouncement(
    View.of(context),
    message,
    Directionality.of(context),
  );
}
