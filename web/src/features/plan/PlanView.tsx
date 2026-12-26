import { cookingCounts } from "../../domain/recipeLibrary";
import React, { useMemo, useState } from "react";
import {
  CheckCircle2,
  ChevronLeft,
  ChevronRight,
  Circle,
  Flame,
  Plus,
  RotateCcw,
  Settings2,
  SkipForward,
  SlidersHorizontal,
  Timer,
  Trash2,
} from "lucide-react";
import {
  MacroMetricChip,
  ModalSheet,
  SelectableCapsuleChip,
} from "../../components/CommonUI";
import { MealSyncOutcome, useFreshGrid } from "../../data/store";
import {
  allocateBudgets,
  computeFastingStatus,
  suggestedSkippedSlots,
} from "../../domain/nutritionBudgetCalculator";
import {
  calculateStapleNutrition,
  DEFAULT_STAPLE_PRESET,
  formatStapleMealTitle,
  STAPLE_CATEGORIES_ORDER,
  STAPLE_CATEGORY_META,
  STAPLE_FOOD_PRESETS,
  StapleFoodCategory,
  StapleFoodPreset,
  suggestedStapleGrams,
} from "../../domain/stapleFoodCatalog";
import {
  addNutrition,
  dateKeyForDate,
  MEAL_SLOT_META,
  MEAL_SLOTS_ORDER,
  MealPlanEntry,
  MealSlot,
  RecipeRecord,
  ZERO_NUTRITION,
} from "../../domain/types";
import { DeductionConfirmSheet } from "../recommend/DeductionConfirmSheet";
import { NutritionGoalSheet } from "./NutritionGoalSheet";

function shiftDateKey(base: string, deltaDays: number): string {
  const [y, m, d] = base.split("-").map(Number);
  const dt = new Date(y, (m || 1) - 1, (d || 1) + deltaDays);
  return dateKeyForDate(dt);
}

function formatDateHeader(dateKey: string): string {
  const today = dateKeyForDate();
  if (dateKey === today) return `今天 · ${dateKey}`;
  if (dateKey === shiftDateKey(today, -1)) return `昨天 · ${dateKey}`;
  if (dateKey === shiftDateKey(today, 1)) return `明天 · ${dateKey}`;
  return dateKey;
}

