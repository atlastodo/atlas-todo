import { type Section, type Task } from "@atlastodo/todo-core";
import { useEffect, useMemo, useState } from "react";
import { Pressable, ScrollView, Text, TextInput, View, useWindowDimensions } from "react-native";
import { useTranslation } from "react-i18next";
import {
  columnCards,
  columnRoots,
  flattenTree,
  columnMoveManyWrites,
  columnMoveWrites,
  openTasks,
  rankBetween,
  type BoardMoveWrite,
} from "@atlastodo/todo-core";

import { useSections } from "../hooks/useSections";
import { useTaskListView } from "../hooks/useTaskListView";
import { useProjects } from "../hooks/useProjects";
import { useLabels } from "../hooks/useLabels";
import { useAllSections } from "../hooks/useAllSections";
import { usePreferences } from "../hooks/usePreferences";
import { type MenuPos } from "../hooks/useContextMenu";
import { useToast } from "../data/ToastProvider";
import { haptics } from "../lib/haptics";
import { KEEP_FOCUS_SUBMIT } from "../lib/submitBehavior";
import { useCancelOnEscape } from "../hooks/useCancelOnEscape";
import { useTaskClipboard } from "../hooks/useTaskClipboard";
import { useCursorList } from "../data/CursorProvider";
import { ContextMenu, type ContextMenuItem } from "../ui/ContextMenu";
import { TaskContextMenu, type TaskContextMenuBulk } from "../ui/TaskContextMenu";
import { SelectionToolbar } from "../ui/SelectionToolbar";
import { BulkLabelSheet } from "../ui/BulkLabelSheet";
import { useSelection } from "../data/SelectionProvider";
import { useSelectionSource } from "../hooks/useSelectionSource";
import { useOutsidePressExit } from "../hooks/useOutsidePressExit";
import { MoveToPicker } from "../ui/MoveToPicker";
import { QuickRescheduleSheet } from "../ui/QuickRescheduleSheet";
import {
  Archive,
  ChevronLeft,
  ChevronRight,
  CopyPlus,
  FolderInput,
  Pencil,
  Plus,
  Trash2,
  X,
} from "../ui/icons";
import { displayTitle } from "../lib/taskTitle";
import { BoardColumn, DoneColumn, GhostCard, type Column } from "./BoardColumn";

/**
 * A project's board: columns are its sections (plus a "No section" column), cards are the
 * project's open tasks. Cross-column and within-column drag-and-drop with undo toasts on section
 * moves, and a QuickAdd in each column footer.
 */

export interface BoardScreenProps {
  projectId: string;
  onOpenTask?: (task: Task) => void;
}

