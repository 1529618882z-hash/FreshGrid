import { cookingCounts } from "../../domain/recipeLibrary";
import { sharePoster } from "./recipePoster";
import React, { useEffect, useMemo, useState } from "react";
import {
  ArrowLeft,
  CalendarPlus,
  CheckCircle2,
  Clock,
  Copy,
  Edit3,
  Heart,
  Loader2,
  Minus,
  Pause,
  Play,
  Plus,
  RotateCcw,
  Share2,
  ShoppingBasket,
  Sparkles,
} from "lucide-react";
import { MacroMetricChip, ModalSheet, SelectableCapsuleChip } from "../../components/CommonUI";
import { webAIService } from "../../data/aiClient";
import { useFreshGrid } from "../../data/store";
import {
  formatRecipeAsSOP,
  groupedIngredients,
  groupedSteps,
} from "../../domain/localRecipeTextParser";
import {
  ingredientMatchState,
  IngredientStockMatchState,
  prepareInventory,
} from "../../domain/recipeMatcher";
import {
  cookwareDisplayName,
  dateKeyForDate,
  formatIngredientAmount,
  MEAL_SLOT_META,
  MEAL_SLOTS_ORDER,
  MealSlot,
  RECIPE_SOURCE_TITLES,
  RecipeRecord,
} from "../../domain/types";
import { DeductionConfirmSheet } from "./DeductionConfirmSheet";
import { MissingIngredientsSheet } from "./MissingIngredientsSheet";
import { RecipeEditorSheet } from "./RecipeEditorSheet";

function badgeColors(state: IngredientStockMatchState): { fg: string; bg: string } {
  switch (state.kind) {
    case "abundant":
    case "subtypeMatch":
      return { fg: "var(--status-fresh)", bg: "var(--status-fresh-soft)" };
    case "expiringSoon":
    case "substitute":
    case "lowStock":
      return { fg: "var(--status-soon)", bg: "var(--status-soon-soft)" };
    case "alwaysAvailable":
      return { fg: "var(--app-text-secondary)", bg: "var(--app-surface-secondary)" };
    case "missing":
      return { fg: "var(--status-urgent)", bg: "var(--status-urgent-soft)" };
  }
}

function StepTimerPill({ seconds }: { seconds: number }) {
  const [remaining, setRemaining] = useState(seconds);
  const [running, setRunning] = useState(false);

  useEffect(() => {
    setRemaining(seconds);
    setRunning(false);
  }, [seconds]);

  useEffect(() => {
    if (!running) return;
    const id = window.setInterval(() => {
      setRemaining((prev) => {
        if (prev <= 1) {
          setRunning(false);
          return 0;
        }
        return prev - 1;
      });
    }, 1000);
    return () => window.clearInterval(id);
  }, [running]);

  const mins = Math.floor(remaining / 60);
  const secs = remaining % 60;
  const label = `${String(mins).padStart(2, "0")}:${String(secs).padStart(2, "0")}`;

  return (
    <div className="mt-2 inline-flex items-center gap-1.5 rounded-full px-2.5 py-1 text-[12px] font-semibold tabular-nums" style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}>
      <Clock size={12} />
      <span>{remaining === 0 ? "计时完成" : label}</span>
      <button
        type="button"
        onClick={() => setRunning((r) => !r)}
        className="ml-1 flex h-5 w-5 items-center justify-center rounded-full bg-white/70 text-[var(--app-accent)] cursor-pointer"
      >
        {running ? <Pause size={11} /> : <Play size={11} />}
      </button>
      {remaining !== seconds && (
        <button
          type="button"
          onClick={() => {
            setRunning(false);
            setRemaining(seconds);
          }}
          className="flex h-5 w-5 items-center justify-center rounded-full bg-white/70 text-[var(--app-accent)] cursor-pointer"
        >
          <RotateCcw size={11} />
        </button>
      )}
    </div>
  );
}

