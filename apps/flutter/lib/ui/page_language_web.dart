import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Sets the web page's `lang` to [lang], one of the app's languages.
void setPageLanguage(String lang) {
  final tag = lang == 'pt' ? 'pt-BR' : lang;
  globalContext
      .getProperty<JSObject>('document'.toJS)
      .getProperty<JSObject>('documentElement'.toJS)
      .setProperty('lang'.toJS, tag.toJS);
}
