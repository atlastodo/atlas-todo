// Tactile feedback, after atlas-todo's lib/haptics.ts: one semantic API (what the touch means)
// behind the Haptics setting (ST-H-1). Every call is fire-and-forget; desktop platforms ignore them.

import 'package:flutter/services.dart';

abstract final class Haptics {
  /// Follows the `haptics_enabled` preference.
  static bool enabled = true;

  static void _run(Future<void> Function() fire) {
    if (!enabled) return;
    fire().catchError((_) {});
  }

  /// A light tick for a discrete change: a tab, an option, a threshold crossed.
  static void selection() => _run(HapticFeedback.selectionClick);

  /// A physical bump: `medium` for a lift or a menu opening, `light` for a minor commit.
  static void impact({bool light = false}) =>
      _run(light ? HapticFeedback.lightImpact : HapticFeedback.mediumImpact);

  /// Done: completing a task, checking in a habit.
  static void success() => _run(HapticFeedback.mediumImpact);

  /// Careful: a destructive confirm.
  static void warning() => _run(HapticFeedback.heavyImpact);
}
