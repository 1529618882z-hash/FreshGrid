import {
  allMatchingItems,
  canonicalCore,
  expandAlternatives,
  hasAlwaysAvailableFallback,
  InventoryMatchGroup,
  InventoryMatchKind,
  isAlwaysAvailableBasic,
  prepareInventory,
} from "./recipeMatcher";
import {
  formatIngredientAmount,
  formatInventoryAmount,
  IngredientAliasRule,
  InventoryItem,
  MeasurementUnit,
  parseFlexibleUnit,
  RecipeRecord,
  UNIT_META,
} from "./types";

export interface RecipeSelectionItem {
  recipe: RecipeRecord;
  servings: number;
}

export type IngredientGapStatus =
  | "missing"
  | "insufficient"
  | "lowStock"
  | "verifyAmount"
  | "substitute"
  | "sufficient";

export const GAP_STATUS_TITLES: Record<IngredientGapStatus, string> = {
  missing: "缺货",
  insufficient: "余量不足",
  lowStock: "库存见底",
  verifyAmount: "核对余量",
  substitute: "可替代",
  sufficient: "充足",
};

export interface RecipeIngredientUsage {
  recipeTitle: string;
  amountText: string;
}

export interface IngredientGapEntry {
  id: string;
  displayName: string;
  isPantrySeasoning: boolean;
  isOptional: boolean;
  requiredText: string;
  missingText: string | null;
  stockSummaryText: string | null;
  matchedItemNames: string[];
  isFlexibleMatch: boolean;
  status: IngredientGapStatus;
  usages: RecipeIngredientUsage[];
  suggestedRestockAmount: number | null;
  suggestedRestockUnit: MeasurementUnit | null;
}

export interface RecipeGapReport {
  selections: RecipeSelectionItem[];
  entries: IngredientGapEntry[];
  missingMainCount: number;
  missingSeasoningCount: number;
  attentionMainCount: number;
  sufficientMainCount: number;
}

type QuantityDimension =
  | { kind: "mass" }
  | { kind: "volume" }
  | { kind: "discrete"; unit: string }
  | { kind: "unquantified" };

interface NormalizedQty {
  dimension: QuantityDimension;
  baseAmount: number;
}

interface Accumulator {
  key: string;
  displayName: string;
  rawQueryNames: string[];
  allSeasoning: boolean;
  allOptional: boolean;
  massGrams: number;
  volumeMl: number;
  discreteTotals: Record<string, number>;
  discreteOrder: string[];
  hasUnquantified: boolean;
  usages: RecipeIngredientUsage[];
}

interface RemainingStock {
  dimension: QuantityDimension;
  originalBase: number;
  remainingBase: number;
}

function sameDimension(a: QuantityDimension, b: QuantityDimension): boolean {
  if (a.kind !== b.kind) return false;
  if (a.kind === "discrete" && b.kind === "discrete") return a.unit === b.unit;
  return true;
}

function round1(v: number): number {
  return Math.round(v * 10) / 10;
}

function formatNum(v: number): string {
  const r = round1(v);
  return Number.isInteger(r) ? String(r) : r.toFixed(1);
}

function normalizeQuantity(amount: number, unit: string, isSeasoning: boolean): NormalizedQty {
  const u = unit.trim().toLowerCase();
  if (amount <= 0 || u === "适量" || (isSeasoning && !u && amount <= 0)) {
    return { dimension: { kind: "unquantified" }, baseAmount: 0 };
  }
  if (["g", "克", "gram", "grams"].includes(u)) return { dimension: { kind: "mass" }, baseAmount: amount };
  if (["kg", "千克", "公斤", "kilogram"].includes(u)) return { dimension: { kind: "mass" }, baseAmount: amount * 1000 };
  if (u === "斤") return { dimension: { kind: "mass" }, baseAmount: amount * 500 };
  if (u === "两") return { dimension: { kind: "mass" }, baseAmount: amount * 50 };
  if (["ml", "毫升", "milliliter"].includes(u)) return { dimension: { kind: "volume" }, baseAmount: amount };
  if (["l", "升", "liter"].includes(u)) return { dimension: { kind: "volume" }, baseAmount: amount * 1000 };
  if (["个", "枚", "只", "颗", "piece"].includes(u)) return { dimension: { kind: "discrete", unit: "个" }, baseAmount: amount };
  if (["袋", "包", "pack"].includes(u)) return { dimension: { kind: "discrete", unit: "袋" }, baseAmount: amount };
  if (["瓶", "bottle"].includes(u)) return { dimension: { kind: "discrete", unit: "瓶" }, baseAmount: amount };
  if (["份", "serving"].includes(u)) return { dimension: { kind: "discrete", unit: "份" }, baseAmount: amount };
  if (["勺", "大勺", "汤匙", "tbsp"].includes(u)) return { dimension: { kind: "discrete", unit: "勺" }, baseAmount: amount };
  if (["小勺", "茶匙", "tsp"].includes(u)) return { dimension: { kind: "discrete", unit: "小勺" }, baseAmount: amount };
  return { dimension: { kind: "discrete", unit: u ? unit.trim() : "份" }, baseAmount: amount };
}

