import React, { useMemo, useState } from "react";
import { Check, Copy, Link2, Minus, Plus, ShoppingCart } from "lucide-react";
import { ModalSheet, SelectableCapsuleChip } from "../../components/CommonUI";
import { useFreshGrid } from "../../data/store";
import {
  analyzeRecipeGaps,
  formatShoppingList,
  GAP_STATUS_TITLES,
  gapStatusNeedsPurchase,
  IngredientGapEntry,
  IngredientGapStatus,
  RecipeSelectionItem,
} from "../../domain/recipeGapAnalyzer";
import { RecipeRecord } from "../../domain/types";
import { ItemEditorPrefill, ItemEditorSheet } from "../fridge/ItemEditorSheet";

function statusTone(s: IngredientGapStatus): { fg: string; bg: string } {
  switch (s) {
    case "missing":
    case "insufficient":
      return { fg: "var(--status-urgent)", bg: "var(--status-urgent-soft)" };
    case "lowStock":
    case "verifyAmount":
    case "substitute":
      return { fg: "var(--status-soon)", bg: "var(--status-soon-soft)" };
    case "sufficient":
      return { fg: "var(--status-fresh)", bg: "var(--status-fresh-soft)" };
  }
}

export function MissingIngredientsSheet({
  open,
  onClose,
  preselectedRecipe,
}: {
  open: boolean;
  onClose: () => void;
  preselectedRecipe?: RecipeRecord | null;
}) {
  const { data, addIngredientAlias } = useFreshGrid();
  const [step, setStep] = useState<"pick" | "report">(preselectedRecipe ? "report" : "pick");
  const [selectedMap, setSelectedMap] = useState<Record<string, number>>(() =>
    preselectedRecipe ? { [preselectedRecipe.id]: preselectedRecipe.baseServings } : {},
  );
  const [search, setSearch] = useState("");
  const [includeSeasonings, setIncludeSeasonings] = useState(true);
  const [includeOptional, setIncludeOptional] = useState(false);
  const [checkedIds, setCheckedIds] = useState<Set<string>>(new Set());
  const [copiedMsg, setCopiedMsg] = useState<string | null>(null);
  const [aliasTarget, setAliasTarget] = useState<string | null>(null);
  const [restockPrefill, setRestockPrefill] = useState<ItemEditorPrefill | null>(null);

  React.useEffect(() => {
    if (!open) return;
    setCopiedMsg(null);
    setCheckedIds(new Set());
    if (preselectedRecipe) {
      setSelectedMap({ [preselectedRecipe.id]: preselectedRecipe.baseServings });
      setStep("report");
    } else {
      setStep("pick");
    }
  }, [open, preselectedRecipe]);

  const selections: RecipeSelectionItem[] = useMemo(() => {
    const out: RecipeSelectionItem[] = [];
    for (const r of data.recipes) {
      const srv = selectedMap[r.id];
      if (srv && srv > 0) out.push({ recipe: r, servings: srv });
    }
    return out;
  }, [data.recipes, selectedMap]);

  const report = useMemo(
    () => analyzeRecipeGaps(selections, data.items, data.aliases),
    [selections, data.items, data.aliases],
  );

  const visibleEntries = useMemo(
    () =>
      report.entries.filter((e) => {
        if (e.isPantrySeasoning && !includeSeasonings) return false;
        if (e.isOptional && !includeOptional) return false;
        return true;
      }),
    [report.entries, includeSeasonings, includeOptional],
  );

  const filteredRecipes = useMemo(() => {
    const q = search.trim().toLowerCase();
    if (!q) return data.recipes;
    return data.recipes.filter(
      (r) => r.title.toLowerCase().includes(q) || r.ingredients.some((i) => i.name.toLowerCase().includes(q)),
    );
  }, [data.recipes, search]);

  const activeInventoryNames = useMemo(
    () => Array.from(new Set(data.items.filter((i) => i.statusRaw === "active").map((i) => i.name))),
    [data.items],
  );

  const toggleRecipe = (r: RecipeRecord) => {
    setSelectedMap((prev) => {
      const next = { ...prev };
      if (next[r.id]) delete next[r.id];
      else next[r.id] = r.baseServings;
      return next;
    });
  };

  const adjustServings = (id: string, delta: number) => {
    setSelectedMap((prev) => ({ ...prev, [id]: Math.max(1, (prev[id] ?? 1) + delta) }));
  };

  const copyList = async () => {
    const text = formatShoppingList(report, checkedIds, includeSeasonings, includeOptional);
    await navigator.clipboard.writeText(text);
    setCopiedMsg("采购清单已复制到剪贴板");
    setTimeout(() => setCopiedMsg(null), 2400);
  };

  const openRestock = (entry: IngredientGapEntry) => {
    setRestockPrefill({
      name: entry.displayName,
      quantity: entry.suggestedRestockAmount ?? 1,
      unit: entry.suggestedRestockUnit ?? "g",
    });
  };

  return (
    <>
      <ModalSheet
        open={open}
        onClose={onClose}
        title="选菜查缺与采购清单"
        subtitle={
          selections.length > 0
            ? `已选 ${selections.length} 道菜 · 缺主料 ${report.missingMainCount} 项 · 常备水冰自动豁免`
            : "选择想做的菜谱，自动核算冰箱余量"
        }
        maxWidth="max-w-2xl"
        headerRight={
          <div className="flex gap-1.5">
            <SelectableCapsuleChip
              title={`选菜 (${selections.length})`}
              selected={step === "pick"}
              onClick={() => setStep("pick")}
            />
            <SelectableCapsuleChip
              title="缺料报告"
              selected={step === "report"}
              onClick={() => setStep("report")}
            />
          </div>
        }
        footer={
          step === "pick" ? (
            <div className="flex items-center justify-between">
              <span className="text-[13px]" style={{ color: "var(--app-text-secondary)" }}>
                已选 {selections.length} 道菜
              </span>
              <button
                type="button"
                disabled={selections.length === 0}
                onClick={() => setStep("report")}
                className="fg-btn-accent px-5 py-2 text-[14px] font-semibold cursor-pointer"
              >
                生成缺料报告
              </button>
            </div>
          ) : (
            <div className="flex items-center justify-between gap-2">
              <span className="text-[12px] font-medium" style={{ color: "var(--app-accent)" }}>
                {copiedMsg ?? `需采购 ${visibleEntries.filter((e) => gapStatusNeedsPurchase(e.status)).length} 项`}
              </span>
              <button
                type="button"
                onClick={() => void copyList()}
                className="fg-btn-accent inline-flex items-center gap-1.5 px-4 py-2 text-[13px] font-semibold cursor-pointer"
              >
                <Copy size={14} />
                <span>复制采购清单</span>
              </button>
            </div>
          )
        }
      >
        {step === "pick" ? (
          <div className="space-y-3">
            <input
              type="text"
              placeholder="搜索菜名或食材…"
              value={search}
              onChange={(e) => setSearch(e.target.value)}
              className="w-full rounded-[14px] px-3.5 py-2.5 text-[14px] outline-none"
              style={{ backgroundColor: "var(--app-surface)", border: "1px solid var(--app-border-subtle)" }}
            />
            <div className="space-y-2">
              {filteredRecipes.map((r) => {
                const srv = selectedMap[r.id];
                const picked = Boolean(srv);
                return (
                  <div key={r.id} className="fg-compact-card flex items-center justify-between gap-3">
                    <button
                      type="button"
                      onClick={() => toggleRecipe(r)}
                      className="flex min-w-0 flex-1 items-center gap-3 text-left cursor-pointer"
                    >
                      <div
                        className="flex h-5 w-5 shrink-0 items-center justify-center rounded-full"
                        style={
                          picked
                            ? { backgroundColor: "var(--app-accent)", color: "#ffffff" }
                            : { border: "1.5px solid var(--app-text-tertiary)" }
                        }
                      >
                        {picked && <Check size={12} strokeWidth={3} />}
                      </div>
                      <div className="min-w-0">
                        <div className="truncate text-[14px] font-bold">{r.title}</div>
                        <div className="truncate text-[11px]" style={{ color: "var(--app-text-secondary)" }}>
                          {r.prepMinutes} 分钟 · {Math.round(r.perServingKcal)} kcal/份
                        </div>
                      </div>
                    </button>
                    {picked && (
                      <div className="flex items-center gap-1.5">
                        <button
                          type="button"
                          onClick={() => adjustServings(r.id, -1)}
                          className="fg-btn-surface flex h-7 w-7 items-center justify-center cursor-pointer"
                        >
                          <Minus size={13} />
                        </button>
                        <span className="min-w-[36px] text-center text-[13px] font-bold tabular-nums">{srv}份</span>
                        <button
                          type="button"
                          onClick={() => adjustServings(r.id, 1)}
                          className="fg-btn-surface flex h-7 w-7 items-center justify-center cursor-pointer"
                        >
                          <Plus size={13} />
                        </button>
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
          </div>
        ) : (
          <div className="space-y-3">
            <div className="flex flex-wrap gap-2">
              <SelectableCapsuleChip
                title="显示基础调料"
                selected={includeSeasonings}
                onClick={() => setIncludeSeasonings((v) => !v)}
              />
              <SelectableCapsuleChip
                title="显示可选食材"
                selected={includeOptional}
                onClick={() => setIncludeOptional((v) => !v)}
              />
            </div>

            {aliasTarget && (
              <div className="fg-secondary-card space-y-2">
                <div className="flex items-center justify-between">
                  <span className="text-[13px] font-bold">为「{aliasTarget}」绑定库存同义词</span>
                  <button
                    type="button"
                    onClick={() => setAliasTarget(null)}
                    className="text-[12px] cursor-pointer"
                    style={{ color: "var(--app-text-secondary)" }}
                  >
                    取消
                  </button>
                </div>
                <div className="flex flex-wrap gap-1.5">
                  {activeInventoryNames.slice(0, 24).map((invName) => (
                    <button
                      key={invName}
                      type="button"
                      onClick={() => {
                        addIngredientAlias(aliasTarget, invName);
                        setAliasTarget(null);
                      }}
                      className="fg-btn-surface px-3 py-1 text-[12px] font-medium cursor-pointer"
                    >
                      {invName}
                    </button>
                  ))}
                </div>
              </div>
            )}

            {visibleEntries.length === 0 ? (
              <div className="fg-secondary-card py-8 text-center text-[14px]" style={{ color: "var(--app-text-secondary)" }}>
                请先选择至少一道菜谱
              </div>
            ) : (
              <div className="space-y-2">
                {visibleEntries.map((entry) => {
                  const tone = statusTone(entry.status);
                  const checked = checkedIds.has(entry.id);
                  const needsBuy = gapStatusNeedsPurchase(entry.status);
                  return (
                    <div key={entry.id} className="fg-compact-card space-y-1.5">
                      <div className="flex items-start justify-between gap-2">
                        <div
                          className="flex min-w-0 flex-1 items-start gap-2.5 cursor-pointer"
                          onClick={() =>
                            setCheckedIds((prev) => {
                              const next = new Set(prev);
                              if (next.has(entry.id)) next.delete(entry.id);
                              else next.add(entry.id);
                              return next;
                            })
                          }
                        >
                          <div
                            className="mt-0.5 flex h-5 w-5 shrink-0 items-center justify-center rounded-full"
                            style={
                              checked
                                ? { backgroundColor: "var(--status-fresh)", color: "#ffffff" }
                                : { border: "1.5px solid var(--app-text-tertiary)" }
                            }
                          >
                            {checked && <Check size={12} strokeWidth={3} />}
                          </div>
                          <div className="min-w-0">
                            <div className={`text-[14px] font-bold ${checked ? "line-through opacity-50" : ""}`}>
                              {entry.displayName}
                              <span className="ml-2 text-[12px] font-medium" style={{ color: "var(--app-text-secondary)" }}>
                                共需 {entry.requiredText}
                              </span>
                            </div>
                            <div className="mt-0.5 text-[11px]" style={{ color: "var(--app-text-secondary)" }}>
                              {entry.stockSummaryText ?? "冰箱中暂无此食材"}
                              {" · "}
                              {entry.usages.map((u) => `${u.recipeTitle}(${u.amountText})`).join("、")}
                            </div>
                          </div>
                        </div>
                        <span
                          className="shrink-0 rounded-full px-2 py-0.5 text-[11px] font-semibold"
                          style={{ color: tone.fg, backgroundColor: tone.bg }}
                        >
                          {entry.missingText ?? GAP_STATUS_TITLES[entry.status]}
                        </span>
                      </div>

                      {needsBuy && (
                        <div className="flex items-center justify-end gap-2 pt-1">
                          {activeInventoryNames.length > 0 && (
                            <button
                              type="button"
                              onClick={() => setAliasTarget(entry.displayName)}
                              className="fg-btn-surface inline-flex items-center gap-1 px-2.5 py-1 text-[11px] font-medium cursor-pointer"
                            >
                              <Link2 size={12} />
                              <span>其实冰箱里有</span>
                            </button>
                          )}
                          <button
                            type="button"
                            onClick={() => openRestock(entry)}
                            className="fg-btn-soft inline-flex items-center gap-1 px-2.5 py-1 text-[11px] font-semibold cursor-pointer"
                          >
                            <ShoppingCart size={12} />
                            <span>补货入库</span>
                          </button>
                        </div>
                      )}
                    </div>
                  );
                })}
              </div>
            )}
          </div>
        )}
      </ModalSheet>

      <ItemEditorSheet
        open={restockPrefill !== null}
        onClose={() => setRestockPrefill(null)}
        prefill={restockPrefill}
      />
    </>
  );
}
