import {
  DEFAULT_DUE_HOUR,
  DEFAULT_DUE_MINUTE,
  type Priority,
  type Task,
} from "@atlastodo/todo-core";

/** The four priority levels, highest first; P4 is "None" (no flag). */
export const PRIORITIES: Priority[] = [1, 2, 3, 4];

/** Priority to flag colour. */
export const PRIORITY_COLOR: Record<number, string> = {
  1: "text-red-500",
  2: "text-orange-500",
  3: "text-blue-500",
};

/** The title/notes the user has typed and not yet written; an absent field was not touched. */
export interface TextDraft {
  title?: string;
  notes?: string;
}

/**
 * Apply a picked calendar date to a due instant, keeping its time of day (a task with no due date
 * starts at the beginning of the day). Pure and exported for tests.
 */
export function mergeDueDate(existingDueAt: number | null, picked: Date): number {
  const next = existingDueAt != null ? new Date(existingDueAt) : new Date(picked);
  next.setFullYear(picked.getFullYear(), picked.getMonth(), picked.getDate());
  if (existingDueAt == null) next.setHours(DEFAULT_DUE_HOUR, DEFAULT_DUE_MINUTE, 0, 0);
  return next.getTime();
}

/**
 * What a picker callback should write, or `null` for "leave the task alone". A dismissal arrives
 * through the same callback as a pick, distinguished only by `event.type`; without this guard,
 * backing out would set a due date. Pure and exported for tests.
 */
export function pickedDueDate(
  existingDueAt: number | null,
  eventType: string,
  picked: Date | undefined,
): number | null {
  if (eventType !== "set" || picked === undefined) return null;
  return mergeDueDate(existingDueAt, picked);
}

/** Apply a picked time of day to a due instant, keeping its date (today if none). */
function mergeDueTime(existingDueAt: number | null, picked: Date): number {
  const next = existingDueAt != null ? new Date(existingDueAt) : new Date();
  next.setHours(picked.getHours(), picked.getMinutes(), 0, 0);
  return next.getTime();
}

/** What a time picker callback should write, or `null` for "leave the task alone". */
export function pickedDueTime(
  existingDueAt: number | null,
  eventType: string,
  picked: Date | undefined,
): number | null {
  if (eventType !== "set" || picked === undefined) return null;
  return mergeDueTime(existingDueAt, picked);
}

export function formatTimeOnly(ms: number): string {
  try {
    return new Intl.DateTimeFormat(undefined, {
      hour: "numeric",
      minute: "2-digit",
    }).format(new Date(ms));
  } catch {
    const d = new Date(ms);
    return `${String(d.getHours()).padStart(2, "0")}:${String(d.getMinutes()).padStart(2, "0")}`;
  }
}

/** The write a draft makes against `task`: its edited fields that differ from the current values. */
export function draftPatch(task: Task, draft: TextDraft): Partial<Task> {
  const patch: Partial<Task> = {};
  const title = draft.title?.trim();
  if (title && title !== task.title) patch.title = title;
  if (draft.notes !== undefined && draft.notes !== task.notes) patch.notes = draft.notes;
  return patch;
}

export function defaultFormatDue(ms: number): string {
  return new Date(ms).toLocaleDateString(undefined, {
    year: "numeric",
    month: "short",
    day: "numeric",
  });
}