export function BoardScreen({ projectId, onOpenTask }: BoardScreenProps) {
  const { t } = useTranslation();
  const { width } = useWindowDimensions();
  const view = useTaskListView(`board:${projectId}`);
  const {
    sections,
    createSection,
    renameSection,
    duplicateSection,
    removeSection,
    archiveSection,
    moveSectionToProject,
    reorderSection,
    reorderSectionTo,
  } = useSections(projectId);
  const { projects, createProject } = useProjects();
  const { labels, createLabel, byId: labelById } = useLabels();
  const allSections = useAllSections();
  const { showDoneFor } = usePreferences();
  const { copyTasks } = useTaskClipboard();
  const toast = useToast();
  const showDone = showDoneFor(projectId);

  // Cards being tap-moved to another column: one from its menu, or a whole selection.
  const [moving, setMoving] = useState<Task[] | null>(null);
  const [movingTasks, setMovingTasks] = useState<string[] | null>(null);
  const [labeling, setLabeling] = useState<string[] | null>(null);
  const selection = useSelection();
  const [newSection, setNewSection] = useState("");
  const [sectionMenu, setSectionMenu] = useState<{ sectionId: string; pos: MenuPos } | null>(null);
  const [taskMenu, setTaskMenu] = useState<{ task: Task; pos: MenuPos } | null>(null);
  const [editingSectionId, setEditingSectionId] = useState<string | null>(null);
  const [movingSection, setMovingSection] = useState<string | null>(null);
  const [draggingColId, setDraggingColId] = useState<string | null>(null);
  const [draggingCard, setDraggingCard] = useState<Task | null>(null);
  const [rescheduling, setRescheduling] = useState<Task | null>(null);

  const duplicateSectionWithUndo = (id: string) => {
    const { undo } = duplicateSection(id);
    toast.show(t("toast.sectionDuplicated"), { label: t("common.undo"), run: undo });
  };
  const deleteSectionWithUndo = (id: string) => {
    const undo = removeSection(id);
    toast.show(t("toast.sectionDeleted"), { label: t("common.undo"), run: undo });
  };
  const archiveSectionWithUndo = (id: string) => {
    const undo = archiveSection(id);
    toast.show(t("toast.sectionArchived"), { label: t("common.undo"), run: undo });
  };
  const moveSectionWithUndo = (id: string, targetProjectId: string) => {
    const undo = moveSectionToProject(id, targetProjectId);
    toast.show(t("toast.sectionMoved"), { label: t("common.undo"), run: undo });
  };

  const projectTasks = useMemo(
    () => view.tasks.filter((task) => task.project_id === projectId),
    [view.tasks, projectId],
  );

  const tasks = useMemo(() => openTasks(projectTasks), [projectTasks]);

  const subtasksMap = useMemo(() => {
    const map = new Map<string, { completed: number; total: number }>();
    for (const t of projectTasks) {
      if (t.parent_id) {
        const current = map.get(t.parent_id) ?? { completed: 0, total: 0 };
        current.total += 1;
        if (t.is_completed) current.completed += 1;
        map.set(t.parent_id, current);
      }
    }
    return map;
  }, [projectTasks]);

  const doneTasks = useMemo(
    () =>
      showDone
        ? projectTasks
            .filter((task) => task.is_completed)
            .sort((a, b) => (b.completed_at ?? 0) - (a.completed_at ?? 0))
        : [],
    [projectTasks, showDone],
  );

  // Every card on the board is selectable, the Done column's too.
  const selectable = useMemo(() => [...tasks, ...doneTasks], [tasks, doneTasks]);
  useSelectionSource(selectable);
  const outsidePress = useOutsidePressExit();
  const selectedTasks = () => selectable.filter((task) => selection.has(task.id));
  const selectedIds = () => [...selection.selected];
  const allSelectedCompleted = () => {
    const chosen = selectedTasks();
    return chosen.length > 0 && chosen.every((task) => task.is_completed);
  };
  // Complete the selection, or reopen it when every selected task is already done.
  const toggleSelected = () => {
    const chosen = selectedTasks();
    if (allSelectedCompleted()) for (const task of chosen) view.toggle(task);
    else view.bulkComplete(chosen.map((task) => task.id));
  };
  // In select mode a click on a card toggles it instead of opening it.
  const openOrSelect = selection.mode ? (task: Task) => selection.toggle(task.id) : onOpenTask;

  const columns = useMemo<Column[]>(
    () => [
      ...sections.map((s: Section) => ({ id: s.id, name: s.name })),
      { id: null, name: t("board.noSection") },
    ],
    [sections, t],
  );

  const nestedByCard = useMemo(() => {
    const map = new Map<string, { task: Task; depth: number }[]>();
    for (const col of columns) {
      let card: { task: Task; depth: number }[] = [];
      for (const row of flattenTree(columnCards(tasks, col.id))) {
        if (row.depth === 0) map.set(row.task.id, (card = []));
        else card.push({ task: row.task, depth: row.depth });
      }
    }
    return map;
  }, [columns, tasks]);

  // The dragged card's preview is an inert copy at the hovered drop point while the card collapses
  // out of its column. `pointerEvents: "none"` (GhostCard) keeps hover counting on the target below.
  const ghostCard =
    draggingCard != null ? (
      <GhostCard
        task={draggingCard}
        now={view.now}
        onToggle={view.toggle}
        formatDue={view.formatDue}
        labelById={labelById}
        subtaskCount={subtasksMap.get(draggingCard.id)}
        subtasks={nestedByCard.get(draggingCard.id)}
      />
    ) : null;

  const cursorId = useCursorList({
    getTasks: () => columns.flatMap((col) => columnRoots(tasks, col.id)),
    open: (task) => onOpenTask?.(task),
    toggle: (task) => view.toggle(task),
    reschedule: (task) => setRescheduling(task),
    remove: (task) => view.bulkDelete([task.id]),
  });

  const addSection = () => {
    const name = newSection.trim();
    if (name === "") return;
    createSection(name);
    setNewSection("");
  };
  const escapeSection = useCancelOnEscape(() => setNewSection(""));

  const applyWrites = (writes: BoardMoveWrite[]) => {
    for (const w of writes)
      view.moveCard(w.id, { section_id: w.section_id, sort_order: w.sort_order });
  };

  const moveCardWithUndo = (
    taskId: string,
    targetSectionId: string | null,
    targetIndex: number,
  ) => {
    const movingTask = tasks.find((t) => t.id === taskId);
    if (!movingTask || movingTask.locked) return;
    const prevSectionId = movingTask.section_id ?? null;
    const prevSortOrder = movingTask.sort_order;

    const writes = columnMoveWrites(projectTasks, taskId, targetSectionId, targetIndex);
    const carried = writes
      .filter((w) => w.id !== taskId && w.sort_order === undefined)
      .map((w) => ({ id: w.id, section_id: projectTasks.find((p) => p.id === w.id)!.section_id }));
    applyWrites(writes);

    if (prevSectionId !== targetSectionId) {
      const targetName = targetSectionId
        ? (sections.find((s) => s.id === targetSectionId)?.name ?? t("board.noSection"))
        : t("board.noSection");
      toast.show(t("toast.movedToSection", { name: targetName }), {
        label: t("common.undo"),
        run: () => {
          view.moveCard(taskId, {
            section_id: prevSectionId,
            sort_order: prevSortOrder,
          });
          for (const c of carried) view.moveCard(c.id, { section_id: c.section_id });
        },
      });
    }
  };

  const reorderColumnTo = (draggedSectionId: string, targetSectionId: string | null) => {
    const to =
      targetSectionId != null
        ? sections.findIndex((s) => s.id === targetSectionId)
        : sections.length - 1;
    if (to >= 0) reorderSectionTo(draggedSectionId, to);
  };

  /** Several cards to the end of one column, undone together. */
  const moveCardsWithUndo = (cards: Task[], targetSectionId: string | null) => {
    const movable = cards.filter((c) => !c.locked);
    const writes = columnMoveManyWrites(
      projectTasks,
      movable.map((c) => c.id),
      targetSectionId,
    );
    const before = writes.map((w) => projectTasks.find((p) => p.id === w.id)!);
    applyWrites(writes);
    const targetName = targetSectionId
      ? (sections.find((s) => s.id === targetSectionId)?.name ?? t("board.noSection"))
      : t("board.noSection");
    toast.show(t("toast.movedToSection", { name: targetName }), {
      label: t("common.undo"),
      run: () => {
        for (const p of before)
          view.moveCard(p.id, { section_id: p.section_id, sort_order: p.sort_order });
      },
    });
  };

  const moveToColumn = (sectionId: string | null) => {
    if (!moving) return;
    if (moving.length === 1) moveCardWithUndo(moving[0]!.id, sectionId, Number.MAX_SAFE_INTEGER);
    else moveCardsWithUndo(moving, sectionId);
    haptics.selection();
    setMoving(null);
  };

  const startMove = (cards: Task[]) => {
    haptics.impact("light");
    setMoving(cards);
  };

  useEffect(() => {
    if (!moving) return;
    if (typeof window === "undefined" || typeof window.addEventListener !== "function") return;
    const onKey = (e: KeyboardEvent) => e.key === "Escape" && setMoving(null);
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [moving]);

  // The web drag state must outlive the source card: a cross-column drop re-renders it under its new
  // column, so its own `dragend` can be lost. Reset from the window's capture phase, which sees every drop/dragend.
  useEffect(() => {
    if (typeof window === "undefined" || typeof window.addEventListener !== "function") return;
    const clear = () => setDraggingCard(null);
    window.addEventListener("drop", clear, true);
    window.addEventListener("dragend", clear, true);
    return () => {
      window.removeEventListener("drop", clear, true);
      window.removeEventListener("dragend", clear, true);
    };
  }, []);

  const colWidth = Math.min(320, width * 0.85);

  // An empty "No section" column is only noise once the project has sections: it stays hidden
  // until a card is being dragged or moved, when it is a drop target. A project without sections
  // keeps it, as its only column.
  const visibleColumns = columns.filter(
    (col) =>
      col.id != null ||
      sections.length === 0 ||
      draggingCard != null ||
      moving != null ||
      columnRoots(tasks, null).length > 0,
  );

  const sectionMenuTarget = sectionMenu
    ? sections.find((s) => s.id === sectionMenu.sectionId)
    : null;
  const sectionActionsMenu =
    sectionMenu && sectionMenuTarget
      ? (() => {
          const sec = sectionMenuTarget;
          const secIndex = sections.findIndex((s) => s.id === sec.id);
          const items: ContextMenuItem[] = [
            {
              key: "rename",
              label: t("context.rename"),
              icon: Pencil,
              onPress: () => setEditingSectionId(sec.id),
            },
            ...(secIndex > 0
              ? [
                  {
                    key: "left",
                    label: t("board.moveLeft"),
                    icon: ChevronLeft,
                    onPress: () => reorderSection(sec.id, "up"),
                  },
                ]
              : []),
            ...(secIndex < sections.length - 1
              ? [
                  {
                    key: "right",
                    label: t("board.moveRight"),
                    icon: ChevronRight,
                    onPress: () => reorderSection(sec.id, "down"),
                  },
                ]
              : []),
            {
              key: "duplicate",
              label: t("common.duplicate"),
              icon: CopyPlus,
              onPress: () => duplicateSectionWithUndo(sec.id),
            },
            {
              key: "move",
              label: t("section.moveToProject"),
              icon: FolderInput,
              onPress: () => setMovingSection(sec.id),
            },
            {
              key: "archive",
              label: t("common.archive"),
              icon: Archive,
              onPress: () => archiveSectionWithUndo(sec.id),
            },
            {
              key: "delete",
              label: t("common.delete"),
              icon: Trash2,
              separatorBefore: true,
              danger: true,
              onPress: () => deleteSectionWithUndo(sec.id),
            },
          ];
          return (
            <ContextMenu items={items} pos={sectionMenu.pos} onClose={() => setSectionMenu(null)} />
          );
        })()
      : null;

  const taskActionsMenu = taskMenu ? (
    <TaskContextMenu
      task={taskMenu.task}
      x={taskMenu.pos.x}
      y={taskMenu.pos.y}
      now={view.now}
      timeZone={view.timeZone}
      onClose={() => setTaskMenu(null)}
      onToggle={view.toggle}
      onSetPriority={(task, p) => view.bulkSetPriority([task.id], p)}
      onSetDue={view.reschedule}
      onCopy={(task) => void copyTasks([task])}
      onDuplicate={(task) => view.bulkDuplicate([task.id])}
      onDelete={(task) => view.bulkDelete([task.id])}
      onMoveToColumn={(task) => startMove([task])}
      onSelect={(task) => selection.beginWith(task.id)}
      bulk={
        selection.mode && selection.has(taskMenu.task.id) && selection.count > 1
          ? ({
              tasks: selectedTasks(),
              onToggle: toggleSelected,
              onSetPriority: (p) => view.bulkSetPriority(selectedIds(), p),
              onSetDue: (dueAt) => view.bulkSetDue(selectedIds(), dueAt),
              onCopy: () => void copyTasks(selectedTasks()),
              onDuplicate: () => view.bulkDuplicate(selectedIds()),
              onDelete: () => view.bulkDelete(selectedIds()),
              onMove: () => setMovingTasks(selectedIds()),
              onLabels: () => setLabeling(selectedIds()),
              onMoveToColumn: () => startMove(selectedTasks().filter((x) => !x.is_completed)),
            } satisfies TaskContextMenuBulk)
          : undefined
      }
    />
  ) : null;

  const moveToPicker = (
    <MoveToPicker
      title={movingSection ? (sections.find((s) => s.id === movingSection)?.name ?? "") : null}
      projects={projects}
      sections={allSections.sections}
      mode="section"
      excludeProjectId={projectId}
      onPick={(target) => {
        if (movingSection && target.project_id != null)
          moveSectionWithUndo(movingSection, target.project_id);
        setMovingSection(null);
      }}
      onClose={() => setMovingSection(null)}
    />
  );

  return (
    <View className="flex-1 bg-white dark:bg-zinc-950" {...outsidePress}>
      {/* Native tap-to-move banner */}
      {moving && (
        <View
          dataSet={{ selectionKeep: "" }}
          className="flex-row items-center gap-2 border-b border-neutral-200 bg-neutral-100 px-3 py-2 dark:border-zinc-700 dark:bg-zinc-800"
        >
          <Text numberOfLines={1} className="flex-1 text-sm text-neutral-700 dark:text-neutral-200">
            {moving.length === 1
              ? t("board.movingCard", { title: displayTitle(moving[0]!, t) })
              : t("board.movingCards", { count: moving.length })}
          </Text>
          <Pressable
            accessibilityRole="button"
            accessibilityLabel={t("common.cancel")}
            onPress={() => setMoving(null)}
            hitSlop={8}
            className="flex-row items-center gap-1 rounded-md border border-neutral-300 px-2 py-1 dark:border-neutral-600 web:cursor-pointer"
          >
            <X size={14} className="text-neutral-600 dark:text-neutral-300" />
            <Text className="text-sm font-medium text-neutral-700 dark:text-neutral-200">
              {t("common.cancel")}
            </Text>
          </Pressable>
        </View>
      )}

      <ScrollView
        horizontal
        showsHorizontalScrollIndicator={false}
        contentContainerClassName="px-4 py-3 gap-4"
      >
        {visibleColumns.map((col, colIndex) => (
          <BoardColumn
            key={col.id ?? "__none__"}
            column={col}
            cards={columnRoots(tasks, col.id)}
            nestedByCard={nestedByCard}
            width={colWidth}
            now={view.now}
            timeZone={view.timeZone}
            formatDue={view.formatDue}
            resolveLabels={view.resolveLabels}
            labelById={labelById}
            resolveProject={view.resolveProject}
            smartDates={view.smartDates}
            cursorId={cursorId}
            menuTaskId={taskMenu?.task.id ?? null}
            projects={projects}
            labels={labels}
            onCreateProject={createProject}
            onCreateLabel={createLabel}
            projectId={projectId}
            subtasksMap={subtasksMap}
            ghost={ghostCard}
            onCardDragStart={setDraggingCard}
            moving={moving}
            onMoveHere={moveToColumn}
            onReorderColumn={(draggedId) => reorderColumnTo(draggedId, col.id)}
            sectionIndex={colIndex}
            draggedSectionIndex={
              draggingColId != null ? sections.findIndex((s) => s.id === draggingColId) : -1
            }
            onColumnDragStart={() => col.id != null && setDraggingColId(col.id)}
            onColumnDragEnd={() => setDraggingColId(null)}
            editing={col.id != null && editingSectionId === col.id}
            onStartRename={col.id != null ? () => setEditingSectionId(col.id!) : undefined}
            onCommitRename={(name) => {
              if (col.id != null) renameSection(col.id, name);
              setEditingSectionId(null);
            }}
            onCancelRename={() => setEditingSectionId(null)}
            onOpenActions={
              col.id != null ? (pos) => setSectionMenu({ sectionId: col.id!, pos }) : undefined
            }
            onToggle={view.toggle}
            onOpen={openOrSelect}
            onCardActions={(task, pos) => setTaskMenu({ task, pos })}
            onAddTask={(input) => {
              const last = columnRoots(tasks, col.id).at(-1);
              const sortOrder = rankBetween(last ? last.sort_order : null, null);
              return view.create({
                ...input,
                project_id: projectId,
                section_id: col.id,
                sort_order: input.sort_order ?? sortOrder,
              });
            }}
            onReorder={(from, to, cards) => {
              const active = cards[from];
              if (active) applyWrites(columnMoveWrites(projectTasks, active.id, col.id, to));
            }}
            onDropCard={(taskId, targetIndex) => {
              const colCards = columnRoots(tasks, col.id, taskId);
              moveCardWithUndo(
                taskId,
                col.id,
                targetIndex ?? (colCards.length === 0 ? 0 : Number.MAX_SAFE_INTEGER),
              );
            }}
            onDropOnCard={(draggedId, targetTask) => {
              const colCards = columnRoots(tasks, targetTask.section_id, draggedId);
              const idx = colCards.findIndex((c) => c.id === targetTask.id);
              moveCardWithUndo(draggedId, targetTask.section_id, idx < 0 ? colCards.length : idx);
            }}
          />
        ))}

        {/* Optional Done column */}
        {showDone && (
          <DoneColumn
            tasks={doneTasks}
            width={colWidth}
            now={view.now}
            onToggle={view.toggle}
            onOpen={openOrSelect}
            onCardActions={(task, pos) => setTaskMenu({ task, pos })}
            formatDue={view.formatDue}
            labelById={labelById}
            subtasksMap={subtasksMap}
          />
        )}

        {/* Add a column lane */}
        <View
          style={{ width: colWidth }}
          className="gap-2 rounded-xl border border-dashed border-neutral-300/80 p-3 dark:border-neutral-800 self-start web:hover:border-neutral-400 dark:web:hover:border-neutral-700"
        >
          <View className="flex-row items-center gap-2">
            <TextInput
              ref={escapeSection.ref}
              accessibilityLabel={t("board.addSectionName")}
              value={newSection}
              onChangeText={setNewSection}
              onSubmitEditing={addSection}
              onKeyPress={escapeSection.onKeyPress}
              placeholder={t("board.addSection")}
              placeholderTextColor="#737373"
              returnKeyType="done"
              {...KEEP_FOCUS_SUBMIT}
              className="flex-1 py-1 text-sm text-neutral-900 dark:text-neutral-100"
            />
            {newSection.trim() !== "" && (
              <Pressable
                accessibilityRole="button"
                accessibilityLabel={t("board.addSection")}
                onPress={addSection}
                className="rounded-full"
              >
                <Plus size={20} className="text-accent-600" />
              </Pressable>
            )}
          </View>
        </View>
      </ScrollView>

      {sectionActionsMenu}
      {taskActionsMenu}
      {moveToPicker}
      {selection.mode && (
        <SelectionToolbar
          count={selection.count}
          allCompleted={allSelectedCompleted()}
          now={view.now}
          timeZone={view.timeZone}
          onSelectAll={() => selection.selectAll()}
          onComplete={toggleSelected}
          onSetPriority={(p) => view.bulkSetPriority(selectedIds(), p)}
          onSetDue={(dueAt) => view.bulkSetDue(selectedIds(), dueAt)}
          onCopy={() => void copyTasks(selectedTasks())}
          onDuplicate={() => view.bulkDuplicate(selectedIds())}
          onMove={() => setMovingTasks(selectedIds())}
          onLabel={() => setLabeling(selectedIds())}
          onDelete={() => view.bulkDelete(selectedIds())}
          onClear={() => selection.clear()}
        />
      )}
      <MoveToPicker
        title={movingTasks ? t("selection.count", { count: movingTasks.length }) : null}
        projects={projects}
        sections={allSections.sections}
        onPick={(target) => {
          if (movingTasks) view.bulkMove(movingTasks, target);
          setMovingTasks(null);
        }}
        onClose={() => setMovingTasks(null)}
      />
      <BulkLabelSheet
        title={labeling ? t("selection.count", { count: labeling.length }) : null}
        tasks={labeling ? selectable.filter((task) => labeling.includes(task.id)) : []}
        onApply={(change) => {
          if (labeling) view.bulkSetLabels(labeling, change);
        }}
        onClear={() => {
          if (labeling) view.bulkClearLabels(labeling);
        }}
        onClose={() => setLabeling(null)}
      />
      <QuickRescheduleSheet
        title={rescheduling ? displayTitle(rescheduling, t) : null}
        now={view.now}
        timeZone={view.timeZone}
        onPick={(dueAt) => {
          if (rescheduling) view.reschedule(rescheduling, dueAt);
          setRescheduling(null);
        }}
        onClose={() => setRescheduling(null)}
      />
    </View>
  );
}
