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
  const [pickerMode, setPickerMode] = useState<"recipe" | "custom">("recipe");
  const [pickerSearch, setPickerSearch] = useState("");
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
    if (!q) return data.recipes;
    return data.recipes.filter((r) => r.title.toLowerCase().includes(q));
  }, [data.recipes, pickerSearch]);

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
                    <button
                      type="button"
                      onClick={() => {
                        setPickerSlot(slot);
                        setPickerMode("recipe");
                        setPickerSearch("");
                      }}
                      className="fg-btn-soft inline-flex items-center gap-1 px-2.5 py-1.5 text-[11px] font-semibold cursor-pointer"
                    >
                      <Plus size={13} />
                      <span>加菜</span>
                    </button>
                  )}
                </div>
              </div>

              {isSkipped ? (
                <div className="fg-tile py-4 text-center text-[12px]" style={{ color: "var(--app-text-tertiary)" }}>
                  已标记跳过本餐
                </div>
              ) : content.length === 0 ? (
                <button
                  type="button"
                  onClick={() => {
                    setPickerSlot(slot);
                    setPickerMode("recipe");
                  }}
                  className="rounded-[16px] border border-dashed py-5 text-[12px] transition-opacity hover:opacity-80 cursor-pointer"
                  style={{ borderColor: "var(--app-border-subtle)", color: "var(--app-text-tertiary)" }}
                >
                  点击安排菜谱或记录外卖 / 自定义餐食
                </button>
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
                              {Math.round(entry.kcal)} kcal · 蛋白 {Math.round(entry.proteinG)}g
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

      {/* Add Dish / Custom Meal Modal */}
      <ModalSheet
        open={pickerSlot !== null}
        onClose={() => setPickerSlot(null)}
        title={pickerSlot ? `安排${MEAL_SLOT_META[pickerSlot].title}` : "安排餐食"}
        headerRight={
          <div className="flex gap-1.5">
            <SelectableCapsuleChip title="从菜谱库选" selected={pickerMode === "recipe"} onClick={() => setPickerMode("recipe")} />
            <SelectableCapsuleChip title="自定义记录" selected={pickerMode === "custom"} onClick={() => setPickerMode("custom")} />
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
