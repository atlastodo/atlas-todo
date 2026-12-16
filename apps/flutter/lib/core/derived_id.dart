// Ids derived from what they stand for, so devices that create the same thing independently create
// the same entity.

import 'package:atlas_client/crypto/bytes.dart';
import 'package:atlas_client/crypto/hash.dart';

/// A version 8 uuid derived from [namespace] and [key] (todo-core's `derivedUuidV2`).
String derivedUuid(String namespace, String key) {
  final b = sha256(utf8Bytes('$namespace\u0000$key')).sublist(0, 16);
  b[6] = (b[6] & 0x0f) | 0x80;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = bytesToHex(b);
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// T-R-4: the id of the occurrence that completing [taskId] makes (the CLI's too:
/// `test-vectors/next_occurrence_vectors.json`).
String nextOccurrenceId(String taskId) =>
    derivedUuid('next_occurrence', taskId);

/// T-R-4: the id of [nextId]'s copy of a reminder.
String nextReminderId(String nextId, String reminderId) =>
    derivedUuid('next_reminder', '$nextId\u0000$reminderId');

/// RE-1: the id of the series that "Just this task" on [taskId] continues. Not
/// [nextOccurrenceId]: the one-off may be given a rule again and make its own next occurrence.
String seriesForkId(String taskId) => derivedUuid('series_fork', taskId);
