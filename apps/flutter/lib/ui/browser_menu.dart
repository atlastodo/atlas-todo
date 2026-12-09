// N-19: on the web a right-click opens Atlas's own menus only; the browser's menu is kept for text
// fields, where paste and spellcheck live.

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Turns the browser's context menu off, and on only while a text field has focus. Does nothing
/// unless [web].
void browserMenuOnlyInTextFields({required bool web}) {
  if (!web) return;
  bool? on;
  void sync() {
    final ctx = FocusManager.instance.primaryFocus?.context;
    final inText =
        ctx != null &&
        (ctx.widget is EditableText ||
            ctx.findAncestorWidgetOfExactType<EditableText>() != null);
    if (inText == on) return;
    on = inText;
    SystemChannels.contextMenu.invokeMethod<void>(
      inText ? 'enableContextMenu' : 'disableContextMenu',
    );
  }

  FocusManager.instance.addListener(sync);
  sync();
}