export function PlanView() {
  const {
    data,
    assignRecipeToPlan,
    assignCustomMealToPlan,
    completePlanEntrySilently,
    uncompletePlanEntry,
    removePlanEntryWithRollback,
    setPlanSlotSkippedWithRollback,
  } = useFreshGrid();

  const [dateKey, setDateKey] = useState(dateKeyForDate());
  const [goalSheetOpen, setGoalSheetOpen] = useState(false);
  const [pickerSlot, setPickerSlot] = useState<MealSlot | null>(null);
  const [pickerMode, setPickerMode] = useState<"recipe" | "staple" | "custom">("recipe");
  const [pickerSearch, setPickerSearch] = useState("");
  const [stapleCategory, setStapleCategory] = useState<StapleFoodCategory | "all">("all");
  const [selectedStaple, setSelectedStaple] = useState<StapleFoodPreset>(DEFAULT_STAPLE_PRESET);
  const [stapleGramsText, setStapleGramsText] = useState(String(DEFAULT_STAPLE_PRESET.defaultGrams));
  const [stapleMarkCompleted, setStapleMarkCompleted] = useState(false);
  const [customTitle, setCustomTitle] = useState("");
  const [customKcal, setCustomKcal] = useState("400");
  const [customP, setCustomP] = useState("25");
  const [customC, setCustomC] = useState("45");
  const [customF, setCustomF] = useState("12");
  const [toastOutcome, setToastOutcome] = useState<MealSyncOutcome | null>(null);
  const [adjustingEntry, setAdjustingEntry] = useState<{
    entry: MealPlanEntry;
    recipe: RecipeRecord;
  } | null>(null);

  const dayEntries = useMemo(
    () =>
      data.mealPlans
        .filter((e) => e.dateKey === dateKey)
        .sort((a, b) => a.sortOrder - b.sortOrder),
    [data.mealPlans, dateKey],
  );

  const slotEntriesMap = useMemo(() => {
    const map = new Map<MealSlot, MealPlanEntry[]>();
    for (const s of MEAL_SLOTS_ORDER) map.set(s, []);
    for (const e of dayEntries) {
      map.get(e.slotRaw)?.push(e);
    }
    return map;
  }, [dayEntries]);

  const dailyTarget = useMemo(
    () => ({
      kcal: data.profile.dailyKcalTarget,
      proteinG: data.profile.dailyProteinTargetG,
      carbsG: data.profile.dailyCarbsTargetG,
      fatG: data.profile.dailyFatTargetG,
    }),
    [data.profile],
  );

  const budgets = useMemo(() => {
    const inputs = MEAL_SLOTS_ORDER.map((slot) => {
      const list = slotEntriesMap.get(slot) ?? [];
      const content = list.filter((e) => Boolean(e.recipeId || e.customTitle));
      const isSkipped = list.length > 0 && list.every((e) => e.isSkipped);
      const completed = content.filter((e) => e.isCompleted);
      const logged = completed.reduce(
        (acc, e) => addNutrition(acc, { kcal: e.kcal, proteinG: e.proteinG, carbsG: e.carbsG, fatG: e.fatG }),
        ZERO_NUTRITION,
      );
      return {
        slot,
        isSkipped,
        isCompleted: content.length > 0 && completed.length === content.length,
        loggedNutrition: logged,
      };
    });
    return allocateBudgets(dailyTarget, inputs);
  }, [slotEntriesMap, dailyTarget]);

  const completedTotal = useMemo(
    () =>
      dayEntries
        .filter((e) => e.isCompleted && !e.isSkipped)
        .reduce(
          (acc, e) => addNutrition(acc, { kcal: e.kcal, proteinG: e.proteinG, carbsG: e.carbsG, fatG: e.fatG }),
          ZERO_NUTRITION,
        ),
    [dayEntries],
  );

  const fastingStatus = useMemo(
    () =>
      computeFastingStatus(
        data.profile.fastingModeRaw,
        data.profile.eatingWindowStartMinute,
        data.profile.eatingWindowEndMinute,
      ),
    [data.profile],
  );

  const suggestedSkips = useMemo(
    () =>
      suggestedSkippedSlots(
        data.profile.fastingModeRaw,
        data.profile.eatingWindowStartMinute,
        data.profile.eatingWindowEndMinute,
      ),
    [data.profile],
  );

  const progressPct = Math.min(100, Math.round((completedTotal.kcal / Math.max(1, dailyTarget.kcal)) * 100));

  const handleToggleComplete = (entry: MealPlanEntry) => {
    if (entry.isCompleted) {
      const res = uncompletePlanEntry(entry.id);
      if (res) setToastOutcome(res);
    } else {
      const res = completePlanEntrySilently(entry.id, true);
      if (res) setToastOutcome(res);
    }
  };

  const filteredPickerRecipes = useMemo(() => {
    const q = pickerSearch.trim().toLowerCase();
    const counts = cookingCounts(data.recipes, data.mealPlans);
    return data.recipes.filter((r) => !q || r.title.toLowerCase().includes(q))
      .sort((a, b) => (counts.get(b.id) ?? 0) - (counts.get(a.id) ?? 0));
  }, [data.recipes, data.mealPlans, pickerSearch]);

  const filteredStaples = useMemo(() => {
    if (stapleCategory === "all") return STAPLE_FOOD_PRESETS;
    return STAPLE_FOOD_PRESETS.filter((p) => p.category === stapleCategory);
  }, [stapleCategory]);

  const parsedStapleGrams = useMemo(() => {
    const normalized = stapleGramsText.replace(/，|,/g, ".").trim();
    const num = Number(normalized);
    if (!Number.isFinite(num) || num <= 0) return 0;
    return Math.min(2000, num);
  }, [stapleGramsText]);

  const computedStapleNutrition = useMemo(
    () => calculateStapleNutrition(selectedStaple, parsedStapleGrams),
    [selectedStaple, parsedStapleGrams],
  );

  const openSlotPicker = (slot: MealSlot, mode: "recipe" | "staple" | "custom") => {
    const list = slotEntriesMap.get(slot) ?? [];
    const content = list.filter((e) => Boolean(e.recipeId || e.customTitle));
    const hasCompleted = content.some((e) => e.isCompleted);
    setPickerSlot(slot);
    setPickerMode(mode);
    setPickerSearch("");
    setStapleMarkCompleted(hasCompleted);
  };

  const pickerSlotRemainingKcal = useMemo(() => {
    if (!pickerSlot) return 0;
    const list = slotEntriesMap.get(pickerSlot) ?? [];
    const content = list.filter((e) => Boolean(e.recipeId || e.customTitle));
    const allDone = content.length > 0 && content.every((e) => e.isCompleted);
    if (content.length === 0 || allDone) return 0;
    const uncompletedKcal = content
      .filter((e) => !e.isCompleted)
      .reduce((sum, e) => sum + e.kcal, 0);
    const budget = budgets.find((b) => b.slot === pickerSlot);
    return Math.max(0, (budget?.allocatedBudget.kcal ?? 0) - uncompletedKcal);
  }, [pickerSlot, slotEntriesMap, budgets]);

  const budgetSuggestedGrams = useMemo(
    () => suggestedStapleGrams(selectedStaple, pickerSlotRemainingKcal),
    [selectedStaple, pickerSlotRemainingKcal],
  );

  const adjustStapleGrams = (delta: number) => {
    const base = parsedStapleGrams > 0 ? parsedStapleGrams : selectedStaple.defaultGrams;
    const next = Math.min(2000, Math.max(10, Math.round(base + delta)));
    setStapleGramsText(String(next));
  };

  const formatOneDec = (v: number) => (v % 1 === 0 ? String(Math.round(v)) : v.toFixed(1));

  return (
    <div className="space-y-4">
      {/* Header & Date Switcher */}
      <header className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-[26px] font-bold tracking-tight md:text-[28px]">膳食计划</h1>
          <p className="text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
            打卡餐次自动静默扣减精确库存，支持撤销与微调
          </p>
        </div>

        <div className="flex items-center gap-2">
          <div
            className="flex items-center gap-1 rounded-full px-1.5 py-1"
            style={{ backgroundColor: "var(--app-surface)", border: "1px solid var(--app-border-subtle)" }}
          >
            <button
              type="button"
              onClick={() => setDateKey((d) => shiftDateKey(d, -1))}
              className="flex h-7 w-7 items-center justify-center rounded-full hover:bg-black/5 cursor-pointer"
            >
              <ChevronLeft size={16} />
            </button>
            <button
              type="button"
              onClick={() => setDateKey(dateKeyForDate())}
              className="px-2.5 text-[13px] font-bold tabular-nums cursor-pointer"
            >
              {formatDateHeader(dateKey)}
            </button>
            <button
              type="button"
              onClick={() => setDateKey((d) => shiftDateKey(d, 1))}
              className="flex h-7 w-7 items-center justify-center rounded-full hover:bg-black/5 cursor-pointer"
            >
              <ChevronRight size={16} />
            </button>
          </div>

          <button
            type="button"
            onClick={() => setGoalSheetOpen(true)}
            className="fg-btn-surface inline-flex items-center gap-1.5 px-3 py-2 text-[13px] font-semibold cursor-pointer"
          >
            <Settings2 size={14} />
            <span>目标设置</span>
          </button>
        </div>
      </header>

      {/* Action Outcome Toast with Undo & Adjust */}
      {toastOutcome && (
        <div
          className="fg-secondary-card flex flex-wrap items-center justify-between gap-2.5"
          style={{ borderColor: "var(--app-accent)", backgroundColor: "var(--app-accent-soft)" }}
        >
          <span className="text-[13px] font-semibold" style={{ color: "var(--app-accent)" }}>
            {toastOutcome.summaryText}
          </span>
          <div className="flex items-center gap-2">
            {toastOutcome.canAdjust && toastOutcome.entryId && toastOutcome.recipeId && (
              <button
                type="button"
                onClick={() => {
                  const entry = data.mealPlans.find((e) => e.id === toastOutcome.entryId);
                  const recipe = data.recipes.find((r) => r.id === toastOutcome.recipeId);
                  if (entry && recipe) setAdjustingEntry({ entry, recipe });
                  setToastOutcome(null);
                }}
                className="fg-btn-surface inline-flex items-center gap-1 px-3 py-1 text-[12px] font-semibold cursor-pointer"
              >
                <SlidersHorizontal size={12} />
                <span>微调扣减</span>
              </button>
            )}
            {toastOutcome.canUndoComplete && toastOutcome.entryId && (
              <button
                type="button"
                onClick={() => {
                  const res = uncompletePlanEntry(toastOutcome.entryId!);
                  setToastOutcome(res);
                }}
                className="fg-btn-surface inline-flex items-center gap-1 px-3 py-1 text-[12px] font-semibold cursor-pointer"
              >
                <RotateCcw size={12} />
                <span>撤销</span>
              </button>
            )}
            <button
              type="button"
              onClick={() => setToastOutcome(null)}
              className="text-[12px] font-medium opacity-70 cursor-pointer"
            >
              关闭
            </button>
          </div>
        </div>
      )}

      {/* Top Overview Grid: Daily Budget + Fasting Card */}
      <div className="grid grid-cols-1 gap-3.5 lg:grid-cols-12">
        <section className="fg-zone-card space-y-3 lg:col-span-7">
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-2">
              <Flame size={18} style={{ color: "var(--app-accent)" }} />
              <span className="text-[16px] font-bold">今日热量与营养预算</span>
            </div>
            <span className="text-[13px] font-bold tabular-nums" style={{ color: "var(--app-accent)" }}>
              {Math.round(completedTotal.kcal)} / {Math.round(dailyTarget.kcal)} kcal
            </span>
          </div>

          <div className="h-2.5 w-full overflow-hidden rounded-full" style={{ backgroundColor: "var(--app-surface-secondary)" }}>
            <div
              className="h-full rounded-full transition-all duration-300"
              style={{
                width: `${progressPct}%`,
                backgroundColor:
                  completedTotal.kcal > dailyTarget.kcal ? "var(--status-urgent)" : "var(--app-accent)",
              }}
            />
          </div>

          <div className="grid grid-cols-4 gap-2">
            <MacroMetricChip
              label="剩余热量"
              value={Math.max(0, dailyTarget.kcal - completedTotal.kcal)}
              unit="kcal"
              color="var(--app-accent)"
            />
            <MacroMetricChip label="已摄蛋白" value={completedTotal.proteinG} unit={`/${Math.round(dailyTarget.proteinG)}g`} color="var(--zone-chilled)" />
            <MacroMetricChip label="已摄碳水" value={completedTotal.carbsG} unit={`/${Math.round(dailyTarget.carbsG)}g`} color="var(--status-soon)" />
            <MacroMetricChip label="已摄脂肪" value={completedTotal.fatG} unit={`/${Math.round(dailyTarget.fatG)}g`} color="var(--status-urgent)" />
          </div>
        </section>

        <section className="fg-zone-card flex flex-col justify-between space-y-3 lg:col-span-5">
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-2">
              <Timer size={18} style={{ color: fastingStatus.isEatingWindow ? "var(--status-fresh)" : "var(--status-soon)" }} />
              <span className="text-[16px] font-bold">{fastingStatus.statusTitle}</span>
            </div>
            <span className="rounded-full px-2.5 py-0.5 text-[11px] font-semibold tabular-nums" style={{ backgroundColor: "var(--app-surface-secondary)" }}>
              {fastingStatus.mode === "none" ? "常规模式" : fastingStatus.windowRangeText}
            </span>
          </div>
          <div className="space-y-2">
            <div className="text-[13px] font-medium" style={{ color: "var(--app-text-secondary)" }}>
              {fastingStatus.countdownText}
            </div>
            <div className="h-2 w-full overflow-hidden rounded-full" style={{ backgroundColor: "var(--app-surface-secondary)" }}>
              <div
                className="h-full rounded-full transition-all"
                style={{
                  width: `${Math.round(fastingStatus.progressRatio * 100)}%`,
                  backgroundColor: fastingStatus.isEatingWindow ? "var(--status-fresh)" : "var(--status-soon)",
                }}
              />
            </div>
          </div>

          {suggestedSkips.size > 0 && (
            <div className="flex items-center justify-between rounded-[12px] px-3 py-2 text-[12px]" style={{ backgroundColor: "var(--app-surface-secondary)" }}>
              <span style={{ color: "var(--app-text-secondary)" }}>
                断食窗口外建议跳过：{Array.from(suggestedSkips).map((s) => MEAL_SLOT_META[s].title).join("、")}
              </span>
              <button
                type="button"
                onClick={() => {
                  suggestedSkips.forEach((s) => setPlanSlotSkippedWithRollback(dateKey, s, true));
                }}
                className="font-bold cursor-pointer"
                style={{ color: "var(--app-accent)" }}
              >
                一键应用
              </button>
            </div>
          )}
        </section>
      </div>

      {/* 4 Meal Slot Cards */}
      <div className="grid grid-cols-1 gap-3.5 md:grid-cols-2">
        {MEAL_SLOTS_ORDER.map((slot) => {
          const list = slotEntriesMap.get(slot) ?? [];
          const content = list.filter((e) => Boolean(e.recipeId || e.customTitle));
          const isSkipped = list.length > 0 && list.every((e) => e.isSkipped);
          const budget = budgets.find((b) => b.slot === slot);
          return (
            <section key={slot} className="fg-zone-card flex flex-col justify-between space-y-3">
              <div className="flex items-center justify-between gap-2">
                <div>
                  <h2 className="text-[17px] font-bold">{MEAL_SLOT_META[slot].title}</h2>
                  <p className="text-[11px] tabular-nums" style={{ color: "var(--app-text-secondary)" }}>
                    {isSkipped
                      ? "本餐已跳过，热量已重新分配至其他餐次"
                      : `建议预算约 ${Math.round(budget?.allocatedBudget.kcal ?? 0)} kcal · 蛋白 ${Math.round(budget?.allocatedBudget.proteinG ?? 0)}g`}
                  </p>
                </div>
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    onClick={() => {
                      const res = setPlanSlotSkippedWithRollback(dateKey, slot, !isSkipped);
                      if (res) setToastOutcome(res);
                    }}
                    className="fg-btn-surface inline-flex items-center gap-1 px-2.5 py-1.5 text-[11px] font-semibold cursor-pointer"
                  >
                    <SkipForward size={12} />
                    <span>{isSkipped ? "恢复本餐" : "不吃跳过"}</span>
                  </button>
                  {!isSkipped && (
                    <>
                      <button
                        type="button"
                        onClick={() => openSlotPicker(slot, "staple")}
                        className="fg-btn-surface inline-flex items-center gap-1 px-2.5 py-1.5 text-[11px] font-semibold cursor-pointer"
                      >
                        <Plus size={12} />
                        <span>主食</span>
                      </button>
                      <button
                        type="button"
                        onClick={() => openSlotPicker(slot, "recipe")}
                        className="fg-btn-soft inline-flex items-center gap-1 px-2.5 py-1.5 text-[11px] font-semibold cursor-pointer"
                      >
                        <Plus size={13} />
                        <span>加菜</span>
                      </button>
                    </>
                  )}
                </div>
              </div>

              {isSkipped ? (
                <div className="fg-tile py-4 text-center text-[12px]" style={{ color: "var(--app-text-tertiary)" }}>
                  已标记跳过本餐
                </div>
              ) : content.length === 0 ? (
                <div
                  className="flex flex-col items-center justify-center gap-2.5 rounded-[16px] border border-dashed px-3 py-4"
                  style={{ borderColor: "var(--app-border-subtle)" }}
                >
                  <span className="text-[12px]" style={{ color: "var(--app-text-tertiary)" }}>
                    暂未安排餐食，可挑选菜谱或快捷加入主食
                  </span>
                  <div className="flex flex-wrap items-center justify-center gap-2">
                    <button
                      type="button"
                      onClick={() => openSlotPicker(slot, "recipe")}
                      className="fg-btn-soft inline-flex items-center gap-1 px-3 py-1.5 text-[12px] font-semibold cursor-pointer"
                    >
                      <Plus size={13} />
                      <span>安排菜谱</span>
                    </button>
                    <button
                      type="button"
                      onClick={() => openSlotPicker(slot, "staple")}
                      className="fg-btn-surface inline-flex items-center gap-1 px-3 py-1.5 text-[12px] font-semibold cursor-pointer"
                    >
                      <Plus size={13} />
                      <span>加米饭 / 主食</span>
                    </button>
                  </div>
                </div>
              ) : (
                <div className="space-y-2">
                  {content.map((entry) => {
                    const recipe = entry.recipeId
                      ? data.recipes.find((r) => r.id === entry.recipeId) ?? null
                      : null;
                    const displayTitle = recipe?.title ?? entry.customTitle ?? "自定义餐食";
                    return (
                      <div key={entry.id} className="fg-tile flex items-center justify-between gap-2.5 p-3">
                        <button
                          type="button"
                          onClick={() => handleToggleComplete(entry)}
                          className="flex min-w-0 flex-1 items-center gap-2.5 text-left cursor-pointer"
                        >
                          {entry.isCompleted ? (
                            <CheckCircle2 size={20} style={{ color: "var(--status-fresh)" }} className="shrink-0" />
                          ) : (
                            <Circle size={20} style={{ color: "var(--app-text-tertiary)" }} className="shrink-0" />
                          )}
                          <div className="min-w-0">
                            <div className={`truncate text-[14px] font-bold ${entry.isCompleted ? "line-through opacity-65" : ""}`}>
                              {displayTitle}
                              {entry.recipeId && entry.servings !== 1 && (
                                <span className="ml-1 text-[11px] font-semibold" style={{ color: "var(--app-accent)" }}>
                                  ×{entry.servings}份
                                </span>
                              )}
                            </div>
                            <div className="text-[11px] tabular-nums" style={{ color: "var(--app-text-secondary)" }}>
                              {Math.round(entry.kcal)} kcal · 蛋 {Math.round(entry.proteinG)}g · 碳 {Math.round(entry.carbsG)}g · 脂 {Math.round(entry.fatG)}g
                              {entry.inventoryDeducted ? ` · 已扣 ${entry.deductionSnapshot.length} 项库存` : ""}
                            </div>
                          </div>
                        </button>
                        <div className="flex shrink-0 items-center gap-1">
                          {entry.isCompleted && recipe && (
                            <button
                              type="button"
                              title="微调库存扣减"
                              onClick={() => setAdjustingEntry({ entry, recipe })}
                              className="flex h-7 w-7 items-center justify-center rounded-full bg-[var(--app-surface)] cursor-pointer"
                            >
                              <SlidersHorizontal size={12} />
                            </button>
                          )}
                          <button
                            type="button"
                            title="移除"
                            onClick={() => {
                              const res = removePlanEntryWithRollback(entry.id);
                              if (res) setToastOutcome(res);
                            }}
                            className="flex h-7 w-7 items-center justify-center rounded-full cursor-pointer"
                            style={{ color: "var(--status-urgent)" }}
                          >
                            <Trash2 size={13} />
                          </button>
                        </div>
                      </div>
                    );
                  })}
                </div>
              )}
            </section>
          );
        })}
      </div>

      {/* Add Dish / Staple / Custom Meal Modal */}
      <ModalSheet
        open={pickerSlot !== null}
        onClose={() => setPickerSlot(null)}
        title={pickerSlot ? `安排${MEAL_SLOT_META[pickerSlot].title}` : "安排餐食"}
        headerRight={
          <div className="flex flex-wrap gap-1.5">
            <SelectableCapsuleChip title="菜谱库" selected={pickerMode === "recipe"} onClick={() => setPickerMode("recipe")} />
            <SelectableCapsuleChip title="米饭/主食" selected={pickerMode === "staple"} onClick={() => setPickerMode("staple")} />
            <SelectableCapsuleChip title="自定义" selected={pickerMode === "custom"} onClick={() => setPickerMode("custom")} />
          </div>
        }
      >
        {pickerMode === "recipe" ? (
          <div className="space-y-3">
            <input
              type="text"
              placeholder="搜索菜谱名称…"
              value={pickerSearch}
              onChange={(e) => setPickerSearch(e.target.value)}
              className="w-full rounded-[12px] px-3.5 py-2 text-[14px] outline-none"
              style={{ backgroundColor: "var(--app-surface)" }}
            />
            <div className="space-y-2">
              {filteredPickerRecipes.map((r) => (
                <div key={r.id} className="fg-compact-card flex items-center justify-between gap-2">
                  <div className="min-w-0">
                    <div className="truncate text-[14px] font-bold">{r.title}</div>
                    <div className="text-[11px] tabular-nums" style={{ color: "var(--app-text-secondary)" }}>
                      {Math.round(r.perServingKcal)} kcal · 蛋白 {Math.round(r.perServingProteinG)}g · {r.prepMinutes} 分钟
                    </div>
                  </div>
                  <button
                    type="button"
                    onClick={() => {
                      if (!pickerSlot) return;
                      const res = assignRecipeToPlan({
                        dateKey,
                        slot: pickerSlot,
                        recipe: r,
                        servings: r.baseServings,
                        markCompleted: false,
                        deductInventory: false,
                      });
                      setToastOutcome(res);
                      setPickerSlot(null);
                    }}
                    className="fg-btn-accent shrink-0 px-3.5 py-1.5 text-[12px] font-semibold cursor-pointer"
                  >
                    排入
                  </button>
                </div>
              ))}
            </div>
          </div>
        ) : pickerMode === "staple" ? (
          <div className="space-y-3.5">
            {/* Selected staple & custom gram calculator */}
            <div className="fg-compact-card space-y-3">
              <div className="flex items-start justify-between gap-2">
                <div className="min-w-0">
                  <div className="truncate text-[16px] font-bold">
                    {formatStapleMealTitle(selectedStaple.name, parsedStapleGrams)}
                  </div>
                  <div className="text-[11px]" style={{ color: "var(--app-text-secondary)" }}>
                    {selectedStaple.subtitle} · 每100g {Math.round(selectedStaple.kcalPer100g)} kcal
                  </div>
                </div>
                <div className="shrink-0 text-[20px] font-extrabold tabular-nums" style={{ color: "var(--app-accent)" }}>
                  {Math.round(computedStapleNutrition.kcal)} <span className="text-[12px] font-semibold">kcal</span>
                </div>
              </div>

              {/* Custom gram input + +/- adjusters */}
              <div className="flex items-center gap-1.5">
                {[-50, -10].map((d) => (
                  <button
                    key={d}
                    type="button"
                    onClick={() => adjustStapleGrams(d)}
                    className="fg-btn-surface shrink-0 px-2.5 py-2 text-[12px] font-bold tabular-nums cursor-pointer"
                  >
                    {d}
                  </button>
                ))}
                <div
                  className="flex min-w-0 flex-1 items-center justify-center gap-1 rounded-[12px] px-3 py-1.5"
                  style={{ backgroundColor: "var(--app-surface-secondary)" }}
                >
                  <input
                    type="number"
                    min={1}
                    max={2000}
                    step={5}
                    value={stapleGramsText}
                    onChange={(e) => setStapleGramsText(e.target.value)}
                    aria-label="自定义克数"
                    className="w-full bg-transparent text-center text-[16px] font-extrabold tabular-nums outline-none"
                  />
                  <span className="text-[13px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>g</span>
                </div>
                {[10, 50].map((d) => (
                  <button
                    key={d}
                    type="button"
                    onClick={() => adjustStapleGrams(d)}
                    className="fg-btn-surface shrink-0 px-2.5 py-2 text-[12px] font-bold tabular-nums cursor-pointer"
                  >
                    +{d}
                  </button>
                ))}
              </div>

              {/* Quick gram presets + remaining meal budget pill */}
              <div className="flex flex-wrap gap-1.5">
                {selectedStaple.quickGrams.map((g) => {
                  const active = Math.abs(parsedStapleGrams - g) < 0.01;
                  return (
                    <button
                      key={g}
                      type="button"
                      onClick={() => setStapleGramsText(String(g))}
                      className={`rounded-full px-3 py-1 text-[12px] font-semibold tabular-nums transition-colors cursor-pointer ${
                        active ? "fg-btn-accent" : "fg-btn-surface"
                      }`}
                    >
                      {g}g
                    </button>
                  );
                })}
                {budgetSuggestedGrams !== null && (
                  <button
                    type="button"
                    onClick={() => setStapleGramsText(String(budgetSuggestedGrams))}
                    className="fg-btn-soft rounded-full px-3 py-1 text-[12px] font-semibold tabular-nums cursor-pointer"
                  >
                    补齐本餐余量 {budgetSuggestedGrams}g
                  </button>
                )}
              </div>

              {/* Live macro metrics */}
              <div className="grid grid-cols-3 gap-2">
                {[
                  { label: "蛋白质", value: computedStapleNutrition.proteinG, color: "var(--app-accent)" },
                  { label: "碳水", value: computedStapleNutrition.carbsG, color: "var(--zone-chilled)" },
                  { label: "脂肪", value: computedStapleNutrition.fatG, color: "var(--status-soon)" },
                ].map((m) => (
                  <div
                    key={m.label}
                    className="rounded-[12px] px-2.5 py-2"
                    style={{ backgroundColor: "var(--app-surface-secondary)" }}
                  >
                    <div className="text-[10px]" style={{ color: "var(--app-text-secondary)" }}>{m.label}</div>
                    <div className="text-[14px] font-bold tabular-nums" style={{ color: m.color }}>
                      {formatOneDec(m.value)}g
                    </div>
                  </div>
                ))}
              </div>

              <label className="flex items-center justify-between gap-2 text-[13px] font-medium cursor-pointer">
                <span>直接标记已食用</span>
                <input
                  type="checkbox"
                  checked={stapleMarkCompleted}
                  onChange={(e) => setStapleMarkCompleted(e.target.checked)}
                  className="h-4 w-4 accent-[var(--app-accent)] cursor-pointer"
                />
              </label>

              <button
                type="button"
                disabled={parsedStapleGrams <= 0}
                onClick={() => {
                  if (!pickerSlot || parsedStapleGrams <= 0) return;
                  const res = assignCustomMealToPlan({
                    dateKey,
                    slot: pickerSlot,
                    title: formatStapleMealTitle(selectedStaple.name, parsedStapleGrams),
                    nutrition: computedStapleNutrition,
                    markCompleted: stapleMarkCompleted,
                  });
                  setToastOutcome(res);
                  setPickerSlot(null);
                }}
                className="fg-btn-accent w-full py-2.5 text-[14px] font-semibold cursor-pointer disabled:opacity-45"
              >
                {pickerSlot
                  ? `加入${MEAL_SLOT_META[pickerSlot].title} · ${formatStapleMealTitle(selectedStaple.name, parsedStapleGrams)}`
                  : "加入本餐"}
              </button>
            </div>

            {/* Staple category filter */}
            <div className="flex flex-wrap gap-1.5">
              <SelectableCapsuleChip
                title="全部主食"
                selected={stapleCategory === "all"}
                onClick={() => setStapleCategory("all")}
              />
              {STAPLE_CATEGORIES_ORDER.map((cat) => (
                <SelectableCapsuleChip
                  key={cat}
                  title={STAPLE_CATEGORY_META[cat].title}
                  selected={stapleCategory === cat}
                  onClick={() => setStapleCategory(cat)}
                />
              ))}
            </div>

            {/* Staple presets grid */}
            <div className="grid grid-cols-2 gap-2">
              {filteredStaples.map((preset) => {
                const isSelected = preset.id === selectedStaple.id;
                return (
                  <button
                    key={preset.id}
                    type="button"
                    onClick={() => {
                      setSelectedStaple(preset);
                      setStapleGramsText(String(preset.defaultGrams));
                    }}
                    className="rounded-[14px] border p-2.5 text-left transition-colors cursor-pointer"
                    style={{
                      backgroundColor: isSelected ? "var(--app-accent-soft)" : "var(--app-surface)",
                      borderColor: isSelected ? "var(--app-accent)" : "var(--app-border-subtle)",
                    }}
                  >
                    <div className="flex items-center justify-between gap-1">
                      <span className="truncate text-[13px] font-bold">{preset.name}</span>
                      {isSelected && <CheckCircle2 size={14} style={{ color: "var(--app-accent)" }} className="shrink-0" />}
                    </div>
                    <div className="mt-0.5 truncate text-[10px]" style={{ color: "var(--app-text-secondary)" }}>
                      {preset.subtitle}
                    </div>
                    <div
                      className="mt-1 truncate text-[11px] font-semibold tabular-nums"
                      style={{ color: isSelected ? "var(--app-accent)" : "var(--app-text-secondary)" }}
                    >
                      {Math.round(preset.kcalPer100g)} kcal · 碳 {formatOneDec(preset.carbsPer100g)}g / 100g
                    </div>
                  </button>
                );
              })}
            </div>
          </div>
        ) : (
          <div className="space-y-3">
            <input
              type="text"
              placeholder="例如：公司食堂鸡腿饭、拿铁咖啡"
              value={customTitle}
              onChange={(e) => setCustomTitle(e.target.value)}
              className="w-full rounded-[12px] px-3.5 py-2.5 text-[14px] outline-none"
              style={{ backgroundColor: "var(--app-surface)" }}
            />
            <div className="grid grid-cols-4 gap-2">
              {[
                { label: "热量 kcal", val: customKcal, set: setCustomKcal },
                { label: "蛋白 g", val: customP, set: setCustomP },
                { label: "碳水 g", val: customC, set: setCustomC },
                { label: "脂肪 g", val: customF, set: setCustomF },
              ].map((f) => (
                <div key={f.label}>
                  <label className="mb-1 block text-[10px]" style={{ color: "var(--app-text-secondary)" }}>{f.label}</label>
                  <input
                    type="number"
                    value={f.val}
                    onChange={(e) => f.set(e.target.value)}
                    className="w-full rounded-[10px] px-2.5 py-1.5 text-[13px] font-bold tabular-nums outline-none"
                    style={{ backgroundColor: "var(--app-surface)" }}
                  />
                </div>
              ))}
            </div>
            <button
              type="button"
              disabled={!customTitle.trim()}
              onClick={() => {
                if (!pickerSlot || !customTitle.trim()) return;
                const res = assignCustomMealToPlan({
                  dateKey,
                  slot: pickerSlot,
                  title: customTitle.trim(),
                  nutrition: {
                    kcal: Number(customKcal) || 0,
                    proteinG: Number(customP) || 0,
                    carbsG: Number(customC) || 0,
                    fatG: Number(customF) || 0,
                  },
                  markCompleted: true,
                });
                setToastOutcome(res);
                setCustomTitle("");
                setPickerSlot(null);
              }}
              className="fg-btn-accent w-full py-2.5 text-[14px] font-semibold cursor-pointer"
            >
              记录并打卡完成
            </button>
          </div>
        )}
      </ModalSheet>

      <NutritionGoalSheet open={goalSheetOpen} onClose={() => setGoalSheetOpen(false)} />

      <DeductionConfirmSheet
        open={adjustingEntry !== null}
        onClose={() => setAdjustingEntry(null)}
        recipe={adjustingEntry?.recipe ?? null}
        initialServings={adjustingEntry?.entry.servings}
        initialDateKey={adjustingEntry?.entry.dateKey}
        initialSlot={adjustingEntry?.entry.slotRaw}
        targetEntryId={adjustingEntry?.entry.id}
        existingSnapshot={adjustingEntry?.entry.deductionSnapshot ?? []}
        onConfirmed={(msg) =>
          setToastOutcome({
            entryId: adjustingEntry?.entry.id ?? null,
            recipeId: adjustingEntry?.recipe.id ?? null,
            dateKey,
            slot: adjustingEntry?.entry.slotRaw ?? "lunch",
            servings: adjustingEntry?.entry.servings ?? 1,
            deductedItemsCount: 0,
            restoredItemsCount: 0,
            skippedManualCount: 0,
            summaryText: msg,
            canAdjust: false,
            canUndoComplete: false,
          })
        }
      />
    </div>
  );
}
