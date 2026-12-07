import { type Task } from "@atlastodo/todo-core";
import { useRef, type ReactNode } from "react";
import { Text, View, type ViewInstance } from "react-native";
import { useDropTarget } from "../hooks/useCardDnd";

/**
 * A group header that, while `active`, is a drop target for a dragged row (web; `useDropTarget` is
 * a no-op on native) and is tinted as part of the target group. An `empty` group (Today's stand-in
 * when everything is overdue) adds a drop strip with `hint` under the title. A component because
 * `renderSectionHeader` cannot hold the hook.
 */
export function SectionHeaderDropZone({
  active,
  empty,
  hint,
  onDrop,
  children,
}: {
  active: boolean;
  empty: boolean;
  hint: string;
  onDrop: (draggedId: string) => void;
  children: ReactNode;
}) {
  const ref = useRef<ViewInstance>(null);
  const over = useDropTarget(ref, (draggedId) => {
    if (active) onDrop(draggedId);
  });
  // Always mounted: the drop listener binds to this node once, so it must not come and go with `active`.
  const tint = active ? (over ? "bg-accent-500/20" : "bg-accent-500/10") : "";
  return (
    <View ref={ref} className={tint}>
      {children}
      {active && empty && (
        <View className="mx-4 mb-2 items-center rounded border-2 border-dashed border-accent-500 py-3">
          <Text className="text-sm text-accent-600 dark:text-accent-400">{hint}</Text>
        </View>
      )}
    </View>
  );
}

/** Distinct tasks in first-seen order; `label` grouping renders one task under each label. */
export const uniqueTasks = (rows: Task[]): Task[] => {
  const seen = new Set<string>();
  return rows.filter((task) => {
    if (seen.has(task.id)) return false;
    seen.add(task.id);
    return true;
  });
};
