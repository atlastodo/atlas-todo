import { type CreateTaskInput, type Label, type Task } from "@atlastodo/todo-core";
import { useCallback, useEffect, useRef, useState, type ReactNode } from "react";
import {
  FlatList,
  Platform,
  Pressable,
  Text,
  TextInput,
  View,
  type ViewInstance,
} from "react-native";
import { useTranslation } from "react-i18next";
import ReorderableList, { type ReorderableListReorderEvent } from "react-native-reorderable-list";
import { scheduleOnRN } from "react-native-worklets";
import { useDragLift, useDragSource, useDropTarget } from "../hooks/useCardDnd";
import { useColumnDragSource, useColumnDropTarget } from "../hooks/useColumnDnd";
import { useIsWide } from "../hooks/useIsWide";
import { useDragPan } from "../hooks/useDragPan";
import { useContextMenu, type MenuPos } from "../hooks/useContextMenu";
import { haptics } from "../lib/haptics";
import { dragReleaseAction } from "../lib/dragRelease";
import { useCancelOnEscape } from "../hooks/useCancelOnEscape";
import { useSelection } from "../data/SelectionProvider";
import { BoardCard } from "../ui/BoardCard";
import { DragToReorder } from "../ui/DragToReorder";
import { QuickAdd } from "../ui/QuickAdd";
import { ChevronDown, ChevronRight, EllipsisVertical, Pencil } from "../ui/icons";

/** A board column: a section (or the "No section" bucket) and its cards. */
export interface Column {
  id: string | null;
  name: string;
}