function formatDimensionAmount(dim: QuantityDimension, baseAmount: number): string {
  if (dim.kind === "mass") {
    return baseAmount >= 1000 ? `${formatNum(baseAmount / 1000)}kg` : `${formatNum(baseAmount)}g`;
  }
  if (dim.kind === "volume") {
    return baseAmount >= 1000 ? `${formatNum(baseAmount / 1000)}L` : `${formatNum(baseAmount)}ml`;
  }
  if (dim.kind === "discrete") return `${formatNum(baseAmount)}${dim.unit}`;
  return "适量";
}

function suggestedRestock(qty: NormalizedQty | null): { amount: number | null; unit: MeasurementUnit | null } {
  if (!qty || qty.baseAmount <= 0) return { amount: null, unit: null };
  if (qty.dimension.kind === "mass") {
    return qty.baseAmount >= 1000
      ? { amount: round1(qty.baseAmount / 1000), unit: "kg" }
      : { amount: round1(qty.baseAmount), unit: "g" };
  }
  if (qty.dimension.kind === "volume") {
    return qty.baseAmount >= 1000
      ? { amount: round1(qty.baseAmount / 1000), unit: "l" }
      : { amount: round1(qty.baseAmount), unit: "ml" };
  }
  if (qty.dimension.kind === "discrete") {
    return { amount: round1(qty.baseAmount), unit: parseFlexibleUnit(qty.dimension.unit) };
  }
  return { amount: null, unit: null };
}

function singleQuantifiedDimension(acc: Accumulator): NormalizedQty | null {
  const count = (acc.massGrams > 0 ? 1 : 0) + (acc.volumeMl > 0 ? 1 : 0) + acc.discreteOrder.length;
  if (count !== 1) return null;
  if (acc.massGrams > 0) return { dimension: { kind: "mass" }, baseAmount: acc.massGrams };
  if (acc.volumeMl > 0) return { dimension: { kind: "volume" }, baseAmount: acc.volumeMl };
  const u = acc.discreteOrder[0];
  if (u && acc.discreteTotals[u] > 0) {
    return { dimension: { kind: "discrete", unit: u }, baseAmount: acc.discreteTotals[u] };
  }
  return null;
}

function formatRequiredSummary(acc: Accumulator): string {
  const parts: string[] = [];
  if (acc.massGrams > 0) parts.push(formatDimensionAmount({ kind: "mass" }, acc.massGrams));
  if (acc.volumeMl > 0) parts.push(formatDimensionAmount({ kind: "volume" }, acc.volumeMl));
  for (const u of acc.discreteOrder) {
    if (acc.discreteTotals[u] > 0) {
      parts.push(formatDimensionAmount({ kind: "discrete", unit: u }, acc.discreteTotals[u]));
    }
  }
  if (parts.length === 0) return "适量";
  if (acc.hasUnquantified) parts.push("适量");
  return parts.join(" + ");
}

function sortPriority(status: IngredientGapStatus): number {
  switch (status) {
    case "missing": return 0;
    case "insufficient": return 1;
    case "lowStock": return 2;
    case "verifyAmount": return 3;
    case "substitute": return 4;
    case "sufficient": return 5;
  }
}

export function gapStatusNeedsPurchase(s: IngredientGapStatus): boolean {
  return s === "missing" || s === "insufficient";
}

export function gapStatusNeedsAttention(s: IngredientGapStatus): boolean {
  return s === "lowStock" || s === "verifyAmount" || s === "substitute";
}

