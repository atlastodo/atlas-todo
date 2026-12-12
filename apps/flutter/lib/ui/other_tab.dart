// N-25: a web tab that opens while another tab runs the app waits here, until "Use here" moves
// the app to it.

import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import '../core/strings.dart';
import 'page_language.dart';
import 'tabs.dart';
import 'theme.dart';

/// Shows "open in another tab" until this tab takes the app over.
Future<void> waitForThisTab() async {
  final lang = PlatformDispatcher.instance.locale.languageCode;
  await Strings.load(lang, rootBundle.loadString);
  setPageLanguage(Strings.language);
  final done = Completer<void>();
  runApp(
    OtherTabScreen(
      onUseHere: () async {
        await takeOverTab();
        if (!done.isCompleted) done.complete();
      },
    ),
  );
  await done.future;
}

class OtherTabScreen extends StatefulWidget {
  const OtherTabScreen({super.key, required this.onUseHere});
  final Future<void> Function() onUseHere;
  @override
  State<OtherTabScreen> createState() => _OtherTabScreenState();
}

class _OtherTabScreenState extends State<OtherTabScreen> {
  bool _moving = false;

  @override
  Widget build(BuildContext context) {
    final accent = accents.keys.first;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Atlas Todo',
      theme: buildTheme(accent, false),
      darkTheme: buildTheme(accent, true),
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.tab_outlined, size: 40),
                    const SizedBox(height: 16),
                    Text(
                      tr('Atlas Todo is open in another tab'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr(
                        'It runs in one tab at a time, so your changes never overwrite each other. Use it here, and the other tab steps aside.',
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      key: const ValueKey('use-here'),
                      onPressed: _moving
                          ? null
                          : () {
                              setState(() => _moving = true);
                              widget.onUseHere();
                            },
                      child: Text(tr('Use here')),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
