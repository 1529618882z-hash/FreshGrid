import React, { useState } from "react";
import { Filter, Loader2, Settings, Sparkles } from "lucide-react";
import { ModalSheet, SelectableCapsuleChip } from "../../components/CommonUI";
import { webAIService } from "../../data/aiClient";
import { useFreshGrid } from "../../data/store";
import {
  DIET_GOAL_TITLES,
  DietGoal,
  FlavorPreference,
  InventoryMatchStrategy,
  MealStyleFilter,
  RecipeRecord,
} from "../../domain/types";

export interface LocalDecisionFilter {
  flavor: FlavorPreference;
  goal: DietGoal | null;
  strategy: InventoryMatchStrategy;
  mealStyle: MealStyleFilter;
  maxPrepMinutes: number;
  restrictToOwnedCookware: boolean;
  pinnedCookwareCode: string | null;
}

const FLAVORS: FlavorPreference[] = ["不限", "清淡", "咸鲜", "酸辣", "重口"];
const GOALS: DietGoal[] = ["fatLoss", "balanced", "indulgent"];
const STRATEGIES: Array<{ id: InventoryMatchStrategy; label: string }> = [
  { id: "expiringFirst", label: "临期优先消耗" },
  { id: "highMatch", label: "高库存匹配" },
  { id: "randomNoInventory", label: "免库存随机灵感" },
];
const STYLES: MealStyleFilter[] = ["不限", "正餐烹饪", "速食混搭", "电饭煲一锅出", "免开火快手"];
const PREP_LIMITS: Array<{ mins: number; label: string }> = [
  { mins: 10, label: "10 分钟内" },
  { mins: 20, label: "20 分钟内" },
  { mins: 40, label: "40 分钟内" },
  { mins: 999, label: "不限时长" },
];

