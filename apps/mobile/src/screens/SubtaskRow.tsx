import { type Task } from "@atlastodo/todo-core";
import { useEffect, useState } from "react";
import { Platform, Pressable, Text, TextInput, View } from "react-native";
import { useTranslation } from "react-i18next";
import { isEscapeKey } from "../hooks/useCancelOnEscape";
import { Circle, CircleCheckBig, Info, KeyRound } from "../ui/icons";

interface SubtaskRowProps {
  task: Task;
  toggleLabel: string;
  onToggle: () => void;
  onOpen?: () => void;
  isEditing?: boolean;
  onStartRename?: () => void;
  onSaveRename?: (newTitle: string) => void;
  onSubmitRenameAndAddBelow?: (newTitle: string) => void;
  onCancelRename?: () => void;
}

export function SubtaskRow({
  task,
  toggleLabel,
  onToggle,
  onOpen,
  isEditing,
  onStartRename,
  onSaveRename,
  onSubmitRenameAndAddBelow,
  onCancelRename,
}: SubtaskRowProps) {
  const { t } = useTranslation();
  const [localTitle, setLocalTitle] = useState(task.title);

  useEffect(() => {
    if (!isEditing) {
      setLocalTitle(task.title);
    }
  }, [task.title, isEditing]);

  const handleSave = () => {
    const trimmed = localTitle.trim();
    const finalTitle = trimmed.length > 0 ? trimmed : task.title;
    setLocalTitle(finalTitle);
    onSaveRename?.(finalTitle);
  };

  const handleSubmit = () => {
    const trimmed = localTitle.trim();
    const finalTitle = trimmed.length > 0 ? trimmed : task.title;
    setLocalTitle(finalTitle);
    if (onSubmitRenameAndAddBelow) {
      onSubmitRenameAndAddBelow(finalTitle);
    } else {
      onSaveRename?.(finalTitle);
    }
  };

  const handleCancel = () => {
    setLocalTitle(task.title);
    onCancelRename?.();
  };

  if (task.locked) {
    // Undecryptable here: no toggle or rename (both would write placeholder fields); a tap opens the subtask.
    return (
      <View className="group flex-row items-center gap-3 py-0.5">
        <KeyRound size={18} className="text-neutral-500" />
        <Pressable
          accessibilityRole={Platform.OS !== "web" ? "button" : undefined}
          accessibilityLabel={t("task.lockedTitle")}
          onPress={onOpen}
          disabled={!onOpen}
          className="min-w-0 flex-1 py-1 web:cursor-pointer"
        >
          <Text
            numberOfLines={1}
            className={
              "italic text-neutral-500 " + (Platform.OS === "web" ? "text-sm" : "text-base")
            }
          >
            {t("task.lockedTitle")}
          </Text>
        </Pressable>
      </View>
    );
  }

  return (
    <View className="group flex-row items-center gap-3 py-0.5">
      <Pressable
        accessibilityRole="button"
        accessibilityLabel={toggleLabel}
        onPress={onToggle}
        hitSlop={10}
        className="rounded-full web:cursor-pointer"
      >
        {task.is_completed ? (
          <CircleCheckBig size={18} className="text-accent-500" />
        ) : (
          <Circle size={18} className="text-neutral-500" />
        )}
      </Pressable>

      <View className="min-w-0 flex-1 flex-row items-center gap-2">
        {isEditing ? (
          <TextInput
            accessibilityLabel={t("task.renameTitle", "Task title")}
            value={localTitle}
            onChangeText={setLocalTitle}
            onBlur={handleSave}
            onSubmitEditing={handleSubmit}
            onKeyPress={(e) => {
              if (isEscapeKey(e)) {
                handleCancel();
              }
            }}
            autoFocus
            selectTextOnFocus
            returnKeyType="next"
            className={
              "flex-1 py-0 px-0 text-neutral-900 border-b border-accent-500 bg-transparent dark:text-neutral-100 " +
              (Platform.OS === "web" ? "text-sm" : "text-base")
            }
          />
        ) : (
          <Pressable
            accessibilityRole={Platform.OS !== "web" ? "button" : undefined}
            accessibilityLabel={task.title}
            onPress={onStartRename}
            className="min-w-0 flex-1 py-1 web:cursor-pointer"
          >
            <Text
              numberOfLines={1}
              className={
                (Platform.OS === "web" ? "text-sm " : "text-base ") +
                (task.is_completed
                  ? "text-neutral-500 line-through"
                  : "text-neutral-800 dark:text-neutral-100")
              }
            >
              {task.title}
            </Text>
          </Pressable>
        )}

        {isEditing && onOpen && (
          <Pressable
            accessibilityRole="button"
            accessibilityLabel={t("task.details", "Task details")}
            onPress={onOpen}
            hitSlop={8}
            className="p-1 rounded web:cursor-pointer hover:bg-neutral-100 dark:hover:bg-neutral-800"
          >
            <Info size={16} className="text-accent-600 dark:text-accent-400" />
          </Pressable>
        )}

        {Platform.OS === "web" && !isEditing && onOpen && (
          <Pressable
            accessibilityRole="button"
            accessibilityLabel={t("task.details", "Task details")}
            onPress={onOpen}
            className="rounded-full opacity-0 group-hover:opacity-100 web:focus-visible:opacity-100 web:cursor-pointer"
          >
            <Info
              size={16}
              className="text-neutral-500 hover:text-neutral-700 dark:hover:text-neutral-200"
            />
          </Pressable>
        )}
      </View>
    </View>
  );
}
