// Bottom sheets that close on a pull-down from anywhere on them (N-8): the handle, the sheet's
// still parts, and scrolling content once it is at its top all drag the sheet the same way, one to
// one with the finger. As atlas-todo's useSheetDismiss and SheetScroll.

import 'package:flutter/foundation.dart';

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// How far a pull must drag the sheet, or how fast it must end, to close it (atlas-todo's values).
const sheetCloseDistance = 80.0;
const sheetCloseVelocity = 400.0;

/// [showModalBottomSheet] that a pull anywhere on closes (N-8). The route's own surface and drag
/// are off: [SheetPull] paints the sheet (Material 3's defaults, as the route would) and drags it,
/// so every pull moves all of it by the same rule.
Future<T?> showSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool? showDragHandle,
  bool useSafeArea = false,
  Color? backgroundColor,
  BoxConstraints? constraints,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: isScrollControlled,
  showDragHandle: false,
  enableDrag: false,
  useSafeArea: useSafeArea,
  backgroundColor: Colors.transparent,
  elevation: 0,
  constraints: constraints,
  builder: (ctx) => SheetPull(
    showDragHandle: showDragHandle ?? false,
    color: backgroundColor,
    child: builder(ctx),
  ),
);

/// A bottom sheet's surface (and drag handle) that follows a pull on the handle or a still part,
/// and a downward pull on scrolling content once that content is at its top. From the moment the sheet moves until the finger lifts, the
/// finger drives the sheet both ways and the content does not scroll; a long or fast pull closes
/// the sheet, a short one lets it spring back.
class SheetPull extends StatefulWidget {
  const SheetPull({
    super.key,
    required this.child,
    this.showDragHandle = false,
    this.color,
  });
  final Widget child;
  final bool showDragHandle;
  final Color? color;

  @override
  State<SheetPull> createState() => _SheetPullState();
}

class _SheetPullState extends State<SheetPull>
    with SingleTickerProviderStateMixin {
  int? _pointer;
  VelocityTracker? _tracker;
  bool _pulling = false;

  /// How far the sheet is pulled down, in logical pixels.
  late final _offset = AnimationController.unbounded(vsync: this);

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _move(double dy) => _offset.value = math.max(0, _offset.value + dy);

  bool _onScroll(ScrollNotification n) {
    if (_pointer == null || _pulling || n.metrics.axis != Axis.vertical) {
      return false;
    }
    // A pull past the top: an overscroll (clamping physics) or a scroll above it (bouncing).
    final past = switch (n) {
      OverscrollNotification(dragDetails: _?, :final overscroll)
          when overscroll < 0 =>
        -overscroll,
      ScrollUpdateNotification(dragDetails: _?, :final metrics)
          when metrics.pixels < metrics.minScrollExtent =>
        metrics.minScrollExtent - metrics.pixels,
      _ => null,
    };
    if (past == null) return false;
    _pulling = true;
    _offset.stop();
    _move(past);
    // Back to the top, which also ends the content's drag: the finger drives the sheet now.
    final position = Scrollable.maybeOf(n.context!)?.position;
    if (position != null) {
      scheduleMicrotask(() => position.jumpTo(position.minScrollExtent));
    }
    return false;
  }

  void _down(PointerDownEvent e) {
    if (_pointer != null) return;
    _pointer = e.pointer;
    _tracker = VelocityTracker.withKind(e.kind)
      ..addPosition(e.timeStamp, e.position);
  }

  void _moved(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    _tracker?.addPosition(e.timeStamp, e.position);
    if (_pulling) _move(e.delta.dy);
  }

  Future<void> _up(PointerEvent e) async {
    if (e.pointer != _pointer) return;
    final pulling = _pulling;
    final velocity = e is PointerUpEvent
        ? _tracker?.getVelocity().pixelsPerSecond.dy ?? 0
        : 0.0;
    _pointer = null;
    _tracker = null;
    _pulling = false;
    if (!pulling) return;
    // The route closes from where the pull left the sheet; one that refuses (unsaved input) stays.
    if ((_offset.value > sheetCloseDistance || velocity > sheetCloseVelocity) &&
        await Navigator.of(context).maybePop()) {
      return;
    }
    if (mounted) {
      unawaited(
        _offset.animateTo(
          0,
          duration: const Duration(milliseconds: 150),
          curve: Curves.easeOut,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), sheetTheme = theme.bottomSheetTheme;
    Widget body = widget.child;
    if (widget.showDragHandle) {
      final size = sheetTheme.dragHandleSize ?? const Size(32, 4);
      body = Stack(
        alignment: Alignment.topCenter,
        children: [
          Semantics(
            label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
            container: true,
            button: true,
            onTap: () => Navigator.of(context).maybePop(),
            child: SizedBox(
              width: math.max(size.width, kMinInteractiveDimension),
              height: math.max(size.height, kMinInteractiveDimension),
              child: Center(
                child: Container(
                  key: const ValueKey('sheet-drag-handle'),
                  width: size.width,
                  height: size.height,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(size.height / 2),
                    color:
                        sheetTheme.dragHandleColor ??
                        theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: kMinInteractiveDimension),
            child: body,
          ),
        ],
      );
    }
    final surface = Material(
      color:
          widget.color ??
          sheetTheme.modalBackgroundColor ??
          sheetTheme.backgroundColor ??
          theme.colorScheme.surfaceContainerLow,
      shape:
          sheetTheme.shape ??
          const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
      clipBehavior: Clip.antiAlias,
      child: body,
    );
    return Listener(
      onPointerDown: _down,
      onPointerMove: _moved,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        // The handle and still parts: scrolling content wins its own vertical drags, as in any
        // sheet. Once this drag starts, the pointer moves above drive the sheet.
        child: GestureDetector(
          onVerticalDragStart: (_) {
            _pulling = true;
            _offset.stop();
          },
          child: AnimatedBuilder(
            animation: _offset,
            builder: (_, child) => Transform.translate(
              offset: Offset(0, _offset.value),
              child: child,
            ),
            child: surface,
          ),
        ),
      ),
    );
  }
}

/// N-3a: the native phone layout (bottom tabs, floating +, bottom sheets). Only native Android
/// and iOS apps under 900 px use it; desktop apps and the web (including mobile browsers and
/// installed PWAs) never use the phone layout and instead use the compact sidebar overlay below
/// 600 px (N-2c).
bool isPhone(BuildContext context) =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS) &&
    MediaQuery.sizeOf(context).width < 900;

/// N-2c: a web or desktop window narrower than 600 px hides the sidebar rail and shows a floating
/// top-left toggle icon that opens the full sidebar as a slide-over drawer.
bool isCompactSidebar(BuildContext context) =>
    !isPhone(context) && MediaQuery.sizeOf(context).width < 600;

/// One row of [showActionSheet] (N-8b).
class SheetAction<T> {
  const SheetAction(
    this.value,
    this.icon,
    this.label, {
    this.color,
    this.checked = false,
    this.trailing,
    this.danger = false,
  });
  final T value;
  final IconData icon;
  final String label;
  final Color? color;

  /// Shows a tick: the current choice.
  final bool checked;

  /// Optional right-aligned context text (e.g. current section or count).
  final String? trailing;

  /// Styles the row in the theme's danger colour.
  final bool danger;
}

/// A rounded group of rows inside [showActionSheet] (N-8b), with an optional uppercase heading.
class SheetActionGroup<T> {
  const SheetActionGroup({this.title, required this.actions});
  final String? title;
  final List<SheetAction<T>> actions;
}

/// Uppercase section heading shared by grouped phone action sheets (N-8b).
class SheetSectionHeading extends StatelessWidget {
  const SheetSectionHeading(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.8,
          color: c.faint,
        ),
      ),
    );
  }
}

