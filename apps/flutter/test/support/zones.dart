// IANA zones for tests, so ported cases that name a zone run the same on any machine.

import 'package:atlas/core/zoned_time.dart';
import 'package:atlas/data/models.dart';
import 'package:atlas/core/iana_zone.dart';

export 'package:atlas/core/iana_zone.dart' show IanaZone;

TimeZoneRules zone(String name) => zoneByName(name);

const testNow = 1700000000000;

/// A task with everything defaulted, like the original tests' `task()` helper.
Task task(
  String id, {
  String? projectId,
  String? sectionId,
  String? parentId,
  int priority = 4,
  int? dueAt,
  bool isCompleted = false,
  int? completedAt,
  int? estimateMin,
  double sortOrder = 0,
  int createdAt = testNow,
  String title = '',
}) => Task(
  id: id,
  title: title.isEmpty ? id : title,
  projectId: projectId,
  sectionId: sectionId,
  parentId: parentId,
  priority: priority,
  dueAt: dueAt,
  isCompleted: isCompleted,
  completedAt: completedAt,
  estimateMin: estimateMin,
  sortOrder: sortOrder,
  createdAt: createdAt,
  updatedAt: createdAt,
);