export function analyzeRecipeGaps(
  selections: RecipeSelectionItem[],
  inventory: InventoryItem[],
  aliases: IngredientAliasRule[] = [],
): RecipeGapReport {
  if (selections.length === 0) {
    return {
      selections: [],
      entries: [],
      missingMainCount: 0,
      missingSeasoningCount: 0,
      attentionMainCount: 0,
      sufficientMainCount: 0,
    };
  }

  const order: string[] = [];
  const buckets = new Map<string, Accumulator>();

  for (const sel of selections) {
    const scale = Math.max(1, sel.servings) / Math.max(1, sel.recipe.baseServings);
    for (const ing of sel.recipe.ingredients) {
      const trimmed = ing.name.trim();
      if (!trimmed || isAlwaysAvailableBasic(trimmed)) continue;

      const primaryAlt = expandAlternatives(trimmed)[0] ?? trimmed;
      const core = canonicalCore(primaryAlt);
      const key = core || trimmed.toLowerCase();

      const norm = normalizeQuantity(Math.max(0, ing.amount * scale), ing.unit, ing.isPantrySeasoning);
      const usageText = formatIngredientAmount(ing, scale);

      const existing = buckets.get(key);
      if (existing) {
        if (!existing.rawQueryNames.includes(trimmed)) existing.rawQueryNames.push(trimmed);
        if (trimmed.length < existing.displayName.length) existing.displayName = trimmed;
        existing.allSeasoning = existing.allSeasoning && ing.isPantrySeasoning;
        existing.allOptional = existing.allOptional && ing.isOptional;
        if (norm.dimension.kind === "mass") existing.massGrams += norm.baseAmount;
        else if (norm.dimension.kind === "volume") existing.volumeMl += norm.baseAmount;
        else if (norm.dimension.kind === "discrete") {
          const u = norm.dimension.unit;
          if (existing.discreteTotals[u] === undefined) existing.discreteOrder.push(u);
          existing.discreteTotals[u] = (existing.discreteTotals[u] ?? 0) + norm.baseAmount;
        } else {
          existing.hasUnquantified = true;
        }
        const prevUsage = existing.usages.find((u) => u.recipeTitle === sel.recipe.title);
        if (prevUsage) prevUsage.amountText = `${prevUsage.amountText}+${usageText}`;
        else existing.usages.push({ recipeTitle: sel.recipe.title, amountText: usageText });
      } else {
        const acc: Accumulator = {
          key,
          displayName: trimmed,
          rawQueryNames: [trimmed],
          allSeasoning: ing.isPantrySeasoning,
          allOptional: ing.isOptional,
          massGrams: norm.dimension.kind === "mass" ? norm.baseAmount : 0,
          volumeMl: norm.dimension.kind === "volume" ? norm.baseAmount : 0,
          discreteTotals: norm.dimension.kind === "discrete" ? { [norm.dimension.unit]: norm.baseAmount } : {},
          discreteOrder: norm.dimension.kind === "discrete" ? [norm.dimension.unit] : [],
          hasUnquantified: norm.dimension.kind === "unquantified",
          usages: [{ recipeTitle: sel.recipe.title, amountText: usageText }],
        };
        buckets.set(key, acc);
        order.push(key);
      }
    }
  }

  const prepared = prepareInventory(inventory, aliases);
  const stockPool = new Map<string, RemainingStock>();
  for (const e of prepared.entries) {
    if (e.item.measureModeRaw === "exact") {
      const n = normalizeQuantity(e.item.quantity, UNIT_META[e.item.unitRaw].symbol, false);
      stockPool.set(e.item.id, {
        dimension: n.dimension,
        originalBase: n.baseAmount,
        remainingBase: n.baseAmount,
      });
    }
  }

  const planned = order
    .map((key, index) => {
      const acc = buckets.get(key)!;
      const matchGroup = allMatchingItems(acc.rawQueryNames, prepared);
      return { index, acc, matchGroup };
    })
    .sort((a, b) => {
      if (a.matchGroup.tier !== b.matchGroup.tier) return a.matchGroup.tier - b.matchGroup.tier;
      if (a.acc.allSeasoning !== b.acc.allSeasoning) return a.acc.allSeasoning ? 1 : -1;
      if (a.acc.allOptional !== b.acc.allOptional) return a.acc.allOptional ? 1 : -1;
      return a.index - b.index;
    });

  const reserveFromPool = (needed: number, ids: string[]) => {
    let left = needed;
    for (const id of ids) {
      if (left <= 0) break;
      const entry = stockPool.get(id);
      if (!entry || entry.remainingBase <= 0) continue;
      const take = Math.min(entry.remainingBase, left);
      entry.remainingBase = Math.max(0, entry.remainingBase - take);
      left -= take;
    }
  };

  const buildEntry = (acc: Accumulator, matchGroup: InventoryMatchGroup): IngredientGapEntry => {
    const requiredText = formatRequiredSummary(acc);
    const singleDim = singleQuantifiedDimension(acc);

    if (matchGroup.items.length === 0) {
      const restock = suggestedRestock(singleDim);
      return {
        id: acc.key,
        displayName: acc.displayName,
        isPantrySeasoning: acc.allSeasoning,
        isOptional: acc.allOptional,
        requiredText,
        missingText: requiredText === "适量" ? "缺货" : `需买 ${requiredText}`,
        stockSummaryText: null,
        matchedItemNames: [],
        isFlexibleMatch: false,
        status: "missing",
        usages: acc.usages,
        suggestedRestockAmount: restock.amount,
        suggestedRestockUnit: restock.unit,
      };
    }

    const matchedItems = matchGroup.items;
    const matchKind: InventoryMatchKind = matchGroup.matchKind;
    const isFlexible = matchKind !== "exact";
    const isSubstitute = matchKind === "substitute";
    const okStatus: IngredientGapStatus = isSubstitute ? "substitute" : "sufficient";
    const uniqueNames = Array.from(new Set(matchedItems.map((i) => i.name)));
    const namesLabel = uniqueNames.slice(0, 2).join("、");
    const showNames =
      matchKind === "subtype" ||
      (uniqueNames.length === 1 && uniqueNames[0] !== acc.displayName) ||
      uniqueNames.length > 1;
    const stockLabelPrefix = isSubstitute
      ? `可替代：${uniqueNames.join("、")} `
      : showNames
        ? `库内 ${namesLabel} `
        : "库内 ";
    const exactItems = matchedItems.filter((i) => i.measureModeRaw === "exact");
    const mixedDesc = matchedItems
      .slice(0, 3)
      .map((i) => (matchedItems.length > 1 ? `${i.name} ${formatInventoryAmount(i)}` : formatInventoryAmount(i)))
      .join(" + ");
    const onlyLowNonExact =
      matchedItems.length > 0 &&
      matchedItems.every(
        (i) =>
          (i.measureModeRaw === "fuzzyLevel" && i.fuzzyLevelRaw === "low") ||
          (i.measureModeRaw === "percentage" && i.remainingPercent <= 20),
      );

    if (!singleDim) {
      const stockDesc = stockLabelPrefix + mixedDesc;
      if (onlyLowNonExact) {
        return {
          id: acc.key, displayName: acc.displayName, isPantrySeasoning: acc.allSeasoning,
          isOptional: acc.allOptional, requiredText, missingText: null, stockSummaryText: stockDesc,
          matchedItemNames: uniqueNames, isFlexibleMatch: isFlexible, status: "lowStock",
          usages: acc.usages, suggestedRestockAmount: null, suggestedRestockUnit: null,
        };
      }
      const mixedCount = (acc.massGrams > 0 ? 1 : 0) + (acc.volumeMl > 0 ? 1 : 0) + acc.discreteOrder.length;
      return {
        id: acc.key, displayName: acc.displayName, isPantrySeasoning: acc.allSeasoning,
        isOptional: acc.allOptional, requiredText, missingText: null, stockSummaryText: stockDesc,
        matchedItemNames: uniqueNames, isFlexibleMatch: isFlexible,
        status: mixedCount > 1 ? "verifyAmount" : okStatus,
        usages: acc.usages, suggestedRestockAmount: null, suggestedRestockUnit: null,
      };
    }

    const convertibleIds: string[] = [];
    let convertibleRemaining = 0;
    let allocatedElsewhere = 0;
    let hasConvertibleExact = false;
    let hasInconvertible = false;

    for (const item of matchedItems) {
      if (item.measureModeRaw === "exact") {
        const poolEntry = stockPool.get(item.id);
        if (poolEntry && sameDimension(poolEntry.dimension, singleDim.dimension)) {
          convertibleIds.push(item.id);
          convertibleRemaining += poolEntry.remainingBase;
          allocatedElsewhere += Math.max(0, poolEntry.originalBase - poolEntry.remainingBase);
          hasConvertibleExact = true;
        } else {
          hasInconvertible = true;
        }
      } else {
        hasInconvertible = true;
      }
    }

    if (hasConvertibleExact && !hasInconvertible) {
      const formattedStock = formatDimensionAmount(singleDim.dimension, convertibleRemaining);
      const hasShared = allocatedElsewhere > 0.01;
      const sharedSuffix = hasShared
        ? `（已供他菜 ${formatDimensionAmount(singleDim.dimension, allocatedElsewhere)}）`
        : "";
      const qtyPrefix = hasShared ? "剩 " : "";
      const joinedNames = uniqueNames.slice(0, 3).join("、");
      const stockDesc =
        matchKind === "substitute"
          ? `可替代「${uniqueNames[0] ?? joinedNames}」${qtyPrefix}${formattedStock}${sharedSuffix}`
          : matchKind === "exact" && uniqueNames.length === 1 && uniqueNames[0] === acc.displayName
            ? `库内 ${qtyPrefix}${formattedStock}${sharedSuffix}`
            : `库内 ${joinedNames} ${qtyPrefix}${formattedStock}${sharedSuffix}`;

      reserveFromPool(singleDim.baseAmount, convertibleIds);

      if (convertibleRemaining + 0.01 < singleDim.baseAmount) {
        const deficit = Math.max(0, singleDim.baseAmount - convertibleRemaining);
        const restock = suggestedRestock({ dimension: singleDim.dimension, baseAmount: deficit });
        return {
          id: acc.key, displayName: acc.displayName, isPantrySeasoning: acc.allSeasoning,
          isOptional: acc.allOptional, requiredText,
          missingText: `还差 ${formatDimensionAmount(singleDim.dimension, deficit)}`,
          stockSummaryText: stockDesc, matchedItemNames: uniqueNames, isFlexibleMatch: isFlexible,
          status: "insufficient", usages: acc.usages,
          suggestedRestockAmount: restock.amount, suggestedRestockUnit: restock.unit,
        };
      }
      return {
        id: acc.key, displayName: acc.displayName, isPantrySeasoning: acc.allSeasoning,
        isOptional: acc.allOptional, requiredText, missingText: null, stockSummaryText: stockDesc,
        matchedItemNames: uniqueNames, isFlexibleMatch: isFlexible, status: okStatus,
        usages: acc.usages, suggestedRestockAmount: null, suggestedRestockUnit: null,
      };
    }

    const stockDesc = stockLabelPrefix + mixedDesc;
    if (onlyLowNonExact) {
      return {
        id: acc.key, displayName: acc.displayName, isPantrySeasoning: acc.allSeasoning,
        isOptional: acc.allOptional, requiredText, missingText: null, stockSummaryText: stockDesc,
        matchedItemNames: uniqueNames, isFlexibleMatch: isFlexible, status: "lowStock",
        usages: acc.usages, suggestedRestockAmount: null, suggestedRestockUnit: null,
      };
    }
    if (exactItems.length === 0) {
      return {
        id: acc.key, displayName: acc.displayName, isPantrySeasoning: acc.allSeasoning,
        isOptional: acc.allOptional, requiredText, missingText: null, stockSummaryText: stockDesc,
        matchedItemNames: uniqueNames, isFlexibleMatch: isFlexible, status: okStatus,
        usages: acc.usages, suggestedRestockAmount: null, suggestedRestockUnit: null,
      };
    }
    if (hasConvertibleExact && convertibleRemaining + 0.01 >= singleDim.baseAmount) {
      reserveFromPool(singleDim.baseAmount, convertibleIds);
      return {
        id: acc.key, displayName: acc.displayName, isPantrySeasoning: acc.allSeasoning,
        isOptional: acc.allOptional, requiredText, missingText: null, stockSummaryText: stockDesc,
        matchedItemNames: uniqueNames, isFlexibleMatch: isFlexible, status: okStatus,
        usages: acc.usages, suggestedRestockAmount: null, suggestedRestockUnit: null,
      };
    }
    if (hasConvertibleExact) reserveFromPool(convertibleRemaining, convertibleIds);
    return {
      id: acc.key, displayName: acc.displayName, isPantrySeasoning: acc.allSeasoning,
      isOptional: acc.allOptional, requiredText, missingText: null, stockSummaryText: stockDesc,
      matchedItemNames: uniqueNames, isFlexibleMatch: isFlexible, status: "verifyAmount",
      usages: acc.usages, suggestedRestockAmount: null, suggestedRestockUnit: null,
    };
  };

  const entries: IngredientGapEntry[] = [];
  for (const row of planned) {
    if (
      row.matchGroup.items.length === 0 &&
      row.acc.rawQueryNames.every((q) => hasAlwaysAvailableFallback(q))
    ) {
      continue;
    }
    entries.push(buildEntry(row.acc, row.matchGroup));
  }

  entries.sort((a, b) => {
    const rA = sortPriority(a.status);
    const rB = sortPriority(b.status);
    if (rA !== rB) return rA - rB;
    if (a.isPantrySeasoning !== b.isPantrySeasoning) return a.isPantrySeasoning ? 1 : -1;
    if (a.isOptional !== b.isOptional) return a.isOptional ? 1 : -1;
    return a.displayName.localeCompare(b.displayName, "zh-CN");
  });

  return {
    selections,
    entries,
    missingMainCount: entries.filter((e) => !e.isPantrySeasoning && !e.isOptional && gapStatusNeedsPurchase(e.status)).length,
    missingSeasoningCount: entries.filter((e) => e.isPantrySeasoning && !e.isOptional && gapStatusNeedsPurchase(e.status)).length,
    attentionMainCount: entries.filter((e) => !e.isPantrySeasoning && !e.isOptional && gapStatusNeedsAttention(e.status)).length,
    sufficientMainCount: entries.filter((e) => !e.isPantrySeasoning && !e.isOptional && e.status === "sufficient").length,
  };
}

