import React, { useEffect, useState } from "react";
import { Calculator } from "lucide-react";
import { ModalSheet, SelectableCapsuleChip } from "../../components/CommonUI";
import { useFreshGrid } from "../../data/store";
import { estimateDailyTarget } from "../../domain/nutritionBudgetCalculator";
import {
  DIET_GOAL_TITLES,
  DietGoal,
  FASTING_MODE_META,
  FastingMode,
  formatMinuteOfDay,
} from "../../domain/types";

function minuteFromTimeStr(val: string): number {
  const [h, m] = val.split(":").map(Number);
  return ((h || 0) % 24) * 60 + ((m || 0) % 60);
}

export function NutritionGoalSheet({
  open,
  onClose,
}: {
  open: boolean;
  onClose: () => void;
}) {
  const { data, updateProfile } = useFreshGrid();
  const [weightKg, setWeightKg] = useState(60);
  const [goal, setGoal] = useState<DietGoal>(data.profile.defaultGoalRaw);
  const [kcal, setKcal] = useState(data.profile.dailyKcalTarget);
  const [protein, setProtein] = useState(data.profile.dailyProteinTargetG);
  const [carbs, setCarbs] = useState(data.profile.dailyCarbsTargetG);
  const [fat, setFat] = useState(data.profile.dailyFatTargetG);
  const [fastingMode, setFastingMode] = useState<FastingMode>(data.profile.fastingModeRaw);
  const [startMin, setStartMin] = useState(data.profile.eatingWindowStartMinute);
  const [endMin, setEndMin] = useState(data.profile.eatingWindowEndMinute);

  useEffect(() => {
    if (!open) return;
    setGoal(data.profile.defaultGoalRaw);
    setKcal(Math.round(data.profile.dailyKcalTarget));
    setProtein(Math.round(data.profile.dailyProteinTargetG));
    setCarbs(Math.round(data.profile.dailyCarbsTargetG));
    setFat(Math.round(data.profile.dailyFatTargetG));
    setFastingMode(data.profile.fastingModeRaw);
    setStartMin(data.profile.eatingWindowStartMinute);
    setEndMin(data.profile.eatingWindowEndMinute);
  }, [open, data.profile]);

  const applyEstimate = () => {
    const est = estimateDailyTarget(weightKg, goal);
    setKcal(est.kcal);
    setProtein(est.proteinG);
    setCarbs(est.carbsG);
    setFat(est.fatG);
  };

  const changeFastingMode = (m: FastingMode) => {
    setFastingMode(m);
    const dur = FASTING_MODE_META[m].eatingWindowMinutes;
    if (dur) setEndMin((startMin + dur) % 1440);
  };

  const handleSave = () => {
    updateProfile({
      defaultGoalRaw: goal,
      dailyKcalTarget: Math.max(800, kcal),
      dailyProteinTargetG: Math.max(20, protein),
      dailyCarbsTargetG: Math.max(20, carbs),
      dailyFatTargetG: Math.max(15, fat),
      fastingModeRaw: fastingMode,
      eatingWindowStartMinute: startMin,
      eatingWindowEndMinute: endMin,
    });
    onClose();
  };

  return (
    <ModalSheet
      open={open}
      onClose={onClose}
      title="每日营养目标与断食窗口"
      subtitle="动态分配各餐热量预算并同步到 iOS 端"
      footer={
        <div className="flex justify-end gap-2">
          <button type="button" onClick={onClose} className="fg-btn-surface px-4 py-2 text-[14px] cursor-pointer">
            取消
          </button>
          <button type="button" onClick={handleSave} className="fg-btn-accent px-5 py-2 text-[14px] font-semibold cursor-pointer">
            保存目标
          </button>
        </div>
      }
    >
      <div className="space-y-4">
        <section className="fg-secondary-card space-y-3">
          <div className="text-[13px] font-bold">按体重与目标快速估算</div>
          <div className="flex flex-wrap items-center gap-2">
            {(["fatLoss", "balanced", "indulgent"] as DietGoal[]).map((g) => (
              <SelectableCapsuleChip
                key={g}
                title={DIET_GOAL_TITLES[g]}
                selected={goal === g}
                onClick={() => setGoal(g)}
              />
            ))}
          </div>
          <div className="flex items-center gap-2.5">
            <label className="text-[12px]" style={{ color: "var(--app-text-secondary)" }}>体重 (kg)</label>
            <input
              type="number"
              min={35}
              max={180}
              value={weightKg}
              onChange={(e) => setWeightKg(Number(e.target.value) || 60)}
              className="w-24 rounded-[10px] px-3 py-1.5 text-[14px] font-bold tabular-nums outline-none"
              style={{ backgroundColor: "var(--app-surface-secondary)" }}
            />
            <button
              type="button"
              onClick={applyEstimate}
              className="fg-btn-soft inline-flex items-center gap-1 px-3 py-1.5 text-[12px] font-semibold cursor-pointer"
            >
              <Calculator size={13} />
              <span>套用推荐值</span>
            </button>
          </div>
        </section>

        <section className="fg-secondary-card space-y-2.5">
          <div className="text-[13px] font-bold">每日摄入目标</div>
          <div className="grid grid-cols-2 gap-2.5 sm:grid-cols-4">
            {[
              { label: "热量 kcal", val: kcal, set: setKcal },
              { label: "蛋白质 g", val: protein, set: setProtein },
              { label: "碳水 g", val: carbs, set: setCarbs },
              { label: "脂肪 g", val: fat, set: setFat },
            ].map((f) => (
              <div key={f.label}>
                <label className="mb-1 block text-[11px]" style={{ color: "var(--app-text-secondary)" }}>{f.label}</label>
                <input
                  type="number"
                  value={f.val}
                  onChange={(e) => f.set(Number(e.target.value) || 0)}
                  className="w-full rounded-[10px] px-2.5 py-1.5 text-[14px] font-bold tabular-nums outline-none"
                  style={{ backgroundColor: "var(--app-surface-secondary)" }}
                />
              </div>
            ))}
          </div>
        </section>

        <section className="fg-secondary-card space-y-3">
          <div className="text-[13px] font-bold">轻断食进食窗口</div>
          <div className="flex flex-wrap gap-1.5">
            {(["none", "16:8", "18:6", "custom"] as FastingMode[]).map((m) => (
              <SelectableCapsuleChip
                key={m}
                title={FASTING_MODE_META[m].title}
                selected={fastingMode === m}
                onClick={() => changeFastingMode(m)}
              />
            ))}
          </div>
          {fastingMode !== "none" && (
            <div className="grid grid-cols-2 gap-3">
              <div>
                <label className="mb-1 block text-[11px]" style={{ color: "var(--app-text-secondary)" }}>开食时间</label>
                <input
                  type="time"
                  value={formatMinuteOfDay(startMin)}
                  onChange={(e) => {
                    const nextStart = minuteFromTimeStr(e.target.value);
                    setStartMin(nextStart);
                    const dur = FASTING_MODE_META[fastingMode].eatingWindowMinutes;
                    if (dur) setEndMin((nextStart + dur) % 1440);
                  }}
                  className="w-full rounded-[10px] px-3 py-1.5 text-[14px] font-semibold tabular-nums outline-none"
                  style={{ backgroundColor: "var(--app-surface-secondary)" }}
                />
              </div>
              <div>
                <label className="mb-1 block text-[11px]" style={{ color: "var(--app-text-secondary)" }}>封口时间</label>
                <input
                  type="time"
                  value={formatMinuteOfDay(endMin)}
                  onChange={(e) => {
                    setEndMin(minuteFromTimeStr(e.target.value));
                    setFastingMode("custom");
                  }}
                  className="w-full rounded-[10px] px-3 py-1.5 text-[14px] font-semibold tabular-nums outline-none"
                  style={{ backgroundColor: "var(--app-surface-secondary)" }}
                />
              </div>
            </div>
          )}
        </section>
      </div>
    </ModalSheet>
  );
}