export function BoardColumn({
  column,
  cards,
  width,
  now,
  timeZone,
  formatDue,
  resolveLabels,
  labelById,
  resolveProject,
  smartDates,
  cursorId,
  menuTaskId,
  projects,
  labels,
  onCreateProject,
  onCreateLabel,
  projectId,
  subtasksMap,
  nestedByCard,
  ghost,
  onCardDragStart,
  moving,
  onMoveHere,
  onReorderColumn,
  sectionIndex,
  draggedSectionIndex,
  onColumnDragStart,
  onColumnDragEnd,
  editing,
  onStartRename,
  onCommitRename,
  onCancelRename,
  onOpenActions,
  onToggle,
  onOpen,
  onAddTask,
  onReorder,
  onDropCard,
  onDropOnCard,
  onCardActions,
}: {
  column: Column;
  cards: Task[];
  width: number;
  now: number;
  timeZone?: string;
  formatDue?: (ms: number) => string;
  /** Quick-add's `@label` names to ids (creating missing labels). */
  resolveLabels?: (names: string[]) => string[];
  labelById?: (id: string) => Label | undefined;
  resolveProject?: (name: string) => string | null | undefined;
  smartDates?: boolean;
  cursorId?: string | null;
  /** The card a task menu is open for: highlighted like the cursor while the menu shows. */
  menuTaskId?: string | null;
  projects?: { id: string; name: string }[];
  labels?: { id: string; name: string; color?: string }[];
  onCreateProject?: (name: string) => string;
  onCreateLabel?: (name: string, color?: string) => string;
  projectId: string;
  subtasksMap: Map<string, { completed: number; total: number }>;
  nestedByCard: Map<string, { task: Task; depth: number }[]>;
  ghost?: ReactNode;
  onCardDragStart: (task: Task) => void;
  moving: Task[] | null;
  onMoveHere: (sectionId: string | null) => void;
  onReorderColumn: (draggedSectionId: string) => void;
  sectionIndex: number;
  draggedSectionIndex: number;
  onColumnDragStart: () => void;
  onColumnDragEnd: () => void;
  editing: boolean;
  onStartRename?: () => void;
  onCommitRename: (name: string) => void;
  onCancelRename: () => void;
  onOpenActions?: (pos: MenuPos) => void;
  onToggle: (task: Task) => void;
  onOpen?: (task: Task) => void;
  onAddTask: (input: CreateTaskInput) => void | string;
  onReorder: (from: number, to: number, cards: Task[]) => void;
  onDropCard: (taskId: string, targetIndex?: number) => void;
  onDropOnCard: (draggedId: string, targetTask: Task) => void;
  onCardActions?: (task: Task, pos: MenuPos) => void;
}) {
  const { t } = useTranslation();
  const columnRef = useRef<ViewInstance>(null);
  const headerRef = useRef<ViewInstance>(null);
  const topDropRef = useRef<ViewInstance>(null);

  const [renameDraft, setRenameDraft] = useState(column.name);
  useEffect(() => {
    if (editing) setRenameDraft(column.name);
  }, [editing, column.name]);

  const headerContextRef = useContextMenu((pos) => onOpenActions?.(pos));
  const commitRename = () => {
    if (escapeRename.consume()) return;
    const trimmed = renameDraft.trim();
    if (trimmed) onCommitRename(trimmed);
    else onCancelRename();
  };
  const escapeRename = useCancelOnEscape(() => {
    setRenameDraft(column.name);
    onCancelRename();
  });

  const over = useDropTarget(columnRef, (draggedId) => {
    onDropCard(draggedId, cards.length === 0 ? 0 : Number.MAX_SAFE_INTEGER);
  });
  const headerCardOver = useDropTarget(headerRef, (draggedId) => {
    onDropCard(draggedId, 0);
  });
  const topOver = useDropTarget(topDropRef, (draggedId) => {
    onDropCard(draggedId, 0);
  });
  const bottomDropRef = useRef<ViewInstance>(null);
  const footerDropRef = useRef<ViewInstance>(null);
  const bottomOver = useDropTarget(bottomDropRef, (draggedId) => {
    onDropCard(draggedId, Number.MAX_SAFE_INTEGER);
  });
  const footerOver = useDropTarget(footerDropRef, (draggedId) => {
    onDropCard(draggedId, Number.MAX_SAFE_INTEGER);
  });
  const columnDragging = useColumnDragSource(headerRef, () => column.id ?? "", {
    onDragStart: onColumnDragStart,
    onDragEnd: onColumnDragEnd,
  });
  const columnOver = useColumnDropTarget(columnRef, onReorderColumn);

  const dropBar =
    columnOver && !columnDragging && draggedSectionIndex >= 0
      ? draggedSectionIndex < sectionIndex
        ? "right"
        : "left"
      : null;

  // Every moving card already sits in this column: nothing to move here.
  const isSourceColumn =
    moving != null && moving.every((m) => (m.section_id ?? null) === column.id);
  const isMoveTarget = moving != null && !isSourceColumn;

  const isWide = useIsWide();
  const dragDisabled = Platform.OS === "web" && !isWide;
  const dragPan = useDragPan();

  const handleReorder = ({ from, to }: ReorderableListReorderEvent) => {
    if (from !== to) {
      haptics.impact("light");
    }
    onReorder(from, to, cards);
  };

  const triggerIndexHaptic = useCallback(() => {
    haptics.selection();
  }, []);

  const handleIndexChange = useCallback(() => {
    "worklet";
    scheduleOnRN(triggerIndexHaptic);
  }, [triggerIndexHaptic]);

  // Where the last press on a card began: the list reports a drop in place with no position.
  const pressPos = useRef<MenuPos>({ x: 0, y: 0 });
  const notePressPos = useCallback((pos: MenuPos) => {
    pressPos.current = pos;
  }, []);

  const onDragRelease = useCallback(
    (from: number, to: number) => {
      const action = dragReleaseAction({
        from,
        to,
        selectMode: false,
        isWeb: Platform.OS === "web",
      });
      if (action !== "menu") return;
      const task = cards[from];
      if (task) onCardActions?.(task, pressPos.current);
    },
    [cards, onCardActions],
  );

  const renderCard = ({ item, index, drag }: { item: Task; index: number; drag?: () => void }) => (
    <DraggableCard
      task={item}
      now={now}
      dimmed={moving?.some((m) => m.id === item.id)}
      focused={item.id === cursorId || item.id === menuTaskId}
      isLast={index === cards.length - 1}
      onToggle={onToggle}
      onOpen={onOpen}
      onDropOnCard={onDropOnCard}
      onDropAfterCard={(draggedId) => {
        onDropCard(draggedId, Number.MAX_SAFE_INTEGER);
      }}
      formatDue={formatDue}
      labelById={labelById}
      subtaskCount={subtasksMap.get(item.id)}
      subtasks={nestedByCard.get(item.id)}
      ghost={ghost}
      onCardDragStart={onCardDragStart}
      onContextMenu={onCardActions}
      drag={drag}
      onPressIn={notePressPos}
    />
  );

  return (
    <View
      ref={columnRef}
      style={{ width }}
      className={
        "relative max-h-full self-start rounded-xl p-1.5 web:transition-colors " +
        (columnDragging ? "opacity-40 " : "") +
        (over || isMoveTarget ? "bg-accent-50 dark:bg-accent-950 ring-1 ring-accent-300 " : "")
      }
    >
      {dropBar && (
        <View
          aria-hidden
          style={{ pointerEvents: "none" }}
          className={
            "absolute bottom-0 top-0 z-10 w-1/3 rounded-xl border-2 border-dashed border-accent-300 bg-accent-50 opacity-70 " +
            (dropBar === "right" ? "right-0" : "left-0")
          }
        />
      )}

      {/* Column header */}
      {editing ? (
        <TextInput
          ref={escapeRename.ref}
          autoFocus
          accessibilityLabel={t("board.renameSection", { name: column.name })}
          value={renameDraft}
          onChangeText={setRenameDraft}
          onBlur={commitRename}
          onSubmitEditing={commitRename}
          onKeyPress={escapeRename.onKeyPress}
          returnKeyType="done"
          className="rounded bg-neutral-100 px-2 py-1 text-sm text-neutral-800 dark:bg-neutral-800 dark:text-neutral-100"
        />
      ) : (
        <View ref={headerRef} className="flex-row items-center gap-1.5 pb-2.5 px-1 web:cursor-grab">
          <View ref={headerContextRef} className="min-w-0 flex-1 flex-row items-center gap-1.5">
            <Text
              numberOfLines={1}
              className="text-xs font-bold uppercase tracking-wider text-neutral-700 dark:text-neutral-300"
            >
              {`${column.name} (${cards.length})`}
            </Text>
          </View>

          {onStartRename && (
            <Pressable
              accessibilityRole="button"
              accessibilityLabel={t("board.renameSection", { name: column.name })}
              onPress={onStartRename}
              hitSlop={8}
              className="rounded-full p-1 web:cursor-pointer opacity-70 hover:opacity-100"
            >
              <Pencil size={14} className="text-neutral-500" />
            </Pressable>
          )}

          {onOpenActions && (
            <Pressable
              accessibilityRole="button"
              accessibilityLabel={t("board.sectionActions", { name: column.name })}
              onPress={(e) =>
                onOpenActions({ x: e?.nativeEvent?.pageX ?? 0, y: e?.nativeEvent?.pageY ?? 0 })
              }
              hitSlop={8}
              className="rounded-full p-1 web:cursor-pointer opacity-70 hover:opacity-100"
            >
              <EllipsisVertical size={15} className="text-neutral-500" />
            </Pressable>
          )}
        </View>
      )}

      {/* Native tap-to-move drop button */}
      {isMoveTarget && (
        <Pressable
          accessibilityRole="button"
          accessibilityLabel={t("board.moveHereTo", { name: column.name })}
          onPress={() => onMoveHere(column.id)}
          // Moving a selection keeps it: not an outside press (`useOutsidePressExit`).
          dataSet={{ selectionKeep: "" }}
          className="mb-2 items-center rounded-md border border-accent-300 py-2 dark:border-accent-700 web:cursor-pointer"
        >
          <Text className="text-sm font-medium text-accent-600 dark:text-accent-300">
            {t("board.moveHere")}
          </Text>
        </Pressable>
      )}

      {/* Card list */}
      {cards.length === 0 ? (
        <View
          className={
            "my-2 min-h-[80px] items-center justify-center rounded-lg border-2 border-dashed p-3 " +
            (over
              ? "border-accent-500 bg-accent-50 dark:border-accent-500 dark:bg-accent-950"
              : "border-neutral-200 dark:border-neutral-800")
          }
        >
          {over ? (
            ghost
          ) : (
            <Text className="text-xs text-neutral-500 dark:text-neutral-400">
              {t("board.noTasks", "No tasks")}
            </Text>
          )}
        </View>
      ) : (
        <View className="shrink">
          {/* Top drop zone: hit target when dragging to the top of the column */}
          <View
            ref={topDropRef}
            className={"w-full " + (topOver || headerCardOver ? "py-0.5" : "h-1")}
          >
            {(headerCardOver || topOver) && ghost}
          </View>
          {dragDisabled ? (
            <FlatList
              data={cards}
              keyExtractor={(task, i) => task?.id ?? String(i)}
              style={CARD_LIST}
              contentContainerStyle={{ paddingTop: 4, paddingBottom: 4 }}
              renderItem={({ item, index }) => renderCard({ item, index })}
              ListFooterComponent={
                <View ref={bottomDropRef} className="w-full min-h-[16px] justify-start py-1">
                  {(bottomOver || footerOver) && ghost}
                </View>
              }
            />
          ) : (
            <ReorderableList
              data={cards}
              keyExtractor={(task, i) => task?.id ?? String(i)}
              onReorder={handleReorder}
              onIndexChange={handleIndexChange}
              panGesture={dragPan}
              onDragEnd={({ from, to }) => {
                "worklet";
                scheduleOnRN(onDragRelease, from, to);
              }}
              style={CARD_LIST}
              contentContainerStyle={{ paddingTop: 4, paddingBottom: 4 }}
              renderItem={({ item, index }) => (
                <DragToReorder enabled={!dragDisabled}>
                  {(startDrag) => renderCard({ item, index, drag: startDrag })}
                </DragToReorder>
              )}
              ListFooterComponent={
                <View ref={bottomDropRef} className="w-full min-h-[16px] justify-start py-1">
                  {(bottomOver || footerOver) && ghost}
                </View>
              }
            />
          )}
        </View>
      )}

      {/* Column Footer: Standard QuickAdd */}
      <View
        ref={footerDropRef}
        className="mt-1.5 border-t border-dashed border-neutral-200/70 pt-2 dark:border-zinc-800/70"
      >
        <QuickAdd
          accessibilityLabel={t("board.addTaskTo", { name: column.name })}
          placeholder={t("board.addTask")}
          onAdd={onAddTask}
          defaults={{ project_id: projectId, section_id: column.id }}
          projects={projects}
          labels={labels}
          onCreateProject={onCreateProject}
          onCreateLabel={onCreateLabel}
          resolveLabels={resolveLabels}
          resolveProject={resolveProject}
          smartDates={smartDates}
          now={now}
          timeZone={timeZone}
          formatDue={formatDue}
        />
      </View>
    </View>
  );
}

