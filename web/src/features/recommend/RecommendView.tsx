import { cookingCounts, isSeed } from "../../domain/recipeLibrary";
import React, { useMemo, useState } from "react";
import {
  Check,
  ChevronDown,
  ChevronUp,
  Clock,
  FilePlus2,
  FolderPlus,
  Heart,
  Pencil,
  Plus,
  ShoppingBasket,
  Sparkles,
  Trash2,
} from "lucide-react";
import {
  AppEmptyPlaceholder,
  ModalSheet,
  SelectableCapsuleChip,
} from "../../components/CommonUI";
import { useFreshGrid } from "../../data/store";
import { evaluateRecipe, prepareInventory, RecipeMatchResult } from "../../domain/recipeMatcher";
import { RecipeRecord } from "../../domain/types";
import { MissingIngredientsSheet } from "./MissingIngredientsSheet";
import { LocalDecisionFilter, QuickDecisionSheet } from "./QuickDecisionSheet";
import { RecipeDetailView } from "./RecipeDetailView";
import { RecipeEditorSheet } from "./RecipeEditorSheet";
import { RecipeImportSheet } from "./RecipeImportSheet";

type QuickFilter = "all" | "favorite" | "quick15" | "highProtein" | "ai";

export function RecommendView() {
  const {
    data,
    upsertRecipe,
    toggleRecipeFavorite,
    updateRecipeLibraryTitle,
    addRecipeFolder,
    deleteRecipeFolder,
    cleanupWebSeedRecipes,
  } = useFreshGrid();

  const [selectedRecipeId, setSelectedRecipeId] = useState<string | null>(null);
  const [selectedFolder, setSelectedFolder] = useState<string>("__ALL__");
  const [foldersExpanded, setFoldersExpanded] = useState(true);
  const [quickFilter, setQuickFilter] = useState<QuickFilter>("all");
  const [decisionFilter, setDecisionFilter] = useState<LocalDecisionFilter | null>(null);
  const [aiGenerated, setAiGenerated] = useState<RecipeRecord[]>([]);
  const [editingTitle, setEditingTitle] = useState(false);
  const [titleDraft, setTitleDraft] = useState("");
  const [folderModalOpen, setFolderModalOpen] = useState(false);
  const [newFolderName, setNewFolderName] = useState("");

  const [gapOpen, setGapOpen] = useState(false);
  const [importOpen, setImportOpen] = useState(false);
  const [editorOpen, setEditorOpen] = useState(false);
  const [decisionOpen, setDecisionOpen] = useState(false);

  const selectedRecipe = useMemo(
    () =>
      data.recipes.find((r) => r.id === selectedRecipeId) ??
      aiGenerated.find((r) => r.id === selectedRecipeId) ??
      null,
    [data.recipes, aiGenerated, selectedRecipeId],
  );

  const prepared = useMemo(() => prepareInventory(data.items, data.aliases), [data.items, data.aliases]);
  const ownedCookware = useMemo(
    () => new Set(data.cookware.filter((c) => c.isOwned).map((c) => c.code)),
    [data.cookware],
  );

  const counts = useMemo(() => cookingCounts(data.recipes, data.mealPlans), [data.recipes, data.mealPlans]);
  const evaluatedList: RecipeMatchResult[] = useMemo(() => {
    const filtered = data.recipes.filter((r) => {
      if (selectedFolder === "__FAV__" && !r.isFavorite) return false;
      if (selectedFolder === "__UNGROUPED__" && r.folderName.trim() !== "") return false;
      if (
        selectedFolder !== "__ALL__" &&
        selectedFolder !== "__FAV__" &&
        selectedFolder !== "__UNGROUPED__" &&
        r.folderName !== selectedFolder
      ) {
        return false;
      }
      if (quickFilter === "favorite" && !r.isFavorite) return false;
      if (quickFilter === "quick15" && r.prepMinutes > 15) return false;
      if (quickFilter === "highProtein" && r.perServingProteinG < 24) return false;
      if (quickFilter === "ai" && r.sourceRaw !== "aiGenerated") return false;
      if (decisionFilter) {
        if (decisionFilter.flavor !== "不限" && !r.flavorTags.includes(decisionFilter.flavor)) return false;
        if (decisionFilter.goal) {
          const goalName = decisionFilter.goal === "fatLoss" ? "减脂" : decisionFilter.goal === "indulgent" ? "放纵" : "均衡";
          if (!r.goalTags.includes(goalName)) return false;
        }
        if (r.prepMinutes > decisionFilter.maxPrepMinutes) return false;
        if (decisionFilter.restrictToOwnedCookware && r.requiredCookwareCodes.some((c) => !ownedCookware.has(c))) return false;
        if (decisionFilter.pinnedCookwareCode && !r.requiredCookwareCodes.includes(decisionFilter.pinnedCookwareCode)) return false;
      }
      return true;
    });

    return filtered
      .map((recipe) => {
        const missingCw = recipe.requiredCookwareCodes.filter((c) => !ownedCookware.has(c));
        return evaluateRecipe(recipe, prepared, missingCw);
      })
      .sort((a, b) => {
        if (!decisionFilter) {
          const difference = (counts.get(b.recipe.id) ?? 0) - (counts.get(a.recipe.id) ?? 0);
          if (difference !== 0) return difference;
        }
        if (decisionFilter?.strategy === "highMatch") {
          if (Math.abs(b.mainMatchRatio - a.mainMatchRatio) > 0.01) return b.mainMatchRatio - a.mainMatchRatio;
        }
        if (b.expiringMatchedNames.length !== a.expiringMatchedNames.length) {
          return b.expiringMatchedNames.length - a.expiringMatchedNames.length;
        }
        if (Math.abs(b.score - a.score) > 0.02) return b.score - a.score;
        return b.recipe.updatedAtMs - a.recipe.updatedAtMs;
      });
  }, [data.recipes, selectedFolder, quickFilter, decisionFilter, ownedCookware, prepared, counts]);

  const webSeedCount = useMemo(
    () => data.recipes.filter(isSeed).length,
    [data.recipes],
  );

  if (selectedRecipe) {
    return (
      <RecipeDetailView
        recipe={selectedRecipe}
        onBack={() => setSelectedRecipeId(null)}
      />
    );
  }

  const folderEntries = [
    { id: "__ALL__", label: "全部菜谱", count: data.recipes.length, removable: false },
    { id: "__FAV__", label: "我的收藏", count: data.recipes.filter((r) => r.isFavorite).length, removable: false },
    { id: "__UNGROUPED__", label: "未分组", count: data.recipes.filter((r) => !r.folderName).length, removable: false },
    ...data.preferences.recipeFolders.map((name) => ({
      id: name,
      label: name,
      count: data.recipes.filter((r) => r.folderName === name).length,
      removable: true,
    })),
  ];

  return (
    <div className="space-y-4">
      {/* Editable Library Title + Primary Action Bar */}
      <header className="flex flex-wrap items-center justify-between gap-3">
        <div className="flex min-w-0 items-center gap-2">
          {editingTitle ? (
            <div className="flex items-center gap-1.5">
              <input
                type="text"
                autoFocus
                value={titleDraft}
                onChange={(e) => setTitleDraft(e.target.value)}
                onKeyDown={(e) => {
                  if (e.key === "Enter") {
                    updateRecipeLibraryTitle(titleDraft);
                    setEditingTitle(false);
                  }
                }}
                className="rounded-[10px] px-2.5 py-1 text-[20px] font-bold outline-none"
                style={{ backgroundColor: "var(--app-surface)", border: "1px solid var(--app-accent)" }}
              />
              <button
                type="button"
                onClick={() => {
                  updateRecipeLibraryTitle(titleDraft);
                  setEditingTitle(false);
                }}
                className="fg-btn-accent flex h-8 w-8 items-center justify-center cursor-pointer"
              >
                <Check size={15} />
              </button>
            </div>
          ) : (
            <>
              <h1 className="truncate text-[26px] font-bold tracking-tight md:text-[28px]">
                {data.preferences.recipeLibraryTitle}
              </h1>
              <button
                type="button"
                onClick={() => {
                  setTitleDraft(data.preferences.recipeLibraryTitle);
                  setEditingTitle(true);
                }}
                aria-label="修改菜谱库标题"
                className="flex h-7 w-7 items-center justify-center rounded-full opacity-60 hover:opacity-100 cursor-pointer"
                style={{ backgroundColor: "var(--app-surface-secondary)" }}
              >
                <Pencil size={13} />
              </button>
            </>
          )}
        </div>

        <div className="flex flex-wrap items-center gap-2">
          <button
            type="button"
            onClick={() => setGapOpen(true)}
            className="fg-btn-surface inline-flex items-center gap-1.5 px-3.5 py-2 text-[13px] font-semibold cursor-pointer"
          >
            <ShoppingBasket size={14} style={{ color: "var(--app-accent)" }} />
            <span>选菜查缺</span>
          </button>
          <button
            type="button"
            onClick={() => setImportOpen(true)}
            className="fg-btn-surface inline-flex items-center gap-1.5 px-3.5 py-2 text-[13px] font-semibold cursor-pointer"
          >
            <FilePlus2 size={14} style={{ color: "var(--app-accent)" }} />
            <span>导入 SOP</span>
          </button>
          <button
            type="button"
            onClick={() => setEditorOpen(true)}
            className="fg-btn-surface inline-flex items-center gap-1.5 px-3.5 py-2 text-[13px] font-semibold cursor-pointer"
          >
            <Plus size={14} />
            <span>新建</span>
          </button>
          <button
            type="button"
            onClick={() => setDecisionOpen(true)}
            className="fg-btn-accent inline-flex items-center gap-1.5 px-3.5 py-2 text-[13px] font-semibold cursor-pointer"
          >
            <Sparkles size={14} />
            <span>AI 推荐</span>
          </button>
        </div>
      </header>

      {/* Collapsible Recipe Folders Grid */}
      <section className="fg-secondary-card space-y-2.5">
        <div className="flex items-center justify-between">
          <button
            type="button"
            onClick={() => setFoldersExpanded((v) => !v)}
            className="inline-flex items-center gap-1.5 text-[13px] font-bold cursor-pointer"
          >
            <span>菜谱分组</span>
            {foldersExpanded ? <ChevronUp size={15} /> : <ChevronDown size={15} />}
          </button>
          <button
            type="button"
            onClick={() => setFolderModalOpen(true)}
            className="fg-btn-soft inline-flex items-center gap-1 px-2.5 py-1 text-[11px] font-semibold cursor-pointer"
          >
            <FolderPlus size={12} />
            <span>新建分组</span>
          </button>
        </div>

        {foldersExpanded && (
          <div className="grid grid-cols-2 gap-2 sm:grid-cols-3 lg:grid-cols-5">
            {folderEntries.map((f) => {
              const active = selectedFolder === f.id;
              return (
                <div
                  key={f.id}
                  onClick={() => setSelectedFolder(f.id)}
                  className="flex items-center justify-between gap-2 rounded-[14px] px-3 py-2.5 transition-all cursor-pointer"
                  style={
                    active
                      ? { backgroundColor: "var(--app-accent)", color: "#ffffff" }
                      : { backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }
                  }
                >
                  <div className="min-w-0">
                    <div className="truncate text-[13px] font-bold">{f.label}</div>
                    <div className="text-[11px] opacity-75 tabular-nums">{f.count} 道</div>
                  </div>
                  {f.removable && (
                    <button
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        deleteRecipeFolder(f.id);
                        if (selectedFolder === f.id) setSelectedFolder("__ALL__");
                      }}
                      className="rounded-full p-1 opacity-70 hover:opacity-100 cursor-pointer"
                    >
                      <Trash2 size={12} />
                    </button>
                  )}
                </div>
              );
            })}
          </div>
        )}
      </section>

      {/* Quick Filters */}
      <div className="no-scrollbar flex items-center gap-2 overflow-x-auto">
        {(
          [
            ["all", decisionFilter ? "全部" : "全部 · 常做优先"],
            ["favorite", "仅收藏"],
            ["quick15", "15 分钟快手"],
            ["highProtein", "高蛋白 ≥24g"],
            ["ai", "AI 推荐"],
          ] as Array<[QuickFilter, string]>
        ).map(([id, label]) => (
          <SelectableCapsuleChip
            key={id}
            title={label}
            selected={quickFilter === id}
            onClick={() => setQuickFilter(id)}
          />
        ))}
        {decisionFilter && (
          <button
            type="button"
            onClick={() => setDecisionFilter(null)}
            className="fg-btn-soft shrink-0 px-3 py-1.5 text-[12px] font-semibold cursor-pointer"
          >
            清除多维筛选
          </button>
        )}
      </div>

      {webSeedCount > 0 && (
        <div
          className="flex flex-wrap items-center justify-between gap-2 rounded-[16px] px-4 py-2.5 text-[12px]"
          style={{ backgroundColor: "var(--status-soon-soft)", color: "var(--status-soon)" }}
        >
          <span>仅清理内置菜谱，保留自建、导入和 AI 菜谱。</span>
          <button
            type="button"
            onClick={() => cleanupWebSeedRecipes()}
            className="rounded-full px-3 py-1 text-[12px] font-bold text-white cursor-pointer"
            style={{ backgroundColor: "var(--status-urgent)" }}
          >
            一键清理 {webSeedCount} 道内置食谱
          </button>
        </div>
      )}

      {/* Fresh AI Recommendations Shelf */}
      {aiGenerated.length > 0 && (
        <section className="fg-zone-card space-y-3">
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-1.5 text-[15px] font-bold">
              <Sparkles size={16} style={{ color: "var(--app-accent)" }} />
              <span>本次 AI 定制推荐</span>
            </div>
            <button
              type="button"
              onClick={() => setAiGenerated([])}
              className="text-[12px] cursor-pointer"
              style={{ color: "var(--app-text-secondary)" }}
            >
              清空预览
            </button>
          </div>
          <div className="grid grid-cols-1 gap-2.5 md:grid-cols-3">
            {aiGenerated.map((r) => (
              <div key={r.id} className="fg-tile flex flex-col justify-between gap-2.5 p-3.5">
                <div className="space-y-1 cursor-pointer" onClick={() => setSelectedRecipeId(r.id)}>
                  <div className="text-[15px] font-bold">{r.title}</div>
                  <div className="line-clamp-2 text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
                    {r.summary || r.matchReason}
                  </div>
                  <div className="text-[11px] font-semibold tabular-nums" style={{ color: "var(--app-accent)" }}>
                    {Math.round(r.perServingKcal)} kcal · 蛋白 {Math.round(r.perServingProteinG)}g · {r.prepMinutes} 分钟
                  </div>
                </div>
                <div className="flex gap-2">
                  <button
                    type="button"
                    onClick={() => {
                      upsertRecipe(r);
                      setAiGenerated((prev) => prev.filter((x) => x.id !== r.id));
                    }}
                    className="fg-btn-accent flex-1 py-1.5 text-[12px] font-semibold cursor-pointer"
                  >
                    收入菜谱库
                  </button>
                  <button
                    type="button"
                    onClick={() => setSelectedRecipeId(r.id)}
                    className="fg-btn-surface px-3 py-1.5 text-[12px] font-medium cursor-pointer"
                  >
                    详情
                  </button>
                </div>
              </div>
            ))}
          </div>
        </section>
      )}

      {/* Recipe Cards Grid */}
      {evaluatedList.length === 0 ? (
        <AppEmptyPlaceholder
          icon="book"
          title="当前分组暂无菜谱"
          subtitle="点击上方导入 SOP 文案、新建菜谱或让 AI 根据冰箱库存生成。"
        />
      ) : (
        <div className="grid grid-cols-1 gap-3 md:grid-cols-2 xl:grid-cols-3">
          {evaluatedList.map((res) => {
            const { recipe } = res;
            const matchPct = Math.round(res.mainMatchRatio * 100);
            return (
              <article
                key={recipe.id}
                onClick={() => setSelectedRecipeId(recipe.id)}
                className="fg-secondary-card flex flex-col justify-between gap-3 transition-transform active:scale-[0.99] hover:shadow-md cursor-pointer"
              >
                <div className="space-y-2">
                  <div className="flex items-start justify-between gap-2">
                    <h3 className="text-[16px] font-bold leading-snug">{recipe.title}</h3>
                    <button
                      type="button"
                      aria-label="收藏菜谱"
                      onClick={(e) => {
                        e.stopPropagation();
                        toggleRecipeFavorite(recipe.id);
                      }}
                      className="shrink-0 p-1 cursor-pointer"
                    >
                      <Heart
                        size={16}
                        fill={recipe.isFavorite ? "var(--status-urgent)" : "none"}
                        color={recipe.isFavorite ? "var(--status-urgent)" : "var(--app-text-tertiary)"}
                      />
                    </button>
                  </div>

                  {(counts.get(recipe.id) ?? 0) > 0 && (
                    <div className="text-[12px] font-semibold tabular-nums" style={{ color: "var(--app-accent)" }}>
                      做过 {counts.get(recipe.id)} 次
                    </div>
                  )}
                  {res.expiringMatchedNames.length > 0 && (
                    <div
                      className="inline-flex items-center gap-1 rounded-full px-2.5 py-0.5 text-[11px] font-semibold"
                      style={{ backgroundColor: "var(--status-soon-soft)", color: "var(--status-soon)" }}
                    >
                      优先消耗临期：{res.expiringMatchedNames.slice(0, 2).join("、")}
                    </div>
                  )}

                  <p className="line-clamp-2 text-[12px] leading-relaxed" style={{ color: "var(--app-text-secondary)" }}>
                    {res.reasonText}
                  </p>
                </div>

                <div
                  className="flex items-center justify-between border-t pt-2.5 text-[12px]"
                  style={{ borderColor: "var(--app-border-subtle)" }}
                >
                  <div className="flex items-center gap-2.5 tabular-nums" style={{ color: "var(--app-text-secondary)" }}>
                    <span className="inline-flex items-center gap-1">
                      <Clock size={12} />
                      {recipe.prepMinutes}分
                    </span>
                    <span className="font-semibold" style={{ color: "var(--app-text-primary)" }}>
                      {Math.round(recipe.perServingKcal)} kcal
                    </span>
                    <span>蛋白 {Math.round(recipe.perServingProteinG)}g</span>
                  </div>
                  <span
                    className="rounded-full px-2 py-0.5 text-[11px] font-bold tabular-nums"
                    style={
                      matchPct >= 80
                        ? { backgroundColor: "var(--status-fresh-soft)", color: "var(--status-fresh)" }
                        : matchPct >= 40
                          ? { backgroundColor: "var(--status-soon-soft)", color: "var(--status-soon)" }
                          : { backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-secondary)" }
                    }
                  >
                    库存 {matchPct}%
                  </span>
                </div>
              </article>
            );
          })}
        </div>
      )}

      {/* Sheets */}
      <MissingIngredientsSheet open={gapOpen} onClose={() => setGapOpen(false)} />
      <RecipeImportSheet
        open={importOpen}
        onClose={() => setImportOpen(false)}
        onImported={(r) => setSelectedRecipeId(r.id)}
      />
      <RecipeEditorSheet open={editorOpen} onClose={() => setEditorOpen(false)} />
      <QuickDecisionSheet
        open={decisionOpen}
        onClose={() => setDecisionOpen(false)}
        onGenerated={(list) => setAiGenerated(list)}
        onApplyLocalFilter={(f) => setDecisionFilter(f)}
      />

      <ModalSheet
        open={folderModalOpen}
        onClose={() => setFolderModalOpen(false)}
        title="新建菜谱分组"
        footer={
          <div className="flex justify-end gap-2">
            <button type="button" onClick={() => setFolderModalOpen(false)} className="fg-btn-surface px-4 py-2 text-[13px] cursor-pointer">
              取消
            </button>
            <button
              type="button"
              onClick={() => {
                if (addRecipeFolder(newFolderName)) {
                  setNewFolderName("");
                  setFolderModalOpen(false);
                }
              }}
              className="fg-btn-accent px-4 py-2 text-[13px] font-semibold cursor-pointer"
            >
              创建
            </button>
          </div>
        }
      >
        <input
          type="text"
          autoFocus
          placeholder="例如：减脂高蛋白、周末拿手菜、快手早餐"
          value={newFolderName}
          onChange={(e) => setNewFolderName(e.target.value)}
          className="w-full rounded-[12px] px-3.5 py-2.5 text-[14px] outline-none"
          style={{ backgroundColor: "var(--app-surface)" }}
        />
      </ModalSheet>
    </div>
  );
}
