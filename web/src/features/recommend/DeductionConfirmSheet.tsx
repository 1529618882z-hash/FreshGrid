import React, { useEffect, useState } from "react";
import { Check, Minus, Plus } from "lucide-react";
import { ModalSheet, SelectableCapsuleChip } from "../../components/CommonUI";
import { useFreshGrid } from "../../data/store";
import { DeductionCandidate } from "../../domain/recipeMatcher";
import {
  dateKeyForDate,
  FUZZY_META,
  FuzzyRemainingLevel,
  MEAL_SLOT_META,
  MEAL_SLOTS_ORDER,
  MealSlot,
  RecipeRecord,
  UNIT_META,
} from "../../domain/types";

export function DeductionConfirmSheet({
  open,
  onClose,
  recipe,
  initialServings,
  initialDateKey,
  initialSlot,
  targetEntryId,
  existingSnapshot = [],
  onConfirmed,
}: {
  open: boolean;
  onClose: () => void;
  recipe: RecipeRecord | null;
  initialServings?: number;
  initialDateKey?: string;
  initialSlot?: MealSlot;
  targetEntryId?: string | null;
  existingSnapshot?: Parameters<ReturnType<typeof useFreshGrid>["buildAdjustmentCandidatesForEntry"]>[2];
  onConfirmed?: (summary: string) => void;
}) {
  const { buildAdjustmentCandidatesForEntry, completeRecipeWithSheet } = useFreshGrid();
  const [servings, setServings] = useState(1);
  const [logToPlan, setLogToPlan] = useState(true);
  const [slot, setSlot] = useState<MealSlot>("lunch");
  const [dateKey, setDateKey] = useState(dateKeyForDate());
  const [candidates, setCandidates] = useState<DeductionCandidate[]>([]);

  useEffect(() => {
    if (!open || !recipe) return;
    const srv = initialServings ?? recipe.baseServings;
    setServings(srv);
    setDateKey(initialDateKey ?? dateKeyForDate());
    setSlot(initialSlot ?? (new Date().getHours() < 10 ? "breakfast" : new Date().getHours() < 15 ? "lunch" : "dinner"));
    setLogToPlan(true);
    setCandidates(buildAdjustmentCandidatesForEntry(recipe, srv, existingSnapshot));
  }, [open, recipe, initialServings, initialDateKey, initialSlot, existingSnapshot, buildAdjustmentCandidatesForEntry]);

  if (!recipe) return null;

  const updateServings = (next: number) => {
    const clamped = Math.max(0.5, Math.round(next * 2) / 2);
    setServings(clamped);
    setCandidates(buildAdjustmentCandidatesForEntry(recipe, clamped, existingSnapshot));
  };

  const handleConfirm = () => {
    const outcome = completeRecipeWithSheet({
      recipe,
      dateKey,
      slot,
      targetEntryId: targetEntryId ?? null,
      loggedServings: servings,
      logToPlan,
      candidates,
    });
    onConfirmed?.(outcome.summaryText);
    onClose();
  };

  return (
    <ModalSheet
      open={open}
      onClose={onClose}
      title={`确认扣减库存 · ${recipe.title}`}
      subtitle="常备水冰项已自动排除，仅扣减勾选的在库食材"
      footer={
        <div className="flex items-center justify-end gap-2">
          <button type="button" onClick={onClose} className="fg-btn-surface px-4 py-2 text-[14px] font-medium cursor-pointer">
            取消
          </button>
          <button type="button" onClick={handleConfirm} className="fg-btn-accent px-5 py-2 text-[14px] font-semibold cursor-pointer">
            确认完成并扣减
          </button>
        </div>
      }
    >
      <div className="space-y-4">
        {/* Servings & Meal Plan Link */}
        <section className="fg-secondary-card space-y-3">
          <div className="flex items-center justify-between">
            <span className="text-[13px] font-bold">实际制作份数</span>
            <div className="flex items-center gap-2.5">
              <button
                type="button"
                onClick={() => updateServings(servings - 0.5)}
                className="fg-btn-surface flex h-8 w-8 items-center justify-center cursor-pointer"
              >
                <Minus size={15} />
              </button>
              <span className="min-w-[48px] text-center text-[15px] font-bold tabular-nums">{servings} 份</span>
              <button
                type="button"
                onClick={() => updateServings(servings + 0.5)}
                className="fg-btn-surface flex h-8 w-8 items-center justify-center cursor-pointer"
              >
                <Plus size={15} />
              </button>
            </div>
          </div>

          <div className="flex items-center justify-between border-t pt-2.5" style={{ borderColor: "var(--app-border-subtle)" }}>
            <label className="inline-flex items-center gap-2 text-[13px] font-medium cursor-pointer">
              <input
                type="checkbox"
                checked={logToPlan}
                onChange={(e) => setLogToPlan(e.target.checked)}
                className="h-4 w-4 accent-[var(--app-accent)]"
              />
              <span>同步记入当日膳食计划并打卡完成</span>
            </label>
          </div>

          {logToPlan && (
            <div className="flex flex-wrap gap-1.5">
              {MEAL_SLOTS_ORDER.map((s) => (
                <SelectableCapsuleChip
                  key={s}
                  title={MEAL_SLOT_META[s].title}
                  selected={slot === s}
                  onClick={() => setSlot(s)}
                />
              ))}
            </div>
          )}
        </section>

        {/* Deduction Candidates */}
        <section className="space-y-2">
          <div className="flex items-center justify-between px-1">
            <span className="text-[13px] font-bold">匹配到的在库食材（{candidates.length}）</span>
            <span className="text-[11px]" style={{ color: "var(--app-text-secondary)" }}>
              勾选并可微调扣减量
            </span>
          </div>

          {candidates.length === 0 ? (
            <div className="fg-secondary-card py-6 text-center text-[13px]" style={{ color: "var(--app-text-secondary)" }}>
              冰箱中暂无匹配到可扣减的在库食材，可直接记录完成。
            </div>
          ) : (
            candidates.map((cand, idx) => (
              <div key={cand.itemId} className="fg-compact-card space-y-2.5">
                <div
                  className="flex items-center justify-between gap-2 cursor-pointer"
                  onClick={() =>
                    setCandidates((prev) =>
                      prev.map((c, i) => (i === idx ? { ...c, isSelected: !c.isSelected } : c)),
                    )
                  }
                >
                  <div className="flex items-center gap-2.5 min-w-0">
                    <div
                      className="flex h-5 w-5 shrink-0 items-center justify-center rounded-full"
                      style={
                        cand.isSelected
                          ? { backgroundColor: "var(--app-accent)", color: "#ffffff" }
                          : { border: "1.5px solid var(--app-text-tertiary)" }
                      }
                    >
                      {cand.isSelected && <Check size={12} strokeWidth={3} />}
                    </div>
                    <div className="min-w-0">
                      <div className="truncate text-[14px] font-bold">{cand.itemName}</div>
                      <div className="text-[11px]" style={{ color: "var(--app-text-secondary)" }}>
                        菜谱用量：{cand.ingredientName} {cand.recipeAmountText}
                        {cand.isSubstituteMatch ? " · 同类替代" : cand.isFlexibleMatch ? " · 细类命中" : ""}
                        {cand.isUnitMismatch ? " · 单位需手动确认" : ""}
                      </div>
                    </div>
                  </div>
                </div>

                {cand.isSelected && (
                  <div className="pl-7">
                    {cand.measureMode === "exact" && (
                      <div className="flex items-center justify-between gap-2">
                        <span className="text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
                          当前 {cand.currentQuantity}
                          {UNIT_META[cand.unit].symbol}，扣减：
                        </span>
                        <div className="flex items-center gap-1.5">
                          <input
                            type="number"
                            step="any"
                            value={cand.suggestedDeduction}
                            onChange={(e) => {
                              const val = Math.max(0, Math.min(cand.currentQuantity, Number(e.target.value) || 0));
                              setCandidates((prev) =>
                                prev.map((c, i) => (i === idx ? { ...c, suggestedDeduction: val } : c)),
                              );
                            }}
                            className="w-24 rounded-[10px] px-2.5 py-1 text-right text-[13px] font-bold tabular-nums outline-none"
                            style={{ backgroundColor: "var(--app-surface-secondary)" }}
                          />
                          <span className="text-[12px] font-semibold">{UNIT_META[cand.unit].symbol}</span>
                        </div>
                      </div>
                    )}

                    {cand.measureMode === "fuzzyLevel" && (
                      <div className="flex flex-wrap items-center gap-1.5">
                        <span className="text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
                          扣减后变为：
                        </span>
                        {(["full", "half", "low", "empty"] as FuzzyRemainingLevel[]).map((lvl) => (
                          <SelectableCapsuleChip
                            key={lvl}
                            title={FUZZY_META[lvl].title}
                            selected={cand.targetFuzzyLevel === lvl}
                            onClick={() =>
                              setCandidates((prev) =>
                                prev.map((c, i) => (i === idx ? { ...c, targetFuzzyLevel: lvl } : c)),
                              )
                            }
                          />
                        ))}
                      </div>
                    )}

                    {cand.measureMode === "percentage" && (
                      <div className="flex items-center gap-3">
                        <input
                          type="range"
                          min={0}
                          max={cand.currentPercent}
                          step={5}
                          value={cand.targetPercent}
                          onChange={(e) => {
                            const val = Number(e.target.value);
                            setCandidates((prev) =>
                              prev.map((c, i) => (i === idx ? { ...c, targetPercent: val } : c)),
                            );
                          }}
                          className="flex-1 accent-[var(--app-accent)]"
                        />
                        <span className="text-[12px] font-bold tabular-nums">剩 {cand.targetPercent}%</span>
                      </div>
                    )}
                  </div>
                )}
              </div>
            ))
          )}
        </section>
      </div>
    </ModalSheet>
  );
}