export function formatShoppingList(
  report: RecipeGapReport,
  checkedIds: Set<string> = new Set(),
  includeSeasonings = true,
  includeOptional = false,
): string {
  const visible = report.entries.filter((e) => {
    if (e.isPantrySeasoning && !includeSeasonings) return false;
    if (e.isOptional && !includeOptional) return false;
    return true;
  });
  const toBuy = visible.filter((e) => gapStatusNeedsPurchase(e.status) && !checkedIds.has(e.id));
  const toCheck = visible.filter(
    (e) => (e.status === "lowStock" || e.status === "verifyAmount") && !checkedIds.has(e.id),
  );

  const lines: string[] = ["【鸡面家的饭 · 缺料采购清单】"];
  lines.push(
    `已选菜谱：${report.selections.map((s) => `${s.recipe.title} ${s.servings}份`).join("、")}`,
  );
  if (toBuy.length === 0 && toCheck.length === 0) {
    lines.push("", "当前所选菜谱食材齐备，无需额外采购。");
    return lines.join("\n");
  }

  const fmtLine = (item: IngredientGapEntry) => {
    const opt = item.isOptional ? "（可选）" : "";
    if (item.status === "insufficient" && item.missingText && item.stockSummaryText) {
      return `- ${item.displayName}${opt} ${item.missingText}（共需 ${item.requiredText}，${item.stockSummaryText}）`;
    }
    return `- ${item.displayName}${opt} ${item.requiredText}`;
  };

  const buyMains = toBuy.filter((e) => !e.isPantrySeasoning);
  const buySeasonings = toBuy.filter((e) => e.isPantrySeasoning);
  if (buyMains.length > 0) {
    lines.push("", "需采购主辅料：", ...buyMains.map(fmtLine));
  }
  if (buySeasonings.length > 0) {
    lines.push("", "需补基础调料：", ...buySeasonings.map(fmtLine));
  }
  if (toCheck.length > 0) {
    lines.push(
      "",
      "待核对或即将见底：",
      ...toCheck.map((i) => `- ${i.displayName} 需 ${i.requiredText}（${i.stockSummaryText ?? ""}）`),
    );
  }
  return lines.join("\n");
}
