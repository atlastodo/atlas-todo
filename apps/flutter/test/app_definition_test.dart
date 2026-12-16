// The app definition the Flutter app registers equals the repository's app-definition.json, which
// the atlas-todo CLI (crates/atlas-todo-rules) embeds: both clients scope and seal alike.
import 'dart:convert';
import 'dart:io';

import 'package:atlas/sync/todo_sync.dart';
import 'package:atlas_client/policy.dart' show ScopeLink;
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('todoDefinition matches app-definition.json', () {
    final json = jsonDecode(
      File('../../app-definition.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    expect(todoDefinition.app, json['app']);
    final kinds = json['kinds'] as Map<String, dynamic>;
    expect(todoDefinition.kinds.keys.toSet(), kinds.keys.toSet());
    for (final MapEntry(key: name, value: kind as Map<String, dynamic>)
        in kinds.entries) {
      final def = todoDefinition.kinds[name]!;
      final scope = kind['scope'];
      expect(def.self, scope == 'self', reason: '$name scope');
      final links = scope is List
          ? [
              for (final l in scope.cast<Map<String, dynamic>>())
                (l['field'], l['kind']),
            ]
          : [];
      expect(
        [for (final l in def.links ?? const <ScopeLink>[]) (l.field, l.kind)],
        links,
        reason: '$name links',
      );
      expect(def.actorField, kind['actor_field'], reason: '$name actor field');
      expect(
        def.contribute,
        kind['access'] == 'contribute',
        reason: '$name access (SH-8b)',
      );
    }
  });
}
