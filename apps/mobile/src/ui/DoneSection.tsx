import { type Section, type Task } from "@atlastodo/todo-core";
import { useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { Platform, Pressable, Text, View } from "react-native";
import { useTranslation } from "react-i18next";
import { ChevronDown, ChevronRight } from "./icons";

const isWeb = Platform.OS === "web";

/** The collapsible "Done" footer of a project list: completed tasks, grouped by their section. */
export function DoneSection({
  tasks,
  sections,
  renderTask,
}: {
  tasks: Task[];
  sections: Section[];
  renderTask: (task: Task) => ReactNode;
}) {
  const { t } = useTranslation();
  const [collapsed, setCollapsed] = useState(true);
  // A ref, so a footer mounting with tasks already present stays collapsed.
  const hadTasks = useRef(tasks.length > 0);
  useEffect(() => {
    if (!hadTasks.current && tasks.length > 0) setCollapsed(false);
    hadTasks.current = tasks.length > 0;
  }, [tasks.length]);

  const label = `${t("board.done")} (${tasks.length})`;

  // Anything whose section is gone falls into the fallback bucket so it can't vanish from the footer.
  const groups = useMemo(() => {
    if (sections.length === 0) return [{ section: null as Section | null, tasks }];
    const bySection = new Map<string, Task[]>();
    const homeless: Task[] = [];
    for (const task of tasks) {
      const section = task.section_id != null && sections.find((s) => s.id === task.section_id);
      if (section) {
        const list = bySection.get(section.id) ?? [];
        list.push(task);
        bySection.set(section.id, list);
      } else homeless.push(task);
    }
    const out: { section: Section | null; tasks: Task[] }[] = sections
      .filter((s) => bySection.has(s.id))
      .map((s) => ({ section: s as Section, tasks: bySection.get(s.id)! }));
    if (homeless.length > 0) out.push({ section: null, tasks: homeless });
    return out;
  }, [tasks, sections]);

  return (
    <View>
      <Pressable
        accessibilityRole="button"
        accessibilityState={{ expanded: !collapsed }}
        accessibilityLabel={label}
        onPress={() => setCollapsed((c) => !c)}
        className="flex-row items-center gap-1 px-3 pb-1 pt-4"
      >
        {collapsed ? (
          <ChevronRight size={16} className="text-neutral-500" />
        ) : (
          <ChevronDown size={16} className="text-neutral-500" />
        )}
        <Text
          className={
            "font-medium uppercase text-neutral-500 " +
            (isWeb ? "text-xs" : "text-sm font-semibold")
          }
        >
          {label}
        </Text>
      </Pressable>
      {/* An empty footer always shows its hint, even collapsed: it is the toggle's feedback. */}
      {tasks.length === 0 ? (
        <Text className="px-3 py-1 text-xs text-neutral-500">{t("board.noCompleted")}</Text>
      ) : (
        collapsed ||
        groups.map(({ section, tasks: groupTasks }) => (
          <View key={section?.id ?? "none"}>
            {section !== null && (
              <Text className="px-3 pb-1 pt-2 font-medium text-xs uppercase text-neutral-500">
                {section.name}
              </Text>
            )}
            {groupTasks.map((task) => (
              <View key={task.id}>{renderTask(task)}</View>
            ))}
          </View>
        ))
      )}
    </View>
  );
}
