// N-24: unexpected errors are shown as a short translated message, never raw.

import 'dart:ui' show PlatformDispatcher;

import 'package:atlas/ui/errors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _Broken extends StatelessWidget {
  const _Broken();
  @override
  Widget build(BuildContext context) => throw StateError('boom');
}

void main() {
  testWidgets(
    'N-24: a part that fails to draw says "Something went wrong" in its place',
    (tester) async {
      final builder = ErrorWidget.builder;
      final onError = PlatformDispatcher.instance.onError;
      addTearDown(() {
        ErrorWidget.builder = builder;
        PlatformDispatcher.instance.onError = onError;
      });
      installErrorHandlers();
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                Text('Still here'),
                Expanded(child: _Broken()),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isStateError);
      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Still here'), findsOneWidget);
    },
  );
}
