import {
  addNutrition,
  DietGoal,
  FastingMode,
  formatMinuteOfDay,
  MEAL_SLOT_META,
  MEAL_SLOTS_ORDER,
  MealSlot,
  NutritionSnapshot,
  scaleNutrition,
  subtractNutrition,
  ZERO_NUTRITION,
} from "./types";

export interface SlotBudgetInput {
  slot: MealSlot;
  isSkipped: boolean;
  isCompleted: boolean;
  loggedNutrition: NutritionSnapshot;
}

export interface MealSlotBudget {
  slot: MealSlot;
  isSkipped: boolean;
  isCompleted: boolean;
  loggedNutrition: NutritionSnapshot;
  allocatedBudget: NutritionSnapshot;
}

export interface FastingWindowStatus {
  mode: FastingMode;
  isEatingWindow: boolean;
  minutesUntilTransition: number;
  windowStartMinute: number;
  windowEndMinute: number;
  progressRatio: number;
  statusTitle: string;
  countdownText: string;
  windowRangeText: string;
}

export function allocateBudgets(
  dailyTarget: NutritionSnapshot,
  slots: SlotBudgetInput[],
): MealSlotBudget[] {
  const lookup = new Map<MealSlot, SlotBudgetInput>();
  for (const s of slots) lookup.set(s.slot, s);

  const ordered = MEAL_SLOTS_ORDER.map(
    (slot) =>
      lookup.get(slot) ?? {
        slot,
        isSkipped: slot === "snack",
        isCompleted: false,
        loggedNutrition: ZERO_NUTRITION,
      },
  );

  const completedSum = ordered
    .filter((s) => s.isCompleted && !s.isSkipped)
    .reduce((acc, s) => addNutrition(acc, s.loggedNutrition), ZERO_NUTRITION);

  const remainingTarget = subtractNutrition(dailyTarget, completedSum);
  const activeOpen = ordered.filter((s) => !s.isSkipped && !s.isCompleted);
  const totalWeight = activeOpen.reduce((sum, s) => sum + MEAL_SLOT_META[s.slot].weight, 0);

  return ordered.map((input) => {
    if (input.isSkipped) {
      return {
        slot: input.slot,
        isSkipped: true,
        isCompleted: false,
        loggedNutrition: ZERO_NUTRITION,
        allocatedBudget: ZERO_NUTRITION,
      };
    }
    if (input.isCompleted) {
      return {
        slot: input.slot,
        isSkipped: false,
        isCompleted: true,
        loggedNutrition: input.loggedNutrition,
        allocatedBudget: input.loggedNutrition,
      };
    }
    if (totalWeight <= 0) {
      return {
        slot: input.slot,
        isSkipped: false,
        isCompleted: false,
        loggedNutrition: input.loggedNutrition,
        allocatedBudget: ZERO_NUTRITION,
      };
    }
    const ratio = MEAL_SLOT_META[input.slot].weight / totalWeight;
    return {
      slot: input.slot,
      isSkipped: false,
      isCompleted: false,
      loggedNutrition: input.loggedNutrition,
      allocatedBudget: scaleNutrition(remainingTarget, ratio),
    };
  });
}

export function computeFastingStatus(
  mode: FastingMode,
  startMinute: number,
  endMinute: number,
  now: Date = new Date(),
): FastingWindowStatus {
  const normStart = ((startMinute % 1440) + 1440) % 1440;
  const normEnd = ((endMinute % 1440) + 1440) % 1440;
  const windowRangeText = `${formatMinuteOfDay(normStart)} - ${formatMinuteOfDay(normEnd)}`;

  if (mode === "none") {
    return {
      mode: "none",
      isEatingWindow: true,
      minutesUntilTransition: 0,
      windowStartMinute: normStart,
      windowEndMinute: normEnd,
      progressRatio: 0,
      statusTitle: "常规进食模式",
      countdownText: "未启用断食计时",
      windowRangeText,
    };
  }

  const nowMinute = now.getHours() * 60 + now.getMinutes();
  const eatingDuration = normEnd > normStart ? normEnd - normStart : 1440 - normStart + normEnd;
  const clampedEating = Math.max(60, Math.min(1380, eatingDuration));
  const fastingDuration = 1440 - clampedEating;

  const isInside =
    normEnd > normStart
      ? nowMinute >= normStart && nowMinute < normEnd
      : nowMinute >= normStart || nowMinute < normEnd;

  const formatCountdown = (mins: number, eating: boolean): string => {
    const h = Math.floor(mins / 60);
    const m = mins % 60;
    const target = eating ? "封口" : "开食";
    return h > 0 ? `距${target}还有 ${h} 小时 ${m} 分` : `距${target}还有 ${m} 分钟`;
  };

  if (isInside) {
    const elapsed = (nowMinute - normStart + 1440) % 1440;
    const remaining = Math.max(0, clampedEating - elapsed);
    return {
      mode,
      isEatingWindow: true,
      minutesUntilTransition: remaining,
      windowStartMinute: normStart,
      windowEndMinute: normEnd,
      progressRatio: Math.min(1, Math.max(0, elapsed / clampedEating)),
      statusTitle: "当前处于进食窗口",
      countdownText: formatCountdown(remaining, true),
      windowRangeText,
    };
  }

  const elapsed = (nowMinute - normEnd + 1440) % 1440;
  const remaining = Math.max(0, fastingDuration - elapsed);
  return {
    mode,
    isEatingWindow: false,
    minutesUntilTransition: remaining,
    windowStartMinute: normStart,
    windowEndMinute: normEnd,
    progressRatio: Math.min(1, Math.max(0, elapsed / Math.max(1, fastingDuration))),
    statusTitle: "当前处于断食窗口",
    countdownText: formatCountdown(remaining, false),
    windowRangeText,
  };
}

export function suggestedSkippedSlots(
  mode: FastingMode,
  startMinute: number,
  endMinute: number,
): Set<MealSlot> {
  if (mode === "none") return new Set();
  const normStart = ((startMinute % 1440) + 1440) % 1440;
  const normEnd = ((endMinute % 1440) + 1440) % 1440;
  const skipped = new Set<MealSlot>();

  for (const slot of MEAL_SLOTS_ORDER) {
    const minute = MEAL_SLOT_META[slot].typicalMinute;
    const inWindow =
      normEnd > normStart
        ? minute >= normStart && minute <= normEnd
        : minute >= normStart || minute <= normEnd;
    if (!inWindow) skipped.add(slot);
  }
  return skipped;
}

export function estimateDailyTarget(weightKg: number, goal: DietGoal): NutritionSnapshot {
  const w = Math.max(35, Math.min(180, weightKg));
  const [mult, proteinPerKg, fatRatio] =
    goal === "fatLoss" ? [24, 1.6, 0.25] : goal === "indulgent" ? [33, 1.2, 0.3] : [29, 1.3, 0.28];

  const kcal = Math.round((w * mult) / 50) * 50;
  const proteinG = Math.round(w * proteinPerKg);
  const fatG = Math.round((kcal * fatRatio) / 9.0);
  const carbsG = Math.max(50, Math.round((kcal - proteinG * 4.0 - fatG * 9.0) / 4.0));
  return { kcal, proteinG, carbsG, fatG };
}
