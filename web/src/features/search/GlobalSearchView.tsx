import React, { useMemo, useState } from "react";
import { BookOpen, Refrigerator, Search, X } from "lucide-react";
import {
  AppEmptyPlaceholder,
  ExpiryPillBadge,
  IngredientCoverView,
} from "../../components/CommonUI";
import { useFreshGrid } from "../../data/store";
import { matchesSearchQuery } from "../../domain/recipeMatcher";
import { expiryBadgeText, urgencyForExpiry } from "../../domain/shelfLifeCalculator";
import { formatInventoryAmount, InventoryItem, RecipeRecord } from "../../domain/types";
import { ItemDetailSheet } from "../fridge/ItemDetailSheet";
import { ItemEditorSheet } from "../fridge/ItemEditorSheet";
import { RecipeDetailView } from "../recommend/RecipeDetailView";

export function GlobalSearchView() {
  const { data } = useFreshGrid();
  const [query, setQuery] = useState("");
  const [selectedItem, setSelectedItem] = useState<InventoryItem | null>(null);
  const [editingItem, setEditingItem] = useState<InventoryItem | null>(null);
  const [selectedRecipe, setSelectedRecipe] = useState<RecipeRecord | null>(null);

  const trimmed = query.trim();

  const matchedItems = useMemo(() => {
    if (!trimmed) return [];
    return data.items.filter(
      (i) =>
        i.statusRaw === "active" &&
        (matchesSearchQuery(trimmed, i.name, i.categoryTag, data.aliases) ||
          (i.brand && i.brand.toLowerCase().includes(trimmed.toLowerCase()))),
    );
  }, [data.items, data.aliases, trimmed]);

  const matchedRecipes = useMemo(() => {
    if (!trimmed) return [];
    const low = trimmed.toLowerCase();
    return data.recipes.filter(
      (r) =>
        r.title.toLowerCase().includes(low) ||
        r.summary.toLowerCase().includes(low) ||
        r.ingredients.some((ing) => matchesSearchQuery(trimmed, ing.name, "other", data.aliases)),
    );
  }, [data.recipes, data.aliases, trimmed]);

  if (selectedRecipe) {
    const live = data.recipes.find((r) => r.id === selectedRecipe.id) ?? selectedRecipe;
    return <RecipeDetailView recipe={live} onBack={() => setSelectedRecipe(null)} />;
  }

  return (
    <div className="space-y-4">
      <header className="space-y-3">
        <h1 className="text-[26px] font-bold tracking-tight md:text-[28px]">全局搜索</h1>
        <div className="relative">
          <Search
            size={18}
            className="pointer-events-none absolute top-1/2 left-4 -translate-y-1/2"
            style={{ color: "var(--app-text-tertiary)" }}
          />
          <input
            type="text"
            autoFocus
            value={query}
            onChange={(e) => setQuery(e.target.value)}
            placeholder="搜冰箱食材、菜谱名、同义词（如搜「番茄」命中西红柿与相关菜谱）"
            className="w-full rounded-full py-3 pr-11 pl-11 text-[15px] outline-none shadow-xs"
            style={{
              backgroundColor: "var(--app-surface)",
              border: "1px solid var(--app-border-subtle)",
              color: "var(--app-text-primary)",
            }}
          />
          {query && (
            <button
              type="button"
              onClick={() => setQuery("")}
              className="absolute top-1/2 right-3 -translate-y-1/2 rounded-full p-1 cursor-pointer"
              style={{ color: "var(--app-text-secondary)" }}
            >
              <X size={16} />
            </button>
          )}
        </div>
      </header>

      {!trimmed ? (
        <AppEmptyPlaceholder
          icon="magnifyingglass"
          title="支持语义别名与同族食材检索"
          subtitle="例如搜索「牛肉」「鸡蛋」「西红柿」，同时列出在库库存与可用菜谱。"
        />
      ) : matchedItems.length === 0 && matchedRecipes.length === 0 ? (
        <AppEmptyPlaceholder
          icon="magnifyingglass"
          title={`未找到与「${trimmed}」相关的内容`}
          subtitle="可以尝试换个简称或检查是否在厨房中配置自定义同义词。"
        />
      ) : (
        <div className="space-y-5">
          {matchedItems.length > 0 && (
            <section className="space-y-2.5">
              <div className="flex items-center gap-2 text-[14px] font-bold">
                <Refrigerator size={16} style={{ color: "var(--app-accent)" }} />
                <span>冰箱库存（{matchedItems.length}）</span>
              </div>
              <div className="grid grid-cols-1 gap-2.5 md:grid-cols-2">
                {matchedItems.map((item) => {
                  const zone = data.zones.find((z) => z.id === item.zoneId);
                  return (
                    <button
                      key={item.id}
                      type="button"
                      onClick={() => setSelectedItem(item)}
                      className="fg-compact-card flex items-center gap-3 text-left cursor-pointer"
                    >
                      <IngredientCoverView item={item} size={44} />
                      <div className="min-w-0 flex-1">
                        <div className="truncate text-[14px] font-bold">{item.name}</div>
                        <div className="text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
                          {zone?.name ?? "未分区"} · {formatInventoryAmount(item)}
                        </div>
                      </div>
                      <ExpiryPillBadge
                        text={expiryBadgeText(item.expiryAtMs)}
                        urgency={urgencyForExpiry(item.expiryAtMs)}
                      />
                    </button>
                  );
                })}
              </div>
            </section>
          )}

          {matchedRecipes.length > 0 && (
            <section className="space-y-2.5">
              <div className="flex items-center gap-2 text-[14px] font-bold">
                <BookOpen size={16} style={{ color: "var(--app-accent)" }} />
                <span>菜谱库（{matchedRecipes.length}）</span>
              </div>
              <div className="grid grid-cols-1 gap-2.5 md:grid-cols-2">
                {matchedRecipes.map((r) => (
                  <button
                    key={r.id}
                    type="button"
                    onClick={() => setSelectedRecipe(r)}
                    className="fg-compact-card text-left cursor-pointer"
                  >
                    <div className="text-[15px] font-bold">{r.title}</div>
                    <div className="mt-1 line-clamp-1 text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
                      {r.summary || r.ingredients.slice(0, 5).map((i) => i.name).join("、")}
                    </div>
                    <div className="mt-1.5 text-[11px] font-semibold tabular-nums" style={{ color: "var(--app-accent)" }}>
                      {Math.round(r.perServingKcal)} kcal/份 · {r.prepMinutes} 分钟
                    </div>
                  </button>
                ))}
              </div>
            </section>
          )}
        </div>
      )}

      <ItemDetailSheet
        item={selectedItem ? data.items.find((x) => x.id === selectedItem.id) ?? null : null}
        onClose={() => setSelectedItem(null)}
        onEdit={(it) => {
          setSelectedItem(null);
          setEditingItem(it);
        }}
      />

      <ItemEditorSheet
        open={editingItem !== null}
        onClose={() => setEditingItem(null)}
        editingItem={editingItem}
      />
    </div>
  );
}