/// N-8b: a grouped bottom action sheet with optional [title], [subtitle], custom labeled
/// [headerBuilder] controls, and rounded [groups] of actions. Resolves to the picked value, or
/// null when closed. Pass either [groups] or a flat [actions] list.
Future<T?> showActionSheet<T>(
  BuildContext context, {
  String? title,
  String? subtitle,
  Widget Function(BuildContext ctx)? headerBuilder,
  List<SheetActionGroup<T>>? groups,
  List<SheetAction<T>>? actions,
  Key? key,
}) {
  final effectiveGroups = <SheetActionGroup<T>>[
    if (groups != null)
      for (final g in groups)
        if (g.actions.isNotEmpty) g,
    if (groups == null && actions != null && actions.isNotEmpty)
      SheetActionGroup<T>(actions: actions),
  ];
  return showSheet<T>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) {
      final c = ctx.c;
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.86,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(
              key: key,
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (title != null || subtitle != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (title != null)
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              color: c.text,
                            ),
                          ),
                        if (subtitle != null && subtitle.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12.5, color: c.faint),
                            ),
                          ),
                      ],
                    ),
                  ),
                if (headerBuilder != null) headerBuilder(ctx),
                for (final g in effectiveGroups) ...[
                  if (g.title != null) SheetSectionHeading(g.title!),
                  Container(
                    margin: EdgeInsets.fromLTRB(
                      14,
                      g.title == null ? 8 : 0,
                      14,
                      4,
                    ),
                    decoration: BoxDecoration(
                      color: c.raised,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: c.divider),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < g.actions.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              thickness: 1,
                              indent: 48,
                              color: c.divider,
                            ),
                          _SheetActionRow<T>(
                            action: g.actions[i],
                            onTap: () => Navigator.pop(ctx, g.actions[i].value),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

class _SheetActionRow<T> extends StatelessWidget {
  const _SheetActionRow({required this.action, required this.onTap});
  final SheetAction<T> action;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fg = action.danger ? c.danger : action.color;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
        child: Row(
          children: [
            Icon(action.icon, size: 20, color: fg ?? c.muted),
            const SizedBox(width: 13),
            Expanded(
              child: Text(
                action.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: fg ?? c.text,
                ),
              ),
            ),
            if (action.trailing != null && action.trailing!.isNotEmpty)
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.only(left: 8),
                  child: Text(
                    action.trailing!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(fontSize: 12.5, color: c.faint),
                  ),
                ),
              ),
            if (action.checked)
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Icon(Icons.check, size: 19, color: c.accentText),
              ),
          ],
        ),
      ),
    );
  }
}

/// What each app (its root navigator) has open, by id.
final _opened = Expando<Set<String>>();

/// N-11: runs [open] unless the sheet, dialog or view called [id] is already open (or still
/// opening or closing) in this app; then it does nothing and resolves to null. Every `show…` and
/// `pick…` entry point goes through it, so a second tap or shortcut never stacks a second copy.
Future<T?> openOnce<T>(
  BuildContext context,
  String id,
  Future<T?> Function() open,
) async {
  final nav = Navigator.maybeOf(context, rootNavigator: true);
  if (nav == null) return open();
  final opened = _opened[nav] ??= <String>{};
  if (!opened.add(id)) return null;
  try {
    return await open();
  } finally {
    opened.remove(id);
  }
}
