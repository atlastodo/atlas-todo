// Atlas Todo on the sync client (package:atlas_client): the app's definition, which the field
// policy's scope engine reads, and the AppStore as the engine's [SyncHost].

import 'dart:convert';

import 'package:atlas_client/engine.dart';
import 'package:atlas_client/policy.dart';

import '../data/models.dart' show ProjectMember;
import '../data/store.dart';
import 'mapping.dart' as mapping;
import 'mapping.dart';

/// Atlas Todo's definition: the repository's app-definition.json, which the Rust CLI embeds
/// (test/app_definition_test.dart checks the two agree).
const todoDefinition = AppDefinition('todo', {
  'project': KindDefinition(self: true),
  'task': KindDefinition(links: [ScopeLink('project_id')]),
  'section': KindDefinition(links: [ScopeLink('project_id')]),
  'label': KindDefinition(),
  // SH-8b: any member, a commenter included, adds comments of their own.
  'comment': KindDefinition(
    links: [ScopeLink('task_id', 'task')],
    actorField: 'author_id',
    contribute: true,
  ),
  'preference': KindDefinition(),
  'saved_filter': KindDefinition(),
  'reminder': KindDefinition(),
  'activity': KindDefinition(
    links: [ScopeLink('task_id', 'task'), ScopeLink('project_id')],
    actorField: 'actor_id',
  ),
  'focus_session': KindDefinition(),
  'habit': KindDefinition(),
  'habit_checkin': KindDefinition(),
  'attachment': KindDefinition(links: [ScopeLink('task_id', 'task')]),
});

/// Registers [todoDefinition] with the field policy (once, before any sync or codec use).
void registerTodoApp() => registerApp(todoDefinition);

/// The AppStore as the sync engine sees it (spec/sync.md SY-M-*, SY-S-5).
class TodoSyncHost implements SyncHost {
  TodoSyncHost(this.store, {this.live});
  final AppStore store;

  /// SY-A-4: whether the session this syncs for goes on. Once it ended, a round still under way
  /// may not touch the data: the throw ends it.
  final bool Function()? live;

  void _checkLive() {
    if (live?.call() == false) throw StateError('the session has ended');
  }

  @override
  Map<String, MappedEntity> entities() {
    _checkLive();
    return entitiesOfData(store.syncJson());
  }

  @override
  Map<String, Object?> createDefaults(String kind) =>
      mapping.createDefaults(kind);

  @override
  bool isMappable(String kind, Map<String, Object?> fields) =>
      mapping.isMappable(kind, fields);

  @override
  Map<String, MappedEntity> rebuild(
    List<MapEntry<String, MappedEntity>> merged,
  ) {
    _checkLive();
    final data = dataOfEntities(merged);
    final mine = entities();
    final theirs = entitiesOfData(data);
    bool same() {
      if (mine.length != theirs.length) return false;
      for (final e in theirs.entries) {
        final m = mine[e.key];
        if (m == null || m.kind != e.value.kind) return false;
        final keys = {...m.fields.keys, ...e.value.fields.keys};
        for (final k in keys) {
          if (!jsonEqual(m.fields[k], e.value.fields[k])) return false;
        }
      }
      return true;
    }

    final members = jsonEncode([
      for (final m in (data['members'] as List))
        ProjectMember.fromJson((m as Map).cast<String, dynamic>()).toJson(),
    ]);
    if (!same() ||
        members != jsonEncode([for (final m in store.members) m.toJson()])) {
      store.applySynced(data);
    }
    // SY-S-5b: the baseline is what the app now holds, defaults it filled in for fields not yet
    // received included, so the next diff never takes those for this device's own edits.
    final held = entities();
    return {for (final e in theirs.entries) e.key: held[e.key] ?? e.value};
  }

  @override
  Object? dataOf(Iterable<MapEntry<String, MappedEntity>> merged) =>
      dataOfEntities(merged);
}