export function DoneColumn({
  tasks,
  width,
  now,
  onToggle,
  onOpen,
  onCardActions,
  formatDue,
  labelById,
  subtasksMap,
}: {
  tasks: Task[];
  width: number;
  now: number;
  onToggle: (task: Task) => void;
  onOpen?: (task: Task) => void;
  onCardActions?: (task: Task, pos: MenuPos) => void;
  formatDue?: (ms: number) => string;
  labelById?: (id: string) => Label | undefined;
  subtasksMap: Map<string, { completed: number; total: number }>;
}) {
  const { t } = useTranslation();
  const [collapsed, setCollapsed] = useState(true);
  const label = `${t("board.done")} (${tasks.length})`;

  return (
    <View style={{ width }} className="max-h-full rounded-xl p-1.5">
      <Pressable
        accessibilityRole="button"
        accessibilityState={{ expanded: !collapsed }}
        accessibilityLabel={label}
        onPress={() => setCollapsed((c) => !c)}
        className="flex-row items-center gap-1.5 px-1 py-1"
      >
        {collapsed ? (
          <ChevronRight size={14} className="text-neutral-500" />
        ) : (
          <ChevronDown size={14} className="text-neutral-500" />
        )}
        <Text className="text-xs font-bold uppercase tracking-wider text-neutral-500">{label}</Text>
      </Pressable>

      {!collapsed && (
        <ReorderableList
          data={tasks}
          keyExtractor={(task, i) => task?.id ?? String(i)}
          dragEnabled={false}
          onReorder={() => {}}
          style={{ flex: 1 }}
          renderItem={({ item }) => (
            <BoardCard
              task={item}
              now={now}
              onToggle={onToggle}
              onOpen={onOpen}
              formatDue={formatDue}
              labelById={labelById}
              subtaskCount={subtasksMap.get(item.id)}
              onContextMenu={onCardActions}
              readOnly
            />
          )}
        />
      )}
    </View>
  );
}

