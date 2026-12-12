import React, { useState } from "react";
import { Loader2, Sparkles } from "lucide-react";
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

const FLAVORS: FlavorPreference[] = ["不限", "清淡", "咸鲜", "酸辣", "重口"];
const GOALS: DietGoal[] = ["fatLoss", "balanced", "indulgent"];
const STRATEGIES: Array<{ id: InventoryMatchStrategy; label: string }> = [
  { id: "expiringFirst", label: "临期优先消耗" },
  { id: "highMatch", label: "高库存匹配" },
  { id: "randomNoInventory", label: "免库存随机灵感" },
];
const STYLES: MealStyleFilter[] = ["不限", "正餐烹饪", "速食混搭", "电饭煲一锅出", "免开火快手"];

export function QuickDecisionSheet({
  open,
  onClose,
  onGenerated,
}: {
  open: boolean;
  onClose: () => void;
  onGenerated: (recipes: RecipeRecord[]) => void;
}) {
  const { data, aiConfig, todayRemainingNutritionBudget } = useFreshGrid();
  const [flavor, setFlavor] = useState<FlavorPreference>("不限");
  const [goal, setGoal] = useState<DietGoal>(data.profile.defaultGoalRaw);
  const [strategy, setStrategy] = useState<InventoryMatchStrategy>("expiringFirst");
  const [mealStyle, setMealStyle] = useState<MealStyleFilter>("不限");
  const [servings, setServings] = useState<number>(data.profile.defaultServings);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const handleGenerate = async () => {
    setLoading(true);
    setError(null);
    try {
      const ownedNames = data.cookware.filter((c) => c.isOwned).map((c) => c.name);
      const strategyLabel = STRATEGIES.find((s) => s.id === strategy)?.label ?? "临期优先消耗";
      const list = await webAIService.recommendRecipes(
        data.items,
        ownedNames,
        {
          flavor,
          goal: DIET_GOAL_TITLES[goal],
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
      title="今天吃什么 · AI 灵感推荐"
      subtitle="结合冰箱临期库存、已拥有厨具与今日剩余热量预算生成 3 道食谱"
      footer={
        <button
          type="button"
          disabled={loading || !aiConfig?.isConfigured}
          onClick={() => void handleGenerate()}
          className="fg-btn-accent flex w-full items-center justify-center gap-2 py-2.5 text-[14px] font-semibold cursor-pointer"
        >
          {loading ? <Loader2 size={16} className="animate-spin" /> : <Sparkles size={16} />}
          <span>{loading ? "AI 正在定制 3 道菜谱…" : "立即生成 AI 推荐"}</span>
        </button>
      }
    >
      <div className="space-y-4">
        {!aiConfig?.isConfigured && (
          <div
            className="rounded-[12px] px-3.5 py-2.5 text-[12px]"
            style={{ backgroundColor: "var(--status-soon-soft)", color: "var(--status-soon)" }}
          >
            请先前往「厨房 → AI 服务配置」填写 API Key 与模型。
          </div>
        )}

        <section className="fg-secondary-card space-y-2">
          <div className="text-[12px] font-bold" style={{ color: "var(--app-text-secondary)" }}>口味倾向</div>
          <div className="flex flex-wrap gap-1.5">
            {FLAVORS.map((f) => (
              <SelectableCapsuleChip key={f} title={f} selected={flavor === f} onClick={() => setFlavor(f)} />
            ))}
          </div>
        </section>

        <section className="fg-secondary-card space-y-2">
          <div className="text-[12px] font-bold" style={{ color: "var(--app-text-secondary)" }}>饮食目标</div>
          <div className="flex flex-wrap gap-1.5">
            {GOALS.map((g) => (
              <SelectableCapsuleChip key={g} title={DIET_GOAL_TITLES[g]} selected={goal === g} onClick={() => setGoal(g)} />
            ))}
          </div>
        </section>

        <section className="fg-secondary-card space-y-2">
          <div className="text-[12px] font-bold" style={{ color: "var(--app-text-secondary)" }}>库存利用策略</div>
          <div className="flex flex-wrap gap-1.5">
            {STRATEGIES.map((s) => (
              <SelectableCapsuleChip key={s.id} title={s.label} selected={strategy === s.id} onClick={() => setStrategy(s.id)} />
            ))}
          </div>
        </section>

        <section className="fg-secondary-card space-y-2">
          <div className="text-[12px] font-bold" style={{ color: "var(--app-text-secondary)" }}>餐食形态与人数</div>
          <div className="flex flex-wrap gap-1.5">
            {STYLES.map((st) => (
              <SelectableCapsuleChip key={st} title={st} selected={mealStyle === st} onClick={() => setMealStyle(st)} />
            ))}
          </div>
          <div className="flex items-center gap-2 pt-2">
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
