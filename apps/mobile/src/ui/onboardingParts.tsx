import {
  type DateFormatPref,
  type SmartView,
  type ThemePref,
  type TimeFormatPref,
} from "@atlastodo/todo-core";
import { Platform, Pressable, Switch, Text, View } from "react-native";
import { CalendarClock, ChevronRight, Inbox, ListTodo, Sun, type LucideIcon } from "./icons";

export const THEME_OPTIONS: { value: ThemePref; labelKey: string }[] = [
  { value: "system", labelKey: "settings.themeSystem" },
  { value: "light", labelKey: "settings.themeLight" },
  { value: "dark", labelKey: "settings.themeDark" },
];

export const TIME_OPTIONS: { value: TimeFormatPref; labelKey: string }[] = [
  { value: "auto", labelKey: "settings.auto" },
  { value: "12h", labelKey: "settings.time12h" },
  { value: "24h", labelKey: "settings.time24h" },
];

export const DATE_OPTIONS: { value: DateFormatPref; labelKey: string }[] = [
  { value: "auto", labelKey: "settings.auto" },
  { value: "short", labelKey: "settings.short" },
  { value: "medium", labelKey: "settings.medium" },
  { value: "long", labelKey: "settings.long" },
];

export const VIEW_CHOICES: { view: SmartView; icon: LucideIcon }[] = [
  { view: "today", icon: Sun },
  { view: "inbox", icon: Inbox },
  { view: "upcoming", icon: CalendarClock },
  { view: "all", icon: ListTodo },
];

/** One choice on the account step: an icon, a title, a line of explanation, and a press. */
export function AccountChoice({
  icon: Icon,
  title,
  description,
  onPress,
  primary,
  accentHex,
}: {
  icon: LucideIcon;
  title: string;
  description: string;
  onPress: () => void;
  primary?: boolean;
  accentHex: string;
}) {
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={title}
      onPress={onPress}
      style={primary ? { borderColor: accentHex } : undefined}
      className={
        "flex-row items-start gap-3.5 rounded-xl border p-4 active:opacity-80 web:cursor-pointer " +
        (primary
          ? "bg-accent-50/60 dark:bg-accent-950/40"
          : "border-neutral-200 bg-neutral-50/60 dark:border-neutral-800 dark:bg-neutral-900/60")
      }
    >
      <View className="mt-0.5 rounded-lg p-2" style={{ backgroundColor: accentHex + "20" }}>
        <Icon size={18} color={accentHex} />
      </View>
      <View className="flex-1">
        <Text className="font-semibold text-neutral-900 dark:text-neutral-100">{title}</Text>
        <Text className="mt-0.5 text-xs leading-relaxed text-neutral-600 dark:text-neutral-400">
          {description}
        </Text>
      </View>
      <ChevronRight size={16} className="mt-1 text-neutral-500" />
    </Pressable>
  );
}

export function OnboardingToggleItem({
  icon: Icon,
  label,
  description,
  value,
  onValueChange,
  accentHex,
}: {
  icon: LucideIcon;
  label: string;
  description: string;
  value: boolean;
  onValueChange: (v: boolean) => void;
  accentHex: string;
}) {
  const isWeb = Platform.OS === "web";
  return (
    <View className="flex-row items-center justify-between gap-4 p-4 sm:p-5">
      <View className="h-10 w-10 items-center justify-center rounded-xl bg-neutral-100 dark:bg-neutral-800">
        <Icon
          size={20}
          color={value ? accentHex : undefined}
          className={value ? "" : "text-neutral-500 dark:text-neutral-400"}
        />
      </View>
      <View className="flex-1 gap-0.5">
        <Text className="text-sm font-semibold text-neutral-900 dark:text-neutral-100">
          {label}
        </Text>
        <Text className="text-xs leading-relaxed text-neutral-500 dark:text-neutral-400">
          {description}
        </Text>
      </View>
      {isWeb ? (
        <Pressable
          accessibilityRole="switch"
          accessibilityState={{ checked: value }}
          accessibilityLabel={label}
          onPress={() => onValueChange(!value)}
          style={value ? { backgroundColor: accentHex } : undefined}
          className={
            "relative h-6 w-11 shrink-0 rounded-full transition-colors duration-200 web:cursor-pointer " +
            (value ? "bg-accent-600" : "bg-neutral-300 dark:bg-neutral-700")
          }
        >
          <View
            style={{ left: value ? 22 : 2 }}
            className="absolute top-0.5 h-5 w-5 rounded-full bg-white shadow-sm transition-all duration-200"
          />
        </Pressable>
      ) : (
        <Switch accessibilityLabel={label} value={value} onValueChange={onValueChange} />
      )}
    </View>
  );
}