export function QuickDecisionSheet({
  open,
  onClose,
  onGenerated,
  onApplyLocalFilter,
}: {
  open: boolean;
  onClose: () => void;
  onGenerated: (recipes: RecipeRecord[]) => void;
  onApplyLocalFilter?: (filter: LocalDecisionFilter) => void;
}) {
  const { data, aiConfig, openCloudAISettings, todayRemainingNutritionBudget } = useFreshGrid();
  const [flavor, setFlavor] = useState<FlavorPreference>("不限");
  const [goal, setGoal] = useState<DietGoal | null>(null);
  const [strategy, setStrategy] = useState<InventoryMatchStrategy>("expiringFirst");
  const [mealStyle, setMealStyle] = useState<MealStyleFilter>("不限");
  const [maxPrepMinutes, setMaxPrepMinutes] = useState<number>(999);
  const [restrictToOwnedCookware, setRestrictToOwnedCookware] = useState<boolean>(false);
  const [pinnedCookwareCode, setPinnedCookwareCode] = useState<string | null>(null);
  const [servings, setServings] = useState<number>(data.profile.defaultServings);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const ownedCookware = data.cookware.filter((c) => c.isOwned);

  const handleGenerate = async () => {
    setLoading(true);
    setError(null);
    try {
      const ownedNames = ownedCookware
        .filter((c) => !pinnedCookwareCode || c.code === pinnedCookwareCode)
        .map((c) => c.name);
      const strategyLabel = STRATEGIES.find((s) => s.id === strategy)?.label ?? "临期优先消耗";
      const list = await webAIService.recommendRecipes(
        data.items,
        ownedNames,
        {
          flavor,
          goal: goal ? DIET_GOAL_TITLES[goal] : "不限",
          strategy: strategyLabel,
          mealStyle,
          servings,
        },
        todayRemainingNutritionBudget(),
      );
      onGenerated(list);
      onClose();
    } catch (err) {
      setError(err instanceof Error ? err.message : "AI 推荐生成失败");
    } finally {
      setLoading(false);
    }
  };

  return (
    <ModalSheet
      open={open}
      onClose={onClose}
      title="今天吃什么 · 决策与 AI 推荐"
      subtitle="支持按库存与厨具离线筛选，也可调用云端 AI 定制 3 道食谱"
      footer={
        <div className="flex flex-wrap items-center gap-2">
          {onApplyLocalFilter && (
            <button
              type="button"
              onClick={() => {
                onApplyLocalFilter({
                  flavor,
                  goal,
                  strategy,
                  mealStyle,
                  maxPrepMinutes,
                  restrictToOwnedCookware,
                  pinnedCookwareCode,
                });
                onClose();
              }}
              className="fg-btn-surface inline-flex flex-1 items-center justify-center gap-1.5 py-2.5 text-[14px] font-semibold cursor-pointer"
            >
              <Filter size={15} />
              <span>本地筛选菜谱</span>
            </button>
          )}
          <button
            type="button"
            disabled={loading || !aiConfig?.isConfigured}
            onClick={() => void handleGenerate()}
            className="fg-btn-accent inline-flex flex-1 items-center justify-center gap-1.5 py-2.5 text-[14px] font-semibold cursor-pointer"
          >
            {loading ? <Loader2 size={16} className="animate-spin" /> : <Sparkles size={16} />}
            <span>{loading ? "AI 生成中…" : "AI 灵感推荐"}</span>
          </button>
        </div>
      }
    >
      <div className="space-y-4">
        {!aiConfig?.isConfigured && (
          <div
            className="flex flex-wrap items-center justify-between gap-2 rounded-[14px] px-3.5 py-2.5 text-[12px]"
            style={{ backgroundColor: "var(--status-soon-soft)", color: "var(--status-soon)" }}
          >
            <span>手机端 API Key 仅存本机钥匙串，请先在云端配置一次 AI 接口密钥。</span>
            <button
              type="button"
              onClick={() => {
                onClose();
                openCloudAISettings();
              }}
              className="fg-btn-accent inline-flex items-center gap-1 px-3 py-1 text-[11px] font-semibold cursor-pointer"
            >
              <Settings size={12} />
              <span>立即配置 AI</span>
            </button>
          </div>
        )}

        <section className="fg-secondary-card space-y-2">
          <div className="text-[12px] font-bold" style={{ color: "var(--app-text-secondary)" }}>库存利用策略</div>
          <div className="flex flex-wrap gap-1.5">
            {STRATEGIES.map((s) => (
              <SelectableCapsuleChip key={s.id} title={s.label} selected={strategy === s.id} onClick={() => setStrategy(s.id)} />
            ))}
          </div>
        </section>

        <section className="fg-secondary-card space-y-2">
          <div className="text-[12px] font-bold" style={{ color: "var(--app-text-secondary)" }}>口味与饮食目标</div>
          <div className="flex flex-wrap gap-1.5">
            {FLAVORS.map((f) => (
              <SelectableCapsuleChip key={f} title={f} selected={flavor === f} onClick={() => setFlavor(f)} />
            ))}
          </div>
          <div className="flex flex-wrap gap-1.5 pt-1">
            <SelectableCapsuleChip title="不限目标" selected={goal === null} onClick={() => setGoal(null)} />
            {GOALS.map((g) => (
              <SelectableCapsuleChip key={g} title={DIET_GOAL_TITLES[g]} selected={goal === g} onClick={() => setGoal(g)} />
            ))}
          </div>
        </section>

        <section className="fg-secondary-card space-y-2">
          <div className="text-[12px] font-bold" style={{ color: "var(--app-text-secondary)" }}>烹饪时长上限与餐食形态</div>
          <div className="flex flex-wrap gap-1.5">
            {PREP_LIMITS.map((p) => (
              <SelectableCapsuleChip key={p.mins} title={p.label} selected={maxPrepMinutes === p.mins} onClick={() => setMaxPrepMinutes(p.mins)} />
            ))}
          </div>
          <div className="flex flex-wrap gap-1.5 pt-1">
            {STYLES.map((st) => (
              <SelectableCapsuleChip key={st} title={st} selected={mealStyle === st} onClick={() => setMealStyle(st)} />
            ))}
          </div>
        </section>

        <section className="fg-secondary-card space-y-2.5">
          <div className="flex items-center justify-between">
            <span className="text-[12px] font-bold" style={{ color: "var(--app-text-secondary)" }}>厨具约束与人数</span>
            <label className="inline-flex items-center gap-1.5 text-[12px] cursor-pointer">
              <input
                type="checkbox"
                checked={restrictToOwnedCookware}
                onChange={(e) => setRestrictToOwnedCookware(e.target.checked)}
                className="accent-[var(--app-accent)]"
              />
              <span>仅限已登记厨具</span>
            </label>
          </div>
          {ownedCookware.length > 0 && (
            <div className="flex flex-wrap gap-1.5">
              <SelectableCapsuleChip
                title="全部厨具"
                selected={pinnedCookwareCode === null}
                onClick={() => setPinnedCookwareCode(null)}
              />
              {ownedCookware.map((cw) => (
                <SelectableCapsuleChip
                  key={cw.id}
                  title={cw.name}
                  selected={pinnedCookwareCode === cw.code}
                  onClick={() => setPinnedCookwareCode(pinnedCookwareCode === cw.code ? null : cw.code)}
                />
              ))}
            </div>
          )}
          <div className="flex items-center gap-1.5 pt-1">
            {[1, 2, 3, 4].map((n) => (
              <SelectableCapsuleChip key={n} title={`${n} 人份`} selected={servings === n} onClick={() => setServings(n)} />
            ))}
          </div>
        </section>

        {error && (
          <div
            className="rounded-[12px] px-3.5 py-2.5 text-[13px]"
            style={{ backgroundColor: "var(--status-urgent-soft)", color: "var(--status-urgent)" }}
          >
            {error}
          </div>
        )}
      </div>
    </ModalSheet>
  );
}
