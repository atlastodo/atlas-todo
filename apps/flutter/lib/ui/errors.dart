// N-24: what the app does with an error it did not expect: it is logged, and the user sees a
// short translated message instead of a red box, a grey void or a raw exception.

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../core/strings.dart';

/// Routes uncaught errors to the log and draws a failed widget as a quiet message.
void installErrorHandlers() {
  PlatformDispatcher.instance.onError = (e, st) {
    debugPrint('uncaught error: $e\n$st');
    return true;
  };
  ErrorWidget.builder = (d) => FailedPart(details: d);
}

/// In place of a widget that failed to build: an icon and "Something went wrong" (in a debug
/// build, the error under it).
class FailedPart extends StatelessWidget {
  const FailedPart({super.key, required this.details});
  final FlutterErrorDetails details;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Directionality(
      textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      child: Material(
        type: MaterialType.transparency,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.error_outline, color: color),
                const SizedBox(height: 6),
                Text(
                  tr('Something went wrong'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: color),
                ),
                if (kDebugMode)
                  Text(
                    details.exceptionAsString(),
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: color, fontSize: 11),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The whole app, when starting it failed: the message and the error, to copy into a report.
class StartupFailure extends StatelessWidget {
  const StartupFailure({super.key, required this.error});
  final Object error;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 40),
                const SizedBox(height: 12),
                Text(
                  tr('Something went wrong'),
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 12),
                SelectableText(
                  '$error',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
