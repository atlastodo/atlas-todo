import 'package:flutter/rendering.dart'
    show PipelineOwner, RenderEditable, RenderProxyBox;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/quick_add.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../theme.dart';
import 'common.dart';
import '../../core/format.dart';
import '../../core/recurrence.dart';
import 'pickers.dart';
import 'repeat_editor.dart';
import 'sheet.dart';
import '../nav.dart';
import '../palette.dart' show showCompose;
import 'task_row.dart' show pickLabels;
import '../../core/strings.dart';

/// Colours the phrases quick add recognised (dates, #project, @labels, priority, repeat) as you
/// type; [_HighlightBehind] paints their background.
class QuickAddController extends TextEditingController {
  List<Span> spans = [];
  Color highlightText = Colors.black;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    final shown = [
      for (final s in spans)
        if (s.end <= text.length) s,
    ];
    // Cut where a phrase or the word a keyboard is composing (underlined) starts or ends.
    final cuts = {
      0,
      text.length,
      for (final s in shown) ...[s.start, s.end],
      if (composing.isValid) ...[composing.start, composing.end],
    }.toList()..sort();
    return TextSpan(
      style: style,
      children: [
        for (var i = 0; i + 1 < cuts.length; i++)
          TextSpan(
            text: text.substring(cuts[i], cuts[i + 1]),
            style: TextStyle(
              color: shown.any((s) => s.start <= cuts[i] && cuts[i] < s.end)
                  ? highlightText
                  : null,
              fontWeight:
                  shown.any((s) => s.start <= cuts[i] && cuts[i] < s.end)
                  ? FontWeight.w500
                  : null,
              decoration:
                  composing.isValid &&
                      composing.start <= cuts[i] &&
                      cuts[i] < composing.end
                  ? TextDecoration.underline
                  : null,
            ),
          ),
      ],
    );
  }
}

/// QA-2: paints the recognised phrases' background behind the text field in [child]. A text style's
/// own background would cover the cursor and the selection, which Flutter paints under the text.
class _HighlightBehind extends SingleChildRenderObjectWidget {
  const _HighlightBehind({
    required this.controller,
    required this.scroll,
    required this.color,
    required super.child,
  });
  final QuickAddController controller;
  final ScrollController scroll;
  final Color color;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderHighlightBehind(controller, scroll, color);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderHighlightBehind renderObject,
  ) {
    renderObject
      ..color = color
      ..markNeedsPaint();
  }
}

class _RenderHighlightBehind extends RenderProxyBox {
  _RenderHighlightBehind(this.controller, ScrollController scroll, this.color)
    : _repaint = Listenable.merge([controller, scroll]);
  final QuickAddController controller;
  final Listenable _repaint;
  Color color;

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _repaint.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _repaint.removeListener(markNeedsPaint);
    super.detach();
  }

  RenderEditable? _editable() {
    RenderEditable? found;
    void visit(RenderObject o) {
      if (found != null) return;
      if (o is RenderEditable) {
        found = o;
      } else {
        o.visitChildren(visit);
      }
    }

    visitChildren(visit);
    return found;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final editable = controller.spans.isEmpty ? null : _editable();
    if (editable != null) {
      final at = offset + editable.localToGlobal(Offset.zero, ancestor: this);
      final paint = Paint()..color = color;
      for (final s in controller.spans) {
        if (s.end > controller.text.length) continue;
        for (final box in editable.getBoxesForSelection(
          TextSelection(baseOffset: s.start, extentOffset: s.end),
        )) {
          // Only what is in view of a field scrolled sideways.
          final rect = box.toRect().intersect(Offset.zero & editable.size);
          if (rect.width > 0 && rect.height > 0) {
            context.canvas.drawRect(rect.shift(at), paint);
          }
        }
      }
    }
    super.paint(context, offset);
  }
}

/// The quick-add input: natural language in, a task out. "Buy milk tomorrow 5pm #Home @errand p1".
class QuickAddField extends StatefulWidget {
  const QuickAddField({
    super.key,
    this.projectId,
    this.sectionId,
    this.parentId,
    this.defaultDue,
    this.labelId,
    this.hint,
    this.autofocus = false,
    this.onClose,
    this.onCreated,
    this.onDraftChanged,
    this.dense = false,
    this.sheet = false,
  });
  final String? projectId;
  final String? sectionId;
  final String? parentId;
  final int? defaultDue;

  /// QA-4: a label's list adds its label to every task.
  final String? labelId;
  final String? hint;
  final bool autofocus;
  final VoidCallback? onClose;
  final ValueChanged<Task>? onCreated;

