// The phone's add button, after atlas-todo's FloatingAddButton.tsx: tap adds a task; with habits on,
// a press-and-hold slides a Habits button up out of it (H-13). Slide onto it and let go to open the
// habits; let go elsewhere and it stays out to be tapped; a tap on + or anywhere else puts it away.
// Until the hold has been used once, a tip above the button says so.

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/semantics.dart';

import '../../core/haptics.dart';
import '../../data/store.dart';
import '../screens/habits.dart';
import '../theme.dart';
import '../../core/strings.dart';

const _addSize = 60.0;
const _habitsSize = 52.0;
const _gap = 12.0;

/// Centre to centre, how far the finger travels up from + to the Habits button.
const _rise = _habitsSize / 2 + _gap + _addSize / 2;

class HabitsFab extends StatefulWidget {
  const HabitsFab({super.key, required this.onAdd});
  final VoidCallback onAdd;
  @override
  State<HabitsFab> createState() => _HabitsFabState();
}

class _HabitsFabState extends State<HabitsFab> {
  bool _out = false;
  bool _over = false;

  void _putAway() => setState(() {
    _out = false;
    _over = false;
  });

  void _openHabits() {
    _putAway();
    showHabitsDialog(context);
  }

  void _used(AppStore store) {
    if (!store.prefs.habitsHoldTipSeen) {
      store.setPrefs((p) => p.habitsHoldTipSeen = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = context.c;
    final holdable = store.prefs.habitsEnabled;
    final tip =
        holdable && !store.prefs.habitsHoldTipSeen && store.habits.isNotEmpty;

    final add = Material(
      color: c.accent,
      shape: const CircleBorder(),
      elevation: 6,
      child: SizedBox(
        width: _addSize,
        height: _addSize,
        child: Icon(
          _out ? Icons.close : Icons.add,
          size: 30,
          color: Colors.white,
        ),
      ),
    );

    final addButton = Semantics(
      button: true,
      label: tr('Add a task'),
      customSemanticsActions: holdable
          ? {CustomSemanticsAction(label: tr('Open habits')): _openHabits}
          : null,
      child: RawGestureDetector(
        key: const ValueKey('fab-add'),
        gestures: {
          TapGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                TapGestureRecognizer.new,
                (r) => r.onTap = () => _out ? _putAway() : widget.onAdd(),
              ),
          if (holdable)
            LongPressGestureRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  LongPressGestureRecognizer
                >(
                  () => LongPressGestureRecognizer(
                    duration: const Duration(milliseconds: 300),
                  ),
                  (r) => r
                    ..onLongPressStart = (_) {
                      Haptics.impact(light: true);
                      _used(store);
                      setState(() => _out = true);
                    }
                    ..onLongPressMoveUpdate = (d) {
                      final over =
                          d.offsetFromOrigin.dy < -(_rise - _habitsSize / 2) &&
                          d.offsetFromOrigin.dx.abs() < _habitsSize;
                      if (over != _over) {
                        if (over) Haptics.selection();
                        setState(() => _over = over);
                      }
                    }
                    ..onLongPressEnd = (_) {
                      if (_over) {
                        Haptics.impact();
                        _openHabits();
                      }
                    },
                ),
        },
        child: add,
      ),
    );

    final habitsButton = AnimatedSlide(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOutCubic,
      offset: _out ? Offset.zero : const Offset(0, 1.2),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 180),
        opacity: _out ? 1 : 0,
        child: IgnorePointer(
          ignoring: !_out,
          child: Tooltip(
            message: tr('Habits'),
            child: Material(
              key: const ValueKey('fab-habits'),
              color: _over ? c.accent : c.surface,
              shape: const CircleBorder(),
              elevation: 4,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _openHabits,
                child: SizedBox(
                  width: _habitsSize,
                  height: _habitsSize,
                  child: Icon(
                    Icons.local_fire_department,
                    color: _over ? Colors.white : c.accent,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    return TapRegion(
      onTapOutside: _out ? (_) => _putAway() : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // H-13: the tip sits just above +, in the hidden Habits button's place, not above it.
          if (tip && !_out)
            Padding(
              padding: const EdgeInsets.only(bottom: _gap),
              child: Semantics(
                button: true,
                hint: tr('Hides this tip for good'),
                child: GestureDetector(
                  onTap: () => _used(store),
                  child: Container(
                    key: const ValueKey('fab-tip'),
                    constraints: const BoxConstraints(maxWidth: 220),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: c.text,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      tr('Tip: press and hold + to open your habits.'),
                      style: TextStyle(color: c.bg, fontSize: 13),
                    ),
                  ),
                ),
              ),
            )
          else if (holdable)
            Padding(
              padding: EdgeInsets.only(
                bottom: _gap,
                right: (_addSize - _habitsSize) / 2,
              ),
              child: habitsButton,
            ),
          addButton,
        ],
      ),
    );
  }
}