/** An inert copy of the dragged card, rendered at the hovered insertion point to preview where it lands. */
export function GhostCard({
  task,
  now,
  onToggle,
  formatDue,
  labelById,
  subtaskCount,
  subtasks,
}: {
  task: Task;
  now: number;
  onToggle: (task: Task) => void;
  formatDue?: (ms: number) => string;
  labelById?: (id: string) => Label | undefined;
  subtaskCount?: { completed: number; total: number };
  subtasks?: { task: Task; depth: number }[];
}) {
  return (
    <View aria-hidden style={{ pointerEvents: "none" }} className="w-full">
      <BoardCard
        task={task}
        now={now}
        onToggle={onToggle}
        formatDue={formatDue}
        labelById={labelById}
        subtaskCount={subtaskCount}
        subtasks={subtasks}
        preview
      />
    </View>
  );
}

/**
 * A column's card list sizes to its cards (so the column's Add task sits under the last one) and
 * shrinks to scroll once the column reaches the board's height. Not `flex: 1`: a zero basis in a
 * content-sized column collapses the list.
 */
const CARD_LIST = { flexGrow: 0, flexShrink: 1 } as const;

/** A dragged card's footprint while lifted: none, with the element kept in the page. */
const LIFTED = { height: 0, overflow: "hidden" } as const;