export function RecipeDetailView({
  recipe,
  onBack,
}: {
  recipe: RecipeRecord;
  onBack: () => void;
}) {
  const {
    data,
    aiConfig,
    toggleRecipeFavorite,
    upsertRecipe,
    updateRecipeFolder,
    assignRecipeToPlan,
  } = useFreshGrid();

  const [servings, setServings] = useState(recipe.baseServings);
  const [editorOpen, setEditorOpen] = useState(false);
  const [deductionOpen, setDeductionOpen] = useState(false);
  const [gapOpen, setGapOpen] = useState(false);
  const [planOpen, setPlanOpen] = useState(false);
  const [planSlot, setPlanSlot] = useState<MealSlot>("lunch");
  const [planDateKey, setPlanDateKey] = useState(dateKeyForDate());
  const [optimizing, setOptimizing] = useState(false);
  const [toast, setToast] = useState<string | null>(null);

  useEffect(() => {
    setServings(recipe.baseServings);
  }, [recipe.id, recipe.baseServings]);

  const showToast = (msg: string) => {
    setToast(msg);
    setTimeout(() => setToast(null), 2600);
  };

  const timesCooked = useMemo(() => cookingCounts([recipe], data.mealPlans).get(recipe.id), [recipe, data.mealPlans]);
  const scale = servings / Math.max(1, recipe.baseServings);
  const prepared = useMemo(() => prepareInventory(data.items, data.aliases), [data.items, data.aliases]);
  const ingGroups = useMemo(() => groupedIngredients(recipe.ingredients), [recipe.ingredients]);
  const stepGroups = useMemo(() => groupedSteps(recipe.steps), [recipe.steps]);

  const handleCopySOP = async () => {
    await navigator.clipboard.writeText(formatRecipeAsSOP(recipe, servings));
    showToast("标准 SOP 文案已复制到剪贴板");
  };

  const handleAIOptimize = async () => {
    setOptimizing(true);
    try {
      const next = await webAIService.optimizeRecipeSOP(recipe);
      upsertRecipe(next);
      showToast("AI 已完成 SOP 规范化与热量补全");
    } catch (err) {
      showToast(err instanceof Error ? err.message : "AI 优化失败");
    } finally {
      setOptimizing(false);
    }
  };

  return (
    <div className="space-y-4">
      {/* Top Action Header */}
      <div className="flex flex-wrap items-center justify-between gap-2">
        <button
          type="button"
          onClick={onBack}
          className="fg-btn-surface inline-flex items-center gap-1.5 px-3.5 py-2 text-[13px] font-semibold cursor-pointer"
        >
          <ArrowLeft size={15} />
          <span>返回菜谱库</span>
        </button>

        <div className="flex flex-wrap items-center gap-1.5">
          <button
            type="button"
            onClick={() => toggleRecipeFavorite(recipe.id)}
            className="fg-btn-surface flex h-9 w-9 items-center justify-center cursor-pointer"
            title={recipe.isFavorite ? "取消收藏" : "收藏"}
          >
            <Heart
              size={16}
              fill={recipe.isFavorite ? "var(--status-urgent)" : "none"}
              color={recipe.isFavorite ? "var(--status-urgent)" : "var(--app-text-secondary)"}
            />
          </button>
          <button
            type="button"
            onClick={() => void handleCopySOP()}
            className="fg-btn-surface inline-flex items-center gap-1 px-3 py-2 text-[12px] font-semibold cursor-pointer"
          >
            <Copy size={13} />
            <span>复制 SOP</span>
          </button>
          <button
            type="button"
            onClick={() => setGapOpen(true)}
            className="fg-btn-surface inline-flex items-center gap-1 px-3 py-2 text-[12px] font-semibold cursor-pointer"
          >
            <ShoppingBasket size={13} />
            <span>查缺料</span>
          </button>
          {aiConfig?.isConfigured && (
            <button
              type="button"
              disabled={optimizing}
              onClick={() => void handleAIOptimize()}
              className="fg-btn-soft inline-flex items-center gap-1 px-3 py-2 text-[12px] font-semibold cursor-pointer"
            >
              {optimizing ? <Loader2 size={13} className="animate-spin" /> : <Sparkles size={13} />}
              <span>AI 优化</span>
            </button>
          )}
          <button
            type="button"
            onClick={() => setEditorOpen(true)}
            className="fg-btn-surface inline-flex items-center gap-1 px-3 py-2 text-[12px] font-semibold cursor-pointer"
          >
            <Edit3 size={13} />
            <span>编辑</span>
          </button>
        </div>
      </div>

      {toast && (
        <div
          className="rounded-[14px] px-4 py-2.5 text-[13px] font-semibold"
          style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}
        >
          {toast}
        </div>
      )}

      {/* Hero Summary Card */}
      <section className="fg-zone-card space-y-4">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="space-y-1">
            <div className="flex flex-wrap items-center gap-2">
              <span
                className="rounded-full px-2.5 py-0.5 text-[11px] font-semibold"
                style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}
              >
                {RECIPE_SOURCE_TITLES[recipe.sourceRaw]}
              </span>
              <span className="text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
                耗时 {recipe.prepMinutes} 分钟 · 做过 {timesCooked} 次
              </span>
            </div>
            <h1 className="text-[24px] font-bold tracking-tight">{recipe.title}</h1>
            {recipe.summary && (
              <p className="text-[13px] leading-relaxed" style={{ color: "var(--app-text-secondary)" }}>
                {recipe.summary}
              </p>
            )}
          </div>

          {/* Servings Stepper */}
          <div
            className="flex items-center gap-2 rounded-full px-3 py-1.5"
            style={{ backgroundColor: "var(--app-surface-secondary)" }}
          >
            <button
              type="button"
              onClick={() => setServings((s) => Math.max(1, s - 1))}
              className="flex h-7 w-7 items-center justify-center rounded-full bg-[var(--app-surface)] cursor-pointer"
            >
              <Minus size={14} />
            </button>
            <span className="min-w-[44px] text-center text-[14px] font-bold tabular-nums">{servings} 人份</span>
            <button
              type="button"
              onClick={() => setServings((s) => s + 1)}
              className="flex h-7 w-7 items-center justify-center rounded-full bg-[var(--app-surface)] cursor-pointer"
            >
              <Plus size={14} />
            </button>
          </div>
        </div>

        {/* Macros Grid */}
        <div className="grid grid-cols-4 gap-2">
          <MacroMetricChip label="总热量" value={recipe.perServingKcal * servings} unit="kcal" color="var(--app-accent)" />
          <MacroMetricChip label="蛋白质" value={recipe.perServingProteinG * servings} unit="g" color="var(--zone-chilled)" />
          <MacroMetricChip label="碳水" value={recipe.perServingCarbsG * servings} unit="g" color="var(--status-soon)" />
          <MacroMetricChip label="脂肪" value={recipe.perServingFatG * servings} unit="g" color="var(--status-urgent)" />
        </div>

        <button
          type="button"
          onClick={async () => {
            try {
              const message = await sharePoster(recipe, servings);
              if (message) showToast(message);
            } catch {
              showToast("简图生成失败，请重试");
            }
          }}
          className="fg-btn-soft flex w-full items-center justify-center gap-2 py-2.5 text-[14px] font-semibold cursor-pointer"
        >
          <Share2 size={16} />
          分享菜谱简图
        </button>

        {/* Tags, Cookware & Folder */}
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex flex-wrap gap-1.5">
            {recipe.flavorTags.map((t) => (
              <span key={t} className="rounded-full px-2.5 py-0.5 text-[11px] font-medium" style={{ backgroundColor: "var(--app-surface-secondary)" }}>
                {t}
              </span>
            ))}
            {recipe.requiredCookwareCodes.map((c) => (
              <span key={c} className="rounded-full px-2.5 py-0.5 text-[11px] font-medium" style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}>
                {cookwareDisplayName(c)}
              </span>
            ))}
          </div>

          {data.preferences.recipeFolders.length > 0 && (
            <select
              value={recipe.folderName}
              onChange={(e) => updateRecipeFolder(recipe.id, e.target.value)}
              className="rounded-full px-3 py-1 text-[12px] font-medium outline-none"
              style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }}
            >
              <option value="">分组：未分组</option>
              {data.preferences.recipeFolders.map((f) => (
                <option key={f} value={f}>分组：{f}</option>
              ))}
            </select>
          )}
        </div>

        {/* Primary Action CTAs */}
        <div className="grid grid-cols-2 gap-2.5 pt-1">
          <button
            type="button"
            onClick={() => setPlanOpen(true)}
            className="fg-btn-soft inline-flex items-center justify-center gap-1.5 py-2.5 text-[14px] font-semibold cursor-pointer"
          >
            <CalendarPlus size={16} />
            <span>排入膳食计划</span>
          </button>
          <button
            type="button"
            onClick={() => setDeductionOpen(true)}
            className="fg-btn-accent inline-flex items-center justify-center gap-1.5 py-2.5 text-[14px] font-semibold cursor-pointer"
          >
            <CheckCircle2 size={16} />
            <span>做好并记入扣减</span>
          </button>
        </div>
      </section>

      {/* Two-Column Body on Desktop: Ingredients + Steps */}
      <div className="grid grid-cols-1 gap-4 lg:grid-cols-12">
        {/* Ingredients Column */}
        <section className="fg-zone-card space-y-4 lg:col-span-5">
          <h2 className="text-[16px] font-bold">所需食材与在库核对</h2>
          {ingGroups.map((group) => (
            <div key={group.title} className="space-y-1.5">
              <div className="text-[12px] font-bold" style={{ color: "var(--app-accent)" }}>
                {group.title}
              </div>
              <div className="divide-y" style={{ borderColor: "var(--app-border-subtle)" }}>
                {group.items.map((ing) => {
                  const st = ingredientMatchState(ing, prepared);
                  const tone = badgeColors(st);
                  return (
                    <div
                      key={ing.id}
                      className="flex items-center justify-between gap-2 py-2"
                      style={{ borderColor: "var(--app-border-subtle)" }}
                    >
                      <div className="min-w-0">
                        <div className="text-[14px] font-semibold">
                          {ing.name}
                          {ing.isOptional && (
                            <span className="ml-1 text-[11px] font-normal" style={{ color: "var(--app-text-tertiary)" }}>
                              可选
                            </span>
                          )}
                        </div>
                        {ing.note && (
                          <div className="text-[11px]" style={{ color: "var(--app-text-secondary)" }}>
                            {ing.note}
                          </div>
                        )}
                      </div>
                      <div className="flex shrink-0 items-center gap-2">
                        <span className="text-[13px] font-semibold tabular-nums">
                          {formatIngredientAmount(ing, scale)}
                        </span>
                        <span
                          className="rounded-full px-2 py-0.5 text-[10px] font-semibold"
                          style={{ color: tone.fg, backgroundColor: tone.bg }}
                        >
                          {st.label}
                        </span>
                      </div>
                    </div>
                  );
                })}
              </div>
            </div>
          ))}
        </section>

        {/* Steps & Quality Standards Column */}
        <section className="fg-zone-card space-y-4 lg:col-span-7">
          <h2 className="text-[16px] font-bold">标准烹饪步骤</h2>
          {stepGroups.map((phase) => (
            <div key={phase.title} className="space-y-2.5">
              <div className="text-[12px] font-bold" style={{ color: "var(--app-accent)" }}>
                {phase.title}
              </div>
              {phase.items.map((step) => (
                <div
                  key={step.id}
                  className="fg-tile flex items-start gap-3 p-3"
                >
                  <span
                    className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full text-[12px] font-bold tabular-nums"
                    style={{ backgroundColor: "var(--app-accent)", color: "#ffffff" }}
                  >
                    {step.index}
                  </span>
                  <div className="min-w-0 flex-1">
                    <p className="text-[14px] leading-relaxed" style={{ color: "var(--app-text-primary)" }}>
                      {step.instruction}
                    </p>
                    {step.timerSeconds && step.timerSeconds > 0 && (
                      <StepTimerPill seconds={step.timerSeconds} />
                    )}
                  </div>
                </div>
              ))}
            </div>
          ))}

          {recipe.qualityStandards && (
            <div className="fg-tile space-y-1.5 p-3.5">
              <div className="text-[13px] font-bold" style={{ color: "var(--app-accent)" }}>
                成品验收标准
              </div>
              {recipe.qualityStandards.color && <div className="text-[13px]">色泽：{recipe.qualityStandards.color}</div>}
              {recipe.qualityStandards.texture && <div className="text-[13px]">口感：{recipe.qualityStandards.texture}</div>}
              {recipe.qualityStandards.taste && <div className="text-[13px]">味道：{recipe.qualityStandards.taste}</div>}
              {recipe.qualityStandards.state && <div className="text-[13px]">状态：{recipe.qualityStandards.state}</div>}
            </div>
          )}
        </section>
      </div>

      {/* Modals */}
      <RecipeEditorSheet open={editorOpen} onClose={() => setEditorOpen(false)} editingRecipe={recipe} />

      <DeductionConfirmSheet
        open={deductionOpen}
        onClose={() => setDeductionOpen(false)}
        recipe={recipe}
        initialServings={servings}
        onConfirmed={(msg) => showToast(msg)}
      />

      <MissingIngredientsSheet open={gapOpen} onClose={() => setGapOpen(false)} preselectedRecipe={recipe} />

      <ModalSheet
        open={planOpen}
        onClose={() => setPlanOpen(false)}
        title={`排入膳食计划 · ${recipe.title}`}
        footer={
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setPlanOpen(false)} className="fg-btn-surface px-4 py-2 text-[14px] cursor-pointer">
              取消
            </button>
            <button
              type="button"
              onClick={() => {
                const res = assignRecipeToPlan({
                  dateKey: planDateKey,
                  slot: planSlot,
                  recipe,
                  servings,
                  markCompleted: false,
                  deductInventory: false,
                });
                setPlanOpen(false);
                showToast(res.summaryText);
              }}
              className="fg-btn-accent px-5 py-2 text-[14px] font-semibold cursor-pointer"
            >
              加入计划
            </button>
          </div>
        }
      >
        <div className="space-y-3">
          <div>
            <label className="mb-1 block text-[12px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>日期</label>
            <input
              type="date"
              value={planDateKey}
              onChange={(e) => setPlanDateKey(e.target.value)}
              className="w-full rounded-[12px] px-3 py-2 text-[14px] outline-none"
              style={{ backgroundColor: "var(--app-surface)" }}
            />
          </div>
          <div>
            <label className="mb-1.5 block text-[12px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>餐次</label>
            <div className="flex flex-wrap gap-2">
              {MEAL_SLOTS_ORDER.map((s) => (
                <SelectableCapsuleChip
                  key={s}
                  title={MEAL_SLOT_META[s].title}
                  selected={planSlot === s}
                  onClick={() => setPlanSlot(s)}
                />
              ))}
            </div>
          </div>
        </div>
      </ModalSheet>
    </div>
  );
}
