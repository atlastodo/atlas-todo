import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// The web uses the HTML form below for email and password.
const bool webLoginForm = true;

const _fieldHeight = 44.0, _gap = 12.0;

/// Email and password as one `<form>` of two `<input>`s (`autocomplete` username and current or new
/// password), mirrored into [email] and [password]; Enter submits.
Widget webLoginFields({
  required TextEditingController email,
  required TextEditingController password,
  required bool newPassword,
  required bool busy,
  required VoidCallback onSubmit,
  required String emailLabel,
  required String passwordLabel,
}) => _WebLoginFields(
  email: email,
  password: password,
  newPassword: newPassword,
  busy: busy,
  onSubmit: onSubmit,
  emailLabel: emailLabel,
  passwordLabel: passwordLabel,
);

class _WebLoginFields extends StatefulWidget {
  const _WebLoginFields({
    required this.email,
    required this.password,
    required this.newPassword,
    required this.busy,
    required this.onSubmit,
    required this.emailLabel,
    required this.passwordLabel,
  });
  final TextEditingController email, password;
  final bool newPassword, busy;
  final VoidCallback onSubmit;
  final String emailLabel, passwordLabel;

  @override
  State<_WebLoginFields> createState() => _WebLoginFieldsState();
}

class _WebLoginFieldsState extends State<_WebLoginFields> {
  JSObject? _emailEl, _passwordEl;

  @override
  void didUpdateWidget(_WebLoginFields old) {
    super.didUpdateWidget(old);
    for (final el in [_emailEl, _passwordEl]) {
      el?.setProperty('readOnly'.toJS, widget.busy.toJS);
    }
  }

  String _css(Color c) =>
      'rgba(${(c.r * 255).round()},${(c.g * 255).round()},${(c.b * 255).round()},${c.a})';

  JSObject _input(
    JSObject doc, {
    required String type,
    required String name,
    required String autocomplete,
    required String label,
    required TextEditingController ctrl,
  }) {
    final c = context.c;
    final el = doc.callMethod<JSObject>('createElement'.toJS, 'input'.toJS);
    el
      ..setProperty('type'.toJS, type.toJS)
      ..setProperty('name'.toJS, name.toJS)
      ..setProperty('id'.toJS, 'atlas-$name'.toJS)
      ..setProperty('autocomplete'.toJS, autocomplete.toJS)
      ..setProperty('placeholder'.toJS, label.toJS)
      ..setProperty('value'.toJS, ctrl.text.toJS);
    el.callMethod<JSAny?>('setAttribute'.toJS, 'aria-label'.toJS, label.toJS);
    el
        .getProperty<JSObject>('style'.toJS)
        .setProperty(
          'cssText'.toJS,
          'box-sizing:border-box;width:100%;height:${_fieldHeight}px;margin:0;padding:0 12px;'
                  'border:1px solid ${_css(c.border)};border-radius:4px;background:transparent;'
                  'color:${_css(c.text)};font:16px Inter,sans-serif;outline-color:${_css(c.accent)};'
              .toJS,
        );
    // A password manager fills by setting the value and sending input or change.
    void mirror(JSAny _) {
      ctrl.text = el.getProperty<JSString>('value'.toJS).toDart;
    }

    el.callMethod<JSAny?>('addEventListener'.toJS, 'input'.toJS, mirror.toJS);
    el.callMethod<JSAny?>('addEventListener'.toJS, 'change'.toJS, mirror.toJS);
    return el;
  }

  void _build(Object element) {
    final form = element as JSObject;
    final doc = globalContext.getProperty<JSObject>('document'.toJS);
    form
      ..setProperty('method'.toJS, 'post'.toJS)
      ..setProperty('action'.toJS, '#'.toJS)
      ..setProperty('autocomplete'.toJS, 'on'.toJS);
    form
        .getProperty<JSObject>('style'.toJS)
        .setProperty(
          'cssText'.toJS,
          'display:flex;flex-direction:column;gap:${_gap}px;margin:0;width:100%;height:100%;'
              .toJS,
        );
    _emailEl = _input(
      doc,
      type: 'email',
      name: 'email',
      autocomplete: 'username',
      label: widget.emailLabel,
      ctrl: widget.email,
    );
    _passwordEl = _input(
      doc,
      type: 'password',
      name: 'password',
      autocomplete: widget.newPassword ? 'new-password' : 'current-password',
      label: widget.passwordLabel,
      ctrl: widget.password,
    );
    final submit = doc.callMethod<JSObject>('createElement'.toJS, 'input'.toJS)
      ..setProperty('type'.toJS, 'submit'.toJS);
    submit
        .getProperty<JSObject>('style'.toJS)
        .setProperty(
          'cssText'.toJS,
          'position:absolute;width:1px;height:1px;opacity:0;pointer-events:none;'
              .toJS,
        );
    for (final el in [_emailEl!, _passwordEl!, submit]) {
      form.callMethod<JSAny?>('appendChild'.toJS, el);
    }
    form.callMethod<JSAny?>(
      'addEventListener'.toJS,
      'submit'.toJS,
      ((JSObject e) {
        e.callMethod<JSAny?>('preventDefault'.toJS);
        if (!widget.busy) widget.onSubmit();
      }).toJS,
    );
    // Typing here is not for the app's shortcuts (q, /, …).
    for (final type in ['keydown', 'keyup', 'keypress']) {
      form.callMethod<JSAny?>(
        'addEventListener'.toJS,
        type.toJS,
        ((JSObject e) {
          e.callMethod<JSAny?>('stopPropagation'.toJS);
        }).toJS,
      );
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _fieldHeight * 2 + _gap,
    child: HtmlElementView.fromTagName(
      // Rebuilt when the theme changes, so the inputs take its colours.
      key: ValueKey(
        'web-login-${Theme.of(context).brightness}-${widget.newPassword}',
      ),
      tagName: 'form',
      onElementCreated: _build,
    ),
  );
}