function DraggableCard({
  task,
  now,
  dimmed,
  focused,
  isLast,
  onToggle,
  onOpen,
  onDropOnCard,
  onDropAfterCard,
  formatDue,
  labelById,
  subtaskCount,
  subtasks,
  ghost,
  onCardDragStart,
  onContextMenu,
  drag,
  onPressIn,
}: {
  task: Task;
  now: number;
  dimmed?: boolean;
  focused?: boolean;
  isLast?: boolean;
  onToggle: (task: Task) => void;
  onOpen?: (task: Task) => void;
  onDropOnCard: (draggedId: string, targetTask: Task) => void;
  onDropAfterCard?: (draggedId: string, targetTask: Task) => void;
  formatDue?: (ms: number) => string;
  labelById?: (id: string) => Label | undefined;
  subtaskCount?: { completed: number; total: number };
  subtasks?: { task: Task; depth: number }[];
  ghost?: ReactNode;
  onCardDragStart: (task: Task) => void;
  onContextMenu?: (task: Task, pos: MenuPos) => void;
  drag?: () => void;
  onPressIn?: (pos: MenuPos) => void;
}) {
  const ref = useRef<ViewInstance>(null);
  const bottomEdgeRef = useRef<ViewInstance>(null);
  const selectMode = useSelection().mode;
  const dragging = useDragSource(ref, () => task.id, {
    enabled: !task.locked && !selectMode,
    onDragStart: () => onCardDragStart(task),
  });
  // Mid-drag the card collapses out of its column, leaving the preview at the drop point. Collapsed,
  // not unmounted: the source must stay in the page for its dragend.
  const lifted = useDragLift(dragging);
  const over = useDropTarget(ref, (draggedId) => {
    if (draggedId !== task.id) onDropOnCard(draggedId, task);
  });
  const bottomEdgeOver = useDropTarget(bottomEdgeRef, (draggedId) => {
    if (draggedId === task.id) return;
    if (onDropAfterCard) onDropAfterCard(draggedId, task);
    else onDropOnCard(draggedId, task);
  });

  return (
    <View
      ref={ref}
      aria-hidden={lifted || undefined}
      style={lifted ? LIFTED : undefined}
      className={"relative " + (dimmed ? "opacity-50" : "")}
    >
      {/* The preview renders in flow, so the hovered card (and those below it) slide down to make
          room. */}
      {over && !bottomEdgeOver && !dragging && ghost}
      <BoardCard
        task={task}
        now={now}
        onToggle={onToggle}
        onOpen={onOpen}
        formatDue={formatDue}
        labelById={labelById}
        subtaskCount={subtaskCount}
        subtasks={subtasks}
        onContextMenu={onContextMenu}
        drag={drag}
        onPressIn={onPressIn}
        focused={focused}
      />
      {isLast && (
        <>
          <View ref={bottomEdgeRef} className="absolute -bottom-2.5 left-0 right-0 h-5 z-20" />
          {bottomEdgeOver && !dragging && ghost}
        </>
      )}
    </View>
  );
}