  /// Whether the field holds a draft (any non-blank text), on each change of that.
  final ValueChanged<bool>? onDraftChanged;
  final bool dense;

  /// In the phone compose sheet (QA-13: no example line).
  final bool sheet;

  @override
  State<QuickAddField> createState() => _QuickAddFieldState();

  static final _screenFields = <_QuickAddFieldState>[];

  /// N-7: focuses the screen's own quick add (not a section's or a subtask's) when one is shown.
  /// Returns false when there is none, so the caller can open the compose dialog instead.
  static bool focusScreenField() {
    for (final s in _screenFields.reversed) {
      if (s.mounted && (ModalRoute.of(s.context)?.isCurrent ?? true)) {
        s._focus.requestFocus();
        return true;
      }
    }
    return false;
  }
}

/// One row of the `#` / `@` suggestion list (QA-8).
class _Suggestion {
  _Suggestion(this.label, this.insert, {this.create = false, this.color});
  final String label;
  final String insert;
  final bool create;
  final Color? color;
}

class _QuickAddFieldState extends State<QuickAddField> {
  final _ctrl = QuickAddController();
  final _scroll = ScrollController();
  late final _focus = FocusNode(onKeyEvent: _onKey);
  QuickAddResult? _parsed;

  /// QA-10: the recognised phrases the user unlinked; one is forgotten once it leaves the text.
  final _unlinked = <String>{};

  /// The text, cursor and parse the field last saw, to tell a one-character Backspace (QA-10).
  String _lastText = '';
  TextSelection _lastSelection = const TextSelection.collapsed(offset: -1);
  QuickAddResult? _lastParsed;
  bool _restoring = false;

  /// QA-9: what the compose bar picked.
  final _draft = ComposeDraft();
  bool _notesOpen = false;
  final _notes = TextEditingController();

  /// QA-17: ✕ on the Labels chip dropped the list's label.
  bool _dropLabel = false;

  /// QA-8: suggestions for the `#`/`@` word at the caret, and the highlighted one.
  List<_Suggestion> _suggestions = [];
  int _highlight = 0;
  bool _suggestClosed = false;

  /// The `#`/`@` word the caret is in: its start and its text up to the caret, or null.
  (int, String)? _tokenAtCaret() {
    final sel = _ctrl.selection;
    if (!sel.isValid || !sel.isCollapsed) return null;
    final text = _ctrl.text;
    final caret = sel.baseOffset;
    var start = caret;
    while (start > 0 && !RegExp(r'\s').hasMatch(text[start - 1])) {
      start--;
    }
    final word = text.substring(start, caret);
    if (word.isEmpty || (word[0] != '#' && word[0] != '@')) return null;
    return (start, word);
  }

  /// Where the word at [start] ends.
  int _wordEnd(int start) {
    final space = _ctrl.text.indexOf(RegExp(r'\s'), start);
    return space < 0 ? _ctrl.text.length : space;
  }

  void _suggest() {
    final store = context.readStore;
    final tok = _tokenAtCaret();
    if (tok == null || _suggestClosed) {
      if (_suggestions.isNotEmpty) setState(() => _suggestions = const []);
      if (tok == null) _suggestClosed = false;
      return;
    }
    final (start, word) = tok;
    // What Create would make: the whole word, also with the caret inside it.
    final name = _ctrl.text.substring(start + 1, _wordEnd(start));
    final exact = name.toLowerCase();
    final q = word.substring(1).toLowerCase();
    final out = <_Suggestion>[];
    if (word[0] == '#') {
      for (final p in store.activeProjects) {
        if (p.name.toLowerCase().contains(q)) {
          out.add(_Suggestion(p.name, '#${p.name}', color: hex(p.color)));
        }
      }
      if (q.isNotEmpty &&
          !store.activeProjects.any((p) => p.name.toLowerCase() == exact)) {
        out.add(
          _Suggestion(
            tr('Create project “{{name}}”', {'name': name}),
            '#$name',
            create: true,
          ),
        );
      }
    } else {
      for (final l in store.labels) {
        if (l.name.toLowerCase().contains(q)) {
          out.add(_Suggestion(l.name, '@${l.name}', color: hex(l.color)));
        }
      }
      if (q.isNotEmpty &&
          !store.labels.any((l) => l.name.toLowerCase() == exact)) {
        out.add(
          _Suggestion(
            tr('Create label “{{name}}”', {'name': name}),
            '@$name',
            create: true,
          ),
        );
      }
    }
    setState(() {
      _suggestions = out.take(8).toList();
      _highlight = _highlight.clamp(
        0,
        _suggestions.isEmpty ? 0 : _suggestions.length - 1,
      );
    });
  }

