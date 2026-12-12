import React, { useEffect, useState } from "react";
import { Calculator, Loader2, Plus, Sparkles, Trash2 } from "lucide-react";
import { ModalSheet, SelectableCapsuleChip } from "../../components/CommonUI";
import { webAIService } from "../../data/aiClient";
import { SHELF_LIFE_RULES } from "../../data/seedBootstrap";
import { useFreshGrid } from "../../data/store";
import { estimateIngredientKcal, estimateRecipeNutrition } from "../../domain/localRecipeTextParser";
import {
  DEFAULT_COOKWARE_SPECS,
  makeId,
  RecipeIngredient,
  RecipeRecord,
  RecipeStep,
} from "../../domain/types";

const FLAVOR_OPTIONS = ["清淡", "咸鲜", "酸辣", "重口"];
const GOAL_OPTIONS = ["减脂", "均衡", "放纵"];

export function RecipeEditorSheet({
  open,
  onClose,
  editingRecipe,
}: {
  open: boolean;
  onClose: () => void;
  editingRecipe?: RecipeRecord | null;
}) {
  const { data, upsertRecipe, deleteRecipe, aiConfig } = useFreshGrid();

  const [title, setTitle] = useState("");
  const [summary, setSummary] = useState("");
  const [baseServings, setBaseServings] = useState(1);
  const [prepMinutes, setPrepMinutes] = useState(15);
  const [folderName, setFolderName] = useState("");
  const [flavorTags, setFlavorTags] = useState<string[]>(["咸鲜"]);
  const [goalTags, setGoalTags] = useState<string[]>(["均衡"]);
  const [cookwareCodes, setCookwareCodes] = useState<string[]>(["wok"]);
  const [ingredients, setIngredients] = useState<RecipeIngredient[]>([]);
  const [steps, setSteps] = useState<RecipeStep[]>([]);
  const [kcal, setKcal] = useState(0);
  const [proteinG, setProteinG] = useState(0);
  const [carbsG, setCarbsG] = useState(0);
  const [fatG, setFatG] = useState(0);
  const [busyAI, setBusyAI] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);

  useEffect(() => {
    if (!open) return;
    setNotice(null);
    if (editingRecipe) {
      setTitle(editingRecipe.title);
      setSummary(editingRecipe.summary);
      setBaseServings(editingRecipe.baseServings);
      setPrepMinutes(editingRecipe.prepMinutes);
      setFolderName(editingRecipe.folderName);
      setFlavorTags(editingRecipe.flavorTags);
      setGoalTags(editingRecipe.goalTags);
      setCookwareCodes(editingRecipe.requiredCookwareCodes);
      setIngredients(editingRecipe.ingredients);
      setSteps(editingRecipe.steps);
      setKcal(Math.round(editingRecipe.perServingKcal));
      setProteinG(Math.round(editingRecipe.perServingProteinG));
      setCarbsG(Math.round(editingRecipe.perServingCarbsG));
      setFatG(Math.round(editingRecipe.perServingFatG));
    } else {
      setTitle("");
      setSummary("");
      setBaseServings(1);
      setPrepMinutes(15);
      setFolderName("");
      setFlavorTags(["咸鲜"]);
      setGoalTags(["均衡"]);
      setCookwareCodes(["wok"]);
      setIngredients([
        { id: makeId(), name: "", amount: 150, unit: "g", group: "主料", note: null, isOptional: false, isPantrySeasoning: false, estimatedKcal: 0 },
      ]);
      setSteps([{ id: makeId(), index: 1, phase: "烹饪", instruction: "", timerSeconds: null }]);
      setKcal(0);
      setProteinG(0);
      setCarbsG(0);
      setFatG(0);
    }
  }, [open, editingRecipe]);

  const recalcLocal = () => {
    const updatedIngs = ingredients.map((ing) => ({
      ...ing,
      estimatedKcal: estimateIngredientKcal(ing.name, ing.amount, ing.unit, ing.isPantrySeasoning, SHELF_LIFE_RULES),
    }));
    const per = estimateRecipeNutrition(updatedIngs, baseServings, SHELF_LIFE_RULES);
    setIngredients(updatedIngs);
    setKcal(per.kcal);
    setProteinG(per.proteinG);
    setCarbsG(per.carbsG);
    setFatG(per.fatG);
    setNotice("已根据本地食物库重新估算热量与三大营养素");
  };

  const estimateAI = async () => {
    setBusyAI(true);
    setNotice(null);
    try {
      const res = await webAIService.estimateRecipeNutrition(title || "未命名菜谱", baseServings, ingredients);
      setIngredients(res.ingredients);
      setKcal(res.perServing.kcal);
      setProteinG(res.perServing.proteinG);
      setCarbsG(res.perServing.carbsG);
      setFatG(res.perServing.fatG);
      setNotice("AI 营养估算完成");
    } catch (err) {
      setNotice(err instanceof Error ? err.message : "AI 估算失败");
    } finally {
      setBusyAI(false);
    }
  };

  const toggleIn = (arr: string[], val: string, setter: (v: string[]) => void) => {
    setter(arr.includes(val) ? arr.filter((x) => x !== val) : [...arr, val]);
  };

  const handleSave = () => {
    const cleanTitle = title.trim();
    if (!cleanTitle) {
      setNotice("请填写菜谱名称");
      return;
    }
    const cleanIngs = ingredients.filter((i) => i.name.trim().length > 0);
    const cleanSteps = steps
      .filter((s) => s.instruction.trim().length > 0)
      .map((s, idx) => ({ ...s, index: idx + 1 }));
    const now = Date.now();
    const record: RecipeRecord = {
      id: editingRecipe?.id ?? makeId(),
      title: cleanTitle,
      summary: summary.trim(),
      sourceRaw: editingRecipe?.sourceRaw ?? "manual",
      baseServings: Math.max(1, baseServings),
      prepMinutes: Math.max(1, prepMinutes),
      flavorTags: flavorTags.length ? flavorTags : ["咸鲜"],
      goalTags: goalTags.length ? goalTags : ["均衡"],
      includesInstantFood: editingRecipe?.includesInstantFood ?? false,
      requiredCookwareCodes: cookwareCodes,
      ingredients: cleanIngs,
      steps: cleanSteps,
      qualityStandards: editingRecipe?.qualityStandards ?? null,
      perServingKcal: Math.max(0, kcal),
      perServingProteinG: Math.max(0, proteinG),
      perServingCarbsG: Math.max(0, carbsG),
      perServingFatG: Math.max(0, fatG),
      coverFileName: editingRecipe?.coverFileName ?? null,
      isFavorite: editingRecipe?.isFavorite ?? false,
      cookedCount: editingRecipe?.cookedCount ?? 0,
      folderName,
      createdAtMs: editingRecipe?.createdAtMs ?? now,
      updatedAtMs: now,
    };
    upsertRecipe(record);
    onClose();
  };

  return (
    <ModalSheet
      open={open}
      onClose={onClose}
      title={editingRecipe ? `编辑菜谱 · ${editingRecipe.title}` : "新建菜谱"}
      maxWidth="max-w-2xl"
      footer={
        <div className="flex items-center justify-between gap-2">
          {editingRecipe ? (
            <button
              type="button"
              onClick={() => {
                deleteRecipe(editingRecipe.id);
                onClose();
              }}
              className="inline-flex items-center gap-1.5 rounded-full px-3.5 py-2 text-[13px] font-semibold cursor-pointer"
              style={{ backgroundColor: "var(--status-urgent-soft)", color: "var(--status-urgent)" }}
            >
              <Trash2 size={14} />
              <span>删除菜谱</span>
            </button>
          ) : (
            <span />
          )}
          <div className="flex gap-2">
            <button type="button" onClick={onClose} className="fg-btn-surface px-4 py-2 text-[14px] font-medium cursor-pointer">
              取消
            </button>
            <button type="button" onClick={handleSave} className="fg-btn-accent px-5 py-2 text-[14px] font-semibold cursor-pointer">
              保存菜谱
            </button>
          </div>
        </div>
      }
    >
      <div className="space-y-4">
        {notice && (
          <div
            className="rounded-[12px] px-3.5 py-2 text-[12px] font-medium"
            style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}
          >
            {notice}
          </div>
        )}

        <section className="fg-secondary-card space-y-3">
          <input
            type="text"
            placeholder="菜谱名称，例如：番茄滑蛋牛肉饭"
            value={title}
            onChange={(e) => setTitle(e.target.value)}
            className="w-full rounded-[12px] px-3 py-2 text-[16px] font-bold outline-none"
            style={{ backgroundColor: "var(--app-surface-secondary)" }}
          />
          <input
            type="text"
            placeholder="一句话亮点介绍（可选）"
            value={summary}
            onChange={(e) => setSummary(e.target.value)}
            className="w-full rounded-[12px] px-3 py-2 text-[13px] outline-none"
            style={{ backgroundColor: "var(--app-surface-secondary)" }}
          />
          <div className="grid grid-cols-3 gap-2.5">
            <div>
              <label className="mb-1 block text-[11px]" style={{ color: "var(--app-text-secondary)" }}>基准份数</label>
              <input
                type="number"
                min={1}
                value={baseServings}
                onChange={(e) => setBaseServings(Math.max(1, Number(e.target.value) || 1))}
                className="w-full rounded-[10px] px-3 py-1.5 text-[14px] font-semibold tabular-nums outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)" }}
              />
            </div>
            <div>
              <label className="mb-1 block text-[11px]" style={{ color: "var(--app-text-secondary)" }}>耗时（分钟）</label>
              <input
                type="number"
                min={1}
                value={prepMinutes}
                onChange={(e) => setPrepMinutes(Math.max(1, Number(e.target.value) || 10))}
                className="w-full rounded-[10px] px-3 py-1.5 text-[14px] font-semibold tabular-nums outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)" }}
              />
            </div>
            <div>
              <label className="mb-1 block text-[11px]" style={{ color: "var(--app-text-secondary)" }}>所属分组</label>
              <select
                value={folderName}
                onChange={(e) => setFolderName(e.target.value)}
                className="w-full rounded-[10px] px-2.5 py-1.5 text-[13px] outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)" }}
              >
                <option value="">未分组</option>
                {data.preferences.recipeFolders.map((f) => (
                  <option key={f} value={f}>{f}</option>
                ))}
              </select>
            </div>
          </div>

          <div className="flex flex-wrap items-center gap-1.5">
            <span className="text-[11px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>口味：</span>
            {FLAVOR_OPTIONS.map((t) => (
              <SelectableCapsuleChip key={t} title={t} selected={flavorTags.includes(t)} onClick={() => toggleIn(flavorTags, t, setFlavorTags)} />
            ))}
            <span className="ml-2 text-[11px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>目标：</span>
            {GOAL_OPTIONS.map((t) => (
              <SelectableCapsuleChip key={t} title={t} selected={goalTags.includes(t)} onClick={() => toggleIn(goalTags, t, setGoalTags)} />
            ))}
          </div>

          <div className="flex flex-wrap gap-1.5">
            {DEFAULT_COOKWARE_SPECS.map((cw) => (
              <SelectableCapsuleChip
                key={cw.code}
                title={cw.name}
                selected={cookwareCodes.includes(cw.code)}
                onClick={() => toggleIn(cookwareCodes, cw.code, setCookwareCodes)}
              />
            ))}
          </div>
        </section>

        {/* Ingredients */}
        <section className="fg-secondary-card space-y-2.5">
          <div className="flex items-center justify-between">
            <span className="text-[13px] font-bold">食材清单（{ingredients.length}）</span>
            <button
              type="button"
              onClick={() =>
                setIngredients((prev) => [
                  ...prev,
                  { id: makeId(), name: "", amount: 100, unit: "g", group: "主料", note: null, isOptional: false, isPantrySeasoning: false, estimatedKcal: 0 },
                ])
              }
              className="fg-btn-soft inline-flex items-center gap-1 px-3 py-1 text-[12px] font-semibold cursor-pointer"
            >
              <Plus size={13} />
              <span>加一条</span>
            </button>
          </div>
          {ingredients.map((ing, idx) => (
            <div key={ing.id} className="grid grid-cols-12 items-center gap-1.5">
              <input
                type="text"
                placeholder="食材名"
                value={ing.name}
                onChange={(e) =>
                  setIngredients((prev) => prev.map((x, i) => (i === idx ? { ...x, name: e.target.value } : x)))
                }
                className="col-span-4 rounded-[10px] px-2.5 py-1.5 text-[13px] outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)" }}
              />
              <input
                type="number"
                step="any"
                value={ing.amount}
                onChange={(e) =>
                  setIngredients((prev) => prev.map((x, i) => (i === idx ? { ...x, amount: Number(e.target.value) || 0 } : x)))
                }
                className="col-span-2 rounded-[10px] px-2 py-1.5 text-[13px] tabular-nums outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)" }}
              />
              <input
                type="text"
                value={ing.unit}
                onChange={(e) =>
                  setIngredients((prev) => prev.map((x, i) => (i === idx ? { ...x, unit: e.target.value } : x)))
                }
                className="col-span-2 rounded-[10px] px-2 py-1.5 text-[13px] outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)" }}
              />
              <label className="col-span-3 inline-flex items-center gap-1 text-[11px] cursor-pointer">
                <input
                  type="checkbox"
                  checked={ing.isPantrySeasoning}
                  onChange={(e) =>
                    setIngredients((prev) => prev.map((x, i) => (i === idx ? { ...x, isPantrySeasoning: e.target.checked } : x)))
                  }
                  className="accent-[var(--app-accent)]"
                />
                <span>调料</span>
              </label>
              <button
                type="button"
                onClick={() => setIngredients((prev) => prev.filter((_, i) => i !== idx))}
                className="col-span-1 flex justify-center text-[var(--status-urgent)] cursor-pointer"
              >
                <Trash2 size={14} />
              </button>
            </div>
          ))}
        </section>

        {/* Steps */}
        <section className="fg-secondary-card space-y-2.5">
          <div className="flex items-center justify-between">
            <span className="text-[13px] font-bold">烹饪步骤（{steps.length}）</span>
            <button
              type="button"
              onClick={() =>
                setSteps((prev) => [
                  ...prev,
                  { id: makeId(), index: prev.length + 1, phase: "炒制", instruction: "", timerSeconds: null },
                ])
              }
              className="fg-btn-soft inline-flex items-center gap-1 px-3 py-1 text-[12px] font-semibold cursor-pointer"
            >
              <Plus size={13} />
              <span>加一步</span>
            </button>
          </div>
          {steps.map((st, idx) => (
            <div key={st.id} className="flex items-start gap-2">
              <span
                className="mt-2 flex h-5 w-5 shrink-0 items-center justify-center rounded-full text-[11px] font-bold"
                style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}
              >
                {idx + 1}
              </span>
              <textarea
                rows={2}
                placeholder="填写具体操作说明…"
                value={st.instruction}
                onChange={(e) =>
                  setSteps((prev) => prev.map((x, i) => (i === idx ? { ...x, instruction: e.target.value } : x)))
                }
                className="flex-1 resize-none rounded-[10px] px-2.5 py-1.5 text-[13px] outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)" }}
              />
              <button
                type="button"
                onClick={() => setSteps((prev) => prev.filter((_, i) => i !== idx))}
                className="mt-2 text-[var(--status-urgent)] cursor-pointer"
              >
                <Trash2 size={14} />
              </button>
            </div>
          ))}
        </section>

        {/* Per Serving Nutrition */}
        <section className="fg-secondary-card space-y-2.5">
          <div className="flex flex-wrap items-center justify-between gap-2">
            <span className="text-[13px] font-bold">单人份营养素</span>
            <div className="flex gap-1.5">
              <button
                type="button"
                onClick={recalcLocal}
                className="fg-btn-surface inline-flex items-center gap-1 px-2.5 py-1 text-[11px] font-semibold cursor-pointer"
              >
                <Calculator size={12} />
                <span>本地重算</span>
              </button>
              <button
                type="button"
                disabled={!aiConfig?.isConfigured || busyAI}
                onClick={() => void estimateAI()}
                className="fg-btn-soft inline-flex items-center gap-1 px-2.5 py-1 text-[11px] font-semibold disabled:opacity-45 cursor-pointer"
              >
                {busyAI ? <Loader2 size={12} className="animate-spin" /> : <Sparkles size={12} />}
                <span>AI 估算</span>
              </button>
            </div>
          </div>
          <div className="grid grid-cols-4 gap-2">
            {[
              { label: "热量 kcal", val: kcal, set: setKcal },
              { label: "蛋白 g", val: proteinG, set: setProteinG },
              { label: "碳水 g", val: carbsG, set: setCarbsG },
              { label: "脂肪 g", val: fatG, set: setFatG },
            ].map((f) => (
              <div key={f.label}>
                <label className="mb-1 block text-[10px]" style={{ color: "var(--app-text-secondary)" }}>{f.label}</label>
                <input
                  type="number"
                  value={f.val}
                  onChange={(e) => f.set(Number(e.target.value) || 0)}
                  className="w-full rounded-[10px] px-2.5 py-1.5 text-[13px] font-bold tabular-nums outline-none"
                  style={{ backgroundColor: "var(--app-surface-secondary)" }}
                />
              </div>
            ))}
          </div>
        </section>
      </div>
    </ModalSheet>
  );
}