  void _accept(_Suggestion s) {
    final store = context.readStore;
    final tok = _tokenAtCaret();
    if (tok == null) return;
    if (s.create) {
      if (s.insert.startsWith('#')) {
        store.addProject(s.insert.substring(1));
      } else {
        store.addLabel(s.insert.substring(1));
      }
    }
    final (start, word) = tok;
    final text = _ctrl.text;
    // QA-8: the caret may be inside the word: replace all of it (all the words of a project already
    // there), but keep words it was only typed in front of ("#|milk").
    final insert = s.insert.toLowerCase();
    final lower = text.toLowerCase();
    final wordEnd = _wordEnd(start);
    final whole = start + insert.length;
    final int end;
    if (lower.startsWith(insert, start) &&
        (whole == text.length || text[whole].trim().isEmpty)) {
      end = whole;
    } else if (insert.contains(lower.substring(start + 1, wordEnd))) {
      end = wordEnd;
    } else {
      end = start + word.length;
    }
    final next =
        '${text.substring(0, start)}${s.insert} ${text.substring(end).trimLeft()}';
    _ctrl.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + s.insert.length + 1),
    );
    setState(() {
      _suggestions = const [];
      _highlight = 0;
    });
    _focus.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final k = e.logicalKey;
    if (_suggestions.isNotEmpty) {
      if (k == LogicalKeyboardKey.arrowDown) {
        setState(() => _highlight = (_highlight + 1) % _suggestions.length);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.arrowUp) {
        setState(
          () => _highlight =
              (_highlight - 1 + _suggestions.length) % _suggestions.length,
        );
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.tab) {
        _accept(_suggestions[_highlight]);
        return KeyEventResult.handled;
      }
      if (k == LogicalKeyboardKey.escape) {
        setState(() {
          _suggestions = const [];
          _suggestClosed = true;
        });
        return KeyEventResult.handled;
      }
    }
    // QA-10: Backspace right after a recognised phrase unlinks it and keeps the words. (A phone's
    // keyboard sends it as an edit instead: [_reparse] catches that.)
    final keys = HardwareKeyboard.instance;
    if (k == LogicalKeyboardKey.backspace &&
        !keys.isControlPressed &&
        !keys.isAltPressed &&
        !keys.isMetaPressed) {
      final sel = _ctrl.selection;
      final hit = sel.isValid && sel.isCollapsed
          ? _phraseEndingAt(_parsed, sel.baseOffset)
          : null;
      if (hit != null) {
        _unlink(hit);
        _reparse();
        setState(() {});
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  /// QA-10: marks [phrase] as words; the # / @ suggestions for it close, so Enter adds the task.
  void _unlink(Span phrase) {
    _unlinked.add(phrase.text);
    setState(() {
      _suggestions = const [];
      _suggestClosed = true;
    });
  }

  /// QA-10: ✕ on the date chip: the date, and its time when that is written apart.
  void _unlinkDate() {
    for (final (kind, m) in _parsed?.matches ?? const <(ChipKind, Span)>[]) {
      if (kind == ChipKind.due) _unlink(m);
    }
    _reparse();
    setState(() {});
  }

  /// QA-10: the recognised phrase in [r] that ends at [offset].
  static Span? _phraseEndingAt(QuickAddResult? r, int offset) =>
      r?.spans.where((s) => s.end == offset).firstOrNull;

  /// QA-10: whether [next] is [prev] with one character deleted before the caret, at the end of a
  /// recognised phrase: that phrase, or null.
  Span? _backspacedInto(TextEditingValue next, String prev) {
    final sel = next.selection;
    if (next.text.length != prev.length - 1 ||
        !sel.isValid ||
        !sel.isCollapsed) {
      return null;
    }
    final i = sel.baseOffset;
    if (i < 0 || i >= prev.length) return null;
    if (next.text != prev.substring(0, i) + prev.substring(i + 1)) return null;
    // The Delete key and deleting a selection leave the same text: the caret was elsewhere.
    if (_lastSelection.isValid &&
        !(_lastSelection.isCollapsed && _lastSelection.baseOffset == i + 1)) {
      return null;
    }
    return _phraseEndingAt(_lastParsed, i + 1);
  }

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_reparse);
    _ctrl.addListener(_suggest);
    _focus.addListener(() => setState(() {}));
    // `autofocus` only takes focus when nothing else in the scope has it, and the screen's own
    // shortcuts usually do: a field opened from a row (QA-15) takes it outright, so typing goes
    // straight in and its compose bar shows.
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
    // A screen's own field (N-7); one opened from a row (QA-15) closes again, so it isn't.
    if (!widget.dense && widget.parentId == null && widget.onClose == null) {
      QuickAddField._screenFields.add(this);
    }
  }

  @override
  void dispose() {
    QuickAddField._screenFields.remove(this);
    _ctrl.dispose();
    _scroll.dispose();
    _focus.dispose();
    _notes.dispose();
    super.dispose();
  }

  bool _hadDraft = false;

  void _reparse() {
    final store = context.readStore;
    final text = _ctrl.text;
    final draft = text.trim().isNotEmpty;
    if (draft != _hadDraft) {
      _hadDraft = draft;
      widget.onDraftChanged?.call(draft);
      if (mounted) setState(() {}); // QA-12's send button
    }
    if (_restoring) return;
    // QA-10: a phone keyboard's Backspace into a recognised phrase unlinks it instead: the
    // character comes back and the phrase stays as words.
    final hit = _backspacedInto(_ctrl.value, _lastText);
    if (hit != null) {
      _unlink(hit);
      _restoring = true;
      _ctrl.value = TextEditingValue(
        text: _lastText,
        selection: TextSelection.collapsed(offset: hit.end),
      );
      _restoring = false;
      _reparse();
      setState(() {});
      return;
    }
    _unlinked.removeWhere((u) => !containsPhrase(text, u));
    final r = text.trim().isEmpty
        ? null
        : store.parse(text, unlinked: _unlinked, draft: _draft);
    final changed = text != _lastText;
    _lastText = text;
    _lastSelection = _ctrl.selection;
    _lastParsed = r;
    _ctrl.spans = r?.spans ?? [];
    _parsed = r;
    // QA-2: any edit can change what a chip says ("2 dec" to "27 dec"), not only how many there are.
    if (changed) setState(() {});
  }

  void _submit() {
    final store = context.readStore;
    _draft.notes = _notes.text;
    final label = widget.labelId;
    final withLabel =
        label != null && !_dropLabel && _draft.labelIds.add(label);
    final t = store.addFromQuickAdd(
      _ctrl.text,
      projectId: widget.projectId,
      sectionId: widget.sectionId,
      parentId: widget.parentId,
      defaultDue: widget.defaultDue,
      unlinked: _unlinked,
      draft: _draft.isEmpty ? null : _draft,
    );
    if (withLabel) _draft.labelIds.remove(label);
    if (t == null) return;
    _clear();
    _focus.requestFocus();
    // TO-3: where it went, with Open and Undo (a dialog or sheet says it from its opener).
    if (widget.onCreated == null) {
      addedToast(context, t);
    } else {
      widget.onCreated!(t);
    }
  }

  /// Empties the field, its chips and its notes.
  void _clear() {
    _unlinked.clear();
    setState(() {
      _draft
        ..dueSet = false
        ..dueAt = null
        ..priority = null
        ..projectSet = false
        ..projectId = null
        ..sectionId = null
        ..labelIds = {}
        ..recurrenceSet = false
        ..recurrence = null
        ..notes = '';
      _notes.clear();
      _notesOpen = false;
      _dropLabel = false;
    });
    _ctrl.clear();
  }

  /// QA-19: Esc closes quick add; with something typed or picked it first asks "Discard task?"
  /// (Cancel keeps it). The phone sheet asks through its own pop (QA-7).
  Future<void> _escape() async {
    final typed =
        _ctrl.text.trim().isNotEmpty ||
        _notes.text.trim().isNotEmpty ||
        !_draft.isEmpty;
    if (typed && !widget.sheet) {
      final discard = await confirm(
        context,
        title: tr('Discard task?'),
        message: tr('What you typed will be lost.'),
        action: tr('Discard'),
      );
      if (!discard || !mounted) return;
      _clear();
    }
    if (widget.onClose != null) {
      widget.onClose!();
    } else {
      _focus.unfocus();
    }
  }

  // QA-18: the whole field is one tap region, its text fields in its group, so pressing a chip, the
  // Notes chip or the Description field is not a tap outside: the title keeps focus until the click
  // lands, and the compose bar (and a dialog's size) doesn't change under the pointer.
  @override
  Widget build(BuildContext context) =>
      TapRegion(groupId: this, child: _build(context));

  Widget _build(BuildContext context) {
    final c = context.c;
    _ctrl.highlightText = c.accentText;
    final focused = _focus.hasFocus;
    final phone = isPhone(context);
    // QA-9: what the compose bar picked overrides the text, so the text's chip for it goes.
    final chips = [
      for (final ch in _parsed?.chips ?? const <ParsedChip>[])
        if (!switch (ch.kind) {
          ChipKind.due => _draft.dueSet,
          ChipKind.recurrence => _draft.recurrenceSet,
          ChipKind.project => _draft.projectSet,
          ChipKind.priority => _draft.priority != null,
          ChipKind.label => false,
        })
          ch,
    ];
    if (widget.sheet) return _sheetLayout(context, chips);
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _escape},
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: EdgeInsets.symmetric(
          horizontal: 12,
          vertical: widget.dense ? 2 : 6,
        ),
        decoration: BoxDecoration(
          color: c.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: focused ? c.accent : c.border,
            width: focused ? 1.5 : 1,
          ),
          boxShadow: focused
              ? [
                  BoxShadow(
                    color: c.accent.withValues(alpha: 0.12),
                    blurRadius: 0,
                    spreadRadius: 3,
                  ),
                ]
              : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.add, size: 20, color: focused ? c.accent : c.faint),
                const SizedBox(width: 10),
                Expanded(
                  child: _HighlightBehind(
                    controller: _ctrl,
                    scroll: _scroll,
                    color: c.accentSoft,
                    child: TextField(
                      groupId: this,
                      controller: _ctrl,
                      scrollController: _scroll,
                      focusNode: _focus,
                      autofocus: widget.autofocus,
                      onSubmitted: (_) => _submit(),
                      style: TextStyle(fontSize: 15, color: c.text),
                      decoration: InputDecoration(
                        hintText: widget.hint ?? tr('Add a task…'),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        contentPadding: const EdgeInsets.symmetric(
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                ),
                if (widget.onClose != null)
                  IconBtn(
                    icon: Icons.close,
                    size: 16,
                    tooltip: phone ? tr('Cancel') : tr('Cancel (Esc)'),
                    onTap: widget.onClose,
                  ),
                // QA-12: adds like Enter, for when the keyboard is down.
                if (!widget.dense)
                  Padding(
                    padding: const EdgeInsets.only(left: 6),
                    child: IconButton.filled(
                      key: const ValueKey('quick-add-send'),
                      tooltip: tr('Add task'),
                      onPressed: _hadDraft ? _submit : null,
                      icon: const Icon(Icons.arrow_upward, size: 18),
                      style: IconButton.styleFrom(
                        shape: const CircleBorder(), // the send button is round
                        backgroundColor: c.accent,
                        foregroundColor: Colors.white,
                        disabledBackgroundColor: c.accent.withValues(
                          alpha: 0.35,
                        ),
                        disabledForegroundColor: Colors.white,
                        fixedSize: const Size(32, 32),
                        minimumSize: const Size(32, 32),
                        padding: EdgeInsets.zero,
                      ),
                    ),
                  ),
              ],
            ),
            if (chips.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 30, bottom: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final ch in chips)
                      _ChipView(
                        ch,
                        onRemove:
                            ch.kind == ChipKind.due &&
                                _parsed?.dateMatch != null
                            ? _unlinkDate
                            : null,
                      ),
                  ],
                ),
              )
            else if (focused && _ctrl.text.isEmpty && !widget.sheet)
              Padding(
                padding: const EdgeInsets.only(left: 30, bottom: 8),
                child: Text(
                  tr(
                    'Try “Pay rent every month on 1st p1” or “Call mum fri 6pm #Home”',
                  ),
                  style: TextStyle(fontSize: 12.5, color: c.faint),
                ),
              ),
            if (_suggestions.isNotEmpty) _suggestionList(c),
            if (!widget.dense && (focused || !_draft.isEmpty || _notesOpen))
              _composeBar(context),
            if (_notesOpen)
              Padding(
                padding: const EdgeInsets.only(left: 30, bottom: 8),
                child: TextField(
                  groupId: this,
                  key: const ValueKey('compose-notes-field'),
                  controller: _notes,
                  minLines: 1,
                  maxLines: 4,
                  style: const TextStyle(fontSize: 13.5),
                  decoration: InputDecoration(
                    hintText: tr('Notes'),
                    isDense: true,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// QA-16: the phone compose sheet, as atlas-todo's `QuickAdd` with `isModal`.
  Widget _sheetLayout(BuildContext context, List<ParsedChip> chips) {
    final c = context.c;
    InputDecoration bare(String hint) => InputDecoration(
      hintText: hint,
      border: InputBorder.none,
      enabledBorder: InputBorder.none,
      focusedBorder: InputBorder.none,
      filled: false,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(vertical: 6),
    );
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): _escape},
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _HighlightBehind(
            controller: _ctrl,
            scroll: _scroll,
            color: c.accentSoft,
            child: TextField(
              groupId: this,
              controller: _ctrl,
              scrollController: _scroll,
              focusNode: _focus,
              autofocus: widget.autofocus,
              onSubmitted: (_) => _submit(),
              textInputAction: TextInputAction.done,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: c.text,
              ),
              decoration: bare(widget.hint ?? tr('Add a task…')),
            ),
          ),
          if (chips.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 4),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final ch in chips)
                    _ChipView(
                      ch,
                      onRemove:
                          ch.kind == ChipKind.due && _parsed?.dateMatch != null
                          ? _unlinkDate
                          : null,
                    ),
                ],
              ),
            ),
          if (_suggestions.isNotEmpty) _suggestionList(c),
          TextField(
            groupId: this,
            key: const ValueKey('compose-notes-field'),
            controller: _notes,
            minLines: 1,
            maxLines: 5,
            style: TextStyle(fontSize: 14, color: c.muted),
            decoration: bare(tr('Description…')),
          ),
          Divider(height: 17, color: c.border),
          Row(
            children: [
              Expanded(child: _composeBar(context)),
              const SizedBox(width: 8),
              IconButton.filled(
                key: const ValueKey('quick-add-send'),
                tooltip: tr('Add task'),
                onPressed: _hadDraft ? _submit : null,
                icon: const Icon(Icons.arrow_upward, size: 26),
                style: IconButton.styleFrom(
                  shape: const CircleBorder(), // the send button is round
                  backgroundColor: c.accent,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: c.hover,
                  disabledForegroundColor: c.faint,
                  fixedSize: const Size(48, 48),
                  minimumSize: const Size(48, 48),
                  padding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _suggestionList(AtlasColors c) => Container(
    key: ValueKey('qa-suggestions'),
    margin: EdgeInsets.only(left: widget.sheet ? 0 : 30, bottom: 8),
    decoration: BoxDecoration(
      color: c.raised,
      border: Border.all(color: c.border),
      borderRadius: BorderRadius.circular(10),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, s) in _suggestions.indexed)
          InkWell(
            onTap: () => _accept(s),
            child: Container(
              color: i == _highlight ? c.hover : null,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                children: [
                  Icon(
                    s.create
                        ? Icons.add
                        : (s.insert.startsWith('#')
                              ? Icons.tag
                              : Icons.label_outline),
                    size: 16,
                    color: s.color ?? c.muted,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(s.label, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  /// QA-9: pick or clear due, priority, project, labels and repeat; and add notes.
  Widget _composeBar(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final d = _draft;
    Widget btn(
      String key,
      IconData icon,
      String label,
      bool set,
      Future<void> Function() pick,
      VoidCallback clear,
    ) => Padding(
      padding: EdgeInsets.only(right: 6, bottom: 6),
      child: InputChip(
        key: ValueKey('compose-$key'),
        // SE-1b: a set option is a solid accent fill, with white on it.
        avatar: Icon(icon, size: 16, color: set ? Colors.white : c.muted),
        label: Text(
          label,
          style: TextStyle(fontSize: 12.5, color: set ? Colors.white : c.muted),
        ),
        selected: set,
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        onPressed: () async {
          await pick();
          if (mounted) {
            _reparse();
            setState(() {});
          }
        },
        onDeleted: set
            ? () {
                clear();
                _reparse();
                setState(() {});
              }
            : null,
        deleteButtonTooltipMessage: tr('Clear'),
      ),
    );
    final project = d.projectId == null ? null : store.project(d.projectId);
    // QA-17: where it was opened shows on the chips; what the text says still wins.
    final typed = _parsed?.chips ?? const <ParsedChip>[];
    final defaultDue = !d.dueSet && _parsed?.dueAt == null
        ? widget.defaultDue
        : null;
    final defaultProject =
        !d.projectSet &&
            widget.parentId == null &&
            !typed.any((ch) => ch.kind == ChipKind.project)
        ? store.project(widget.projectId)
        : null;
    final defaultSection = defaultProject == null
        ? null
        : store.section(widget.sectionId);
    final defaultLabel = _dropLabel || widget.labelId == null
        ? null
        : store.label(widget.labelId!);
    final labels = [
      ?defaultLabel,
      for (final id in d.labelIds)
        if (id != defaultLabel?.id) ?store.label(id),
    ];
    final phone = isPhone(context);
    final buttons = <Widget>[
      btn(
        'due',
        Icons.event_outlined,
        d.dueSet
            ? (d.dueAt == null ? tr('No date') : formatDue(d.dueAt!))
            : defaultDue != null
            ? formatDue(defaultDue)
            : tr('Date'),
        d.dueSet || defaultDue != null,
        () async {
          final r = await pickDue(context, d.dueAt ?? defaultDue);
          if (r != null) {
            d.dueSet = true;
            d.dueAt = r.dueAt;
          }
        },
        () {
          if (!d.dueSet && defaultDue != null) {
            // Drops the list's default: no date.
            d.dueSet = true;
            d.dueAt = null;
          } else {
            d.dueSet = false;
            d.dueAt = null;
          }
        },
      ),
      btn(
        'priority',
        Icons.outlined_flag,
        d.priority == null ? tr('Priority') : 'P${d.priority}',
        d.priority != null,
        () async {
          if (phone) {
            final p = await pickPrioritySheet(context, d.priority);
            if (p != null) d.priority = p;
            return;
          }
          final box = context.findRenderObject() as RenderBox?;
          final at = box == null ? Offset.zero : box.localToGlobal(Offset.zero);
          final p = await showAppMenu<int>(
            context: context,
            position: RelativeRect.fromLTRB(
              at.dx + 30,
              at.dy + 40,
              at.dx + 31,
              at.dy + 41,
            ),
            items: [
              for (final p in [1, 2, 3, 4])
                PopupMenuItem(
                  value: p,
                  child: Text(
                    p == 4 ? tr('No priority') : tr('Priority {{n}}', {'n': p}),
                  ),
                ),
            ],
          );
          if (p != null) d.priority = p;
        },
        () => d.priority = null,
      ),
      if (widget.parentId == null)
        btn(
          'project',
          Icons.folder_outlined,
          d.projectSet
              ? (project?.name ?? tr('Inbox'))
              : defaultProject != null
              ? [defaultProject.name, ?defaultSection?.name].join(' / ')
              : tr('Project'),
          d.projectSet || defaultProject != null,
          () async {
            final loc = await pickLocation(context, title: tr('Add to'));
            if (loc != null) {
              d.projectSet = true;
              d.projectId = loc.$1;
              d.sectionId = loc.$2;
            }
          },
          () {
            // Over the list's project, ✕ means Inbox.
            d.projectSet = !d.projectSet && defaultProject != null;
            d.projectId = null;
            d.sectionId = null;
          },
        ),
      btn(
        'labels',
        Icons.label_outline,
        labels.isEmpty ? tr('Labels') : labels.map((l) => l.name).join(', '),
        labels.isNotEmpty,
        () async {
          final chosen = await pickLabels(context, {
            ?defaultLabel?.id,
            ...d.labelIds,
          });
          if (chosen != null) {
            if (defaultLabel != null && !chosen.contains(defaultLabel.id)) {
              _dropLabel = true;
            }
            d.labelIds = chosen;
          }
        },
        () {
          d.labelIds = {};
          if (defaultLabel != null) _dropLabel = true;
        },
      ),
      btn(
        'repeat',
        Icons.repeat,
        d.recurrenceSet
            ? (d.recurrence == null
                  ? tr('No repeat')
                  : formatRule(d.recurrence!) ?? tr('Repeat'))
            : tr('Repeat'),
        d.recurrenceSet,
        () async {
          if (phone) {
            final r = await pickRepeatSheet(
              context,
              d.recurrenceSet ? d.recurrence : null,
            );
            if (r != null) {
              d.recurrenceSet = true;
              d.recurrence = r.rule;
            }
            return;
          }
          final box = context.findRenderObject() as RenderBox?;
          final at = box == null ? Offset.zero : box.localToGlobal(Offset.zero);
          final r = await showAppMenu<String>(
            context: context,
            position: RelativeRect.fromLTRB(
              at.dx + 30,
              at.dy + 40,
              at.dx + 31,
              at.dy + 41,
            ),
            items: [
              for (final (rule, label) in [
                ('', tr('Does not repeat')),
                ('FREQ=DAILY', tr('Daily')),
                ('FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR', tr('Weekdays')),
                ('FREQ=WEEKLY', tr('Weekly')),
                ('FREQ=MONTHLY', tr('Monthly')),
                ('FREQ=YEARLY', tr('Yearly')),
              ])
                PopupMenuItem(value: rule, child: Text(label)),
            ],
          );
          if (r != null) {
            d.recurrenceSet = true;
            d.recurrence = r.isEmpty ? null : r;
          }
        },
        () {
          d.recurrenceSet = false;
          d.recurrence = null;
        },
      ),
      if (!widget.sheet)
        btn(
          'notes',
          Icons.notes,
          tr('Notes'),
          _notesOpen || _notes.text.isNotEmpty,
          () async => _notesOpen = true,
          () {
            _notes.clear();
            _notesOpen = false;
          },
        ),
    ];
    // QA-11: one row that scrolls sideways on phones.
    return Padding(
      padding: EdgeInsets.only(left: phone ? 0 : 30, bottom: 2),
      child: phone
          // The end fades, so a chip cut off there shows the row scrolls.
          ? ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (rect) => const LinearGradient(
                colors: [Colors.white, Colors.white, Colors.transparent],
                stops: [0, 0.85, 1],
              ).createShader(rect),
              child: SingleChildScrollView(
                key: const ValueKey('compose-bar'),
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.only(right: 28),
                child: Row(children: buttons),
              ),
            )
          : Wrap(key: const ValueKey('compose-bar'), children: buttons),
    );
  }
}

class _ChipView extends StatelessWidget {
  const _ChipView(this.chip, {this.onRemove});
  final ParsedChip chip;

  /// QA-10: ✕ on the due chip unlinks the date phrase.
  final VoidCallback? onRemove;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (icon, color) = switch (chip.kind) {
      ChipKind.due => (Icons.calendar_today_outlined, c.success),
      ChipKind.recurrence => (Icons.repeat, c.accent),
      ChipKind.project => (Icons.tag, c.accent),
      ChipKind.label => (Icons.label_outline, c.accent),
      ChipKind.priority => (
        Icons.flag_outlined,
        priorityColors[int.tryParse(chip.label.substring(1))] ?? c.muted,
      ),
    };
    return Pill(
      color: color.withValues(alpha: 0.1),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 5),
          Text(
            chip.label,
            style: TextStyle(color: color, fontWeight: FontWeight.w500),
          ),
          if (onRemove != null)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: InkWell(
                key: const ValueKey('unlink-date'),
                // HV-1: a round hover for the small ✕.
                customBorder: const CircleBorder(),
                onTap: onRemove,
                child: Tooltip(
                  message: tr('Keep as text'),
                  child: Icon(Icons.close, size: 13, color: color),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// "+ Add task" that turns into a [QuickAddField] in place.
class InlineAddTask extends StatefulWidget {
  const InlineAddTask({
    super.key,
    this.projectId,
    this.sectionId,
    this.parentId,
    this.defaultDue,
    this.label,
  });
  final String? projectId;
  final String? sectionId;
  final String? parentId;
  final int? defaultDue;
  final String? label;
  @override
  State<InlineAddTask> createState() => _InlineAddTaskState();
}

class _InlineAddTaskState extends State<InlineAddTask> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    if (_open) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: QuickAddField(
          projectId: widget.projectId,
          sectionId: widget.sectionId,
          parentId: widget.parentId,
          defaultDue: widget.defaultDue,
          autofocus: true,
          // QA-15: a project, section or column gets the full field, as at the top of Today; a
          // subtask the compact one.
          dense: widget.parentId != null,
          onClose: () => setState(() => _open = false),
        ),
      );
    }
    return Hover(
      cursor: SystemMouseCursors.click,
      builder: (_, h) => GestureDetector(
        key: const ValueKey('inline-add'),
        behavior: HitTestBehavior.opaque, // the whole row, not just its words
        // QA-15: phones add through the compose sheet, with this place's defaults; wide screens
        // open the field in place.
        onTap: () => isPhone(context)
            ? showCompose(
                context,
                projectId: widget.projectId,
                sectionId: widget.sectionId,
                parentId: widget.parentId,
                defaultDue: widget.defaultDue,
              )
            : setState(() => _open = true),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
          child: Row(
            children: [
              Icon(Icons.add, size: 20, color: h ? c.accent : c.faint),
              const SizedBox(width: 12),
              Flexible(
                child: Text(
                  widget.label ?? tr('Add task'),
                  style: TextStyle(
                    color: h ? c.accentText : c.faint,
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

/// TO-3: "Added to Project / Section · Tomorrow", with Open (its detail) and Undo (removes it).
/// [context] must be inside the shell, where [Nav] is.
void addedToast(BuildContext context, Task t) {
  final store = context.readStore;
  final nav = Nav.maybeOf(context);
  final project = store.project(t.projectId);
  final section = store.section(t.sectionId);
  final where = project == null
      ? tr('Inbox')
      : section == null
      ? project.name
      : '${project.name} / ${section.name}';
  final when = t.dueAt == null
      ? ''
      : ' · ${formatDueRelative(t.dueAt!, store.now)}';
  toast(
    context,
    '${tr('Added to')} $where$when',
    secondary: nav == null ? null : tr('Open'),
    onSecondary: nav == null ? null : () => nav.openTask(store.task(t.id) ?? t),
    action: tr('Undo'),
    onAction: () {
      final now = store.task(t.id);
      if (now != null) store.purge(now);
    },
  );
}
