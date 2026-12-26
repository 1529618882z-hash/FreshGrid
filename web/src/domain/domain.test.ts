import { cookingCounts, rollbackCounts, withoutClearedSeeds } from "./recipeLibrary";
import { posterContent } from "../features/recommend/recipePoster";
import { describe, expect, it } from "vitest";
import { formatRecipeAsSOP, parseLocalRecipeText, estimateIngredientKcal } from "./localRecipeTextParser";
import { allocateBudgets, computeFastingStatus, suggestedSkippedSlots } from "./nutritionBudgetCalculator";
import { analyzeRecipeGaps, formatShoppingList } from "./recipeGapAnalyzer";
import {
  bestMatch,
  buildDeductionCandidates,
  buildSilentDeductionPlan,
  canonicalCore,
  evaluateRecipe,
  hasAlwaysAvailableFallback,
  ingredientMatchState,
  isAlwaysAvailableBasic,
  matchesSearchQuery,
  prepareInventory,
} from "./recipeMatcher";
import { urgencyForExpiry } from "./shelfLifeCalculator";
import {
  calculateStapleNutrition,
  DEFAULT_STAPLE_PRESET,
  formatStapleMealTitle,
  STAPLE_FOOD_PRESETS,
  suggestedStapleGrams,
} from "./stapleFoodCatalog";
import type { InventoryItem, RecipeRecord } from "./types";

function makeItem(name: string, overrides: Partial<InventoryItem> = {}): InventoryItem {
  const now = Date.now();
  return {
    id: overrides.id ?? `item-${name}-${Math.random()}`,
    name,
    brand: null,
    itemKindRaw: "fresh",
    foodGroupRaw: "meat",
    categoryTag: "other",
    zoneId: "zone-chilled",
    measureModeRaw: "exact",
    quantity: 200,
    unitRaw: "g",
    fuzzyLevelRaw: "full",
    remainingPercent: 100,
    isOpened: false,
    openedAtMs: null,
    addedAtMs: now,
    suggestedExpiryAtMs: null,
    expiryAtMs: now + 5 * 86400_000,
    expirySourceRaw: "ruleTable",
    nutritionBasisRaw: "per100g",
    gramsPerUnit: null,
    kcal: 0,
    proteinG: 0,
    carbsG: 0,
    fatG: 0,
    unitPrice: null,
    totalPrice: null,
    currencyCode: "CNY",
    barcode: null,
    coverFileName: null,
    coverStyleRaw: "symbol",
    bowlTemplateId: null,
    statusRaw: "active",
    notes: "",
    updatedAtMs: now,
    ...overrides,
  };
}

function makeRecipe(title: string, ingredients: RecipeRecord["ingredients"]): RecipeRecord {
  const now = Date.now();
  return {
    id: `rec-${title}`,
    title,
    summary: "",
    sourceRaw: "importedText",
    baseServings: 1,
    prepMinutes: 15,
    flavorTags: ["咸鲜"],
    goalTags: ["均衡"],
    includesInstantFood: false,
    requiredCookwareCodes: ["wok"],
    ingredients,
    steps: [],
    qualityStandards: null,
    perServingKcal: 400,
    perServingProteinG: 30,
    perServingCarbsG: 35,
    perServingFatG: 14,
    coverFileName: null,
    isFavorite: false,
    cookedCount: 0,
    folderName: "",
    createdAtMs: now,
    updatedAtMs: now,
  };
}

describe("FreshGrid Web Domain Engines (1:1 parity with Swift)", () => {
  it("excludes always-available water/ice basics while preserving tracked water beverages & infusions", () => {
    for (const w of ["水", "清水", "热水", "温水", "冷水", "冰水", "开水", "凉白开", "纯净水", "冰块", "热水（刚烧开）", "80℃热水", "没过食材的热水", "焯水用水", "热水或温水", "hot water"]) {
      expect(isAlwaysAvailableBasic(w)).toBe(true);
    }
    for (const tracked of ["矿泉水", "苏打水", "气泡水", "椰子水", "花椒水", "葱姜水", "水淀粉", "冰糖", "水饺", "高汤或热水"]) {
      expect(isAlwaysAvailableBasic(tracked)).toBe(false);
    }
    expect(hasAlwaysAvailableFallback("高汤或热水")).toBe(true);
    expect(estimateIngredientKcal("热水", 500, "ml", false, [])).toBe(0);
  });

  it("matches beef cuts strictly by culinary form, blocks cross-species and processed false matches", () => {
    const minced = makeItem("谷饲黄牛肉馅", { expiryAtMs: Date.now() + 86400_000 });
    const stew = makeItem("牛腩");
    const tenderloin = makeItem("牛里脊");
    const prep = prepareInventory([minced, stew, tenderloin]);

    const hit = bestMatch("牛肉", prep);
    expect(hit?.item.name).toBe("牛里脊");
    expect(hit?.matchKind).toBe("subtype");

    const badPrep = prepareInventory([
      makeItem("番茄酱"),
      makeItem("牛肉丸"),
      makeItem("牛油果"),
      makeItem("鸡蛋面"),
      makeItem("鱼露"),
      makeItem("鸡腿菇"),
    ]);
    expect(bestMatch("番茄", badPrep)).toBeNull();
    expect(bestMatch("牛肉", badPrep)).toBeNull();
    expect(bestMatch("鸡蛋", badPrep)).toBeNull();
    expect(bestMatch("鱼", badPrep)).toBeNull();
    expect(bestMatch("鸡肉", badPrep)).toBeNull();
    expect(matchesSearchQuery("牛肉", "牛里脊")).toBe(true);
    expect(matchesSearchQuery("牛肉", "牛油果")).toBe(false);
    expect(canonicalCore("【安心菜】香葱")).toBe("葱");
  });

  it("evaluates recipes, gap reports, shopping lists, and deductions while omitting hot water", () => {
    const beef = makeItem("牛里脊", { quantity: 230, unitRaw: "g" });
    const waterInFridge = makeItem("纯净水", { quantity: 500, unitRaw: "ml" });
    const recipe = makeRecipe("快手牛肉面", [
      { id: "1", name: "牛肉", amount: 200, unit: "g", isOptional: false, isPantrySeasoning: false, estimatedKcal: 260 },
      { id: "2", name: "热水", amount: 500, unit: "ml", isOptional: false, isPantrySeasoning: false, estimatedKcal: 0 },
      { id: "3", name: "高汤或热水", amount: 300, unit: "ml", isOptional: false, isPantrySeasoning: false, estimatedKcal: 0 },
      { id: "4", name: "干拉条子面", amount: 85, unit: "g", isOptional: false, isPantrySeasoning: false, estimatedKcal: 293 },
    ]);

    const prep = prepareInventory([beef, waterInFridge]);
    const evaluated = evaluateRecipe(recipe, prep);
    expect(evaluated.matchedNames).toEqual(["牛肉"]);
    expect(evaluated.missingNames).toEqual(["干拉条子面"]);
    expect(ingredientMatchState(recipe.ingredients[1], prep).kind).toBe("alwaysAvailable");
    expect(ingredientMatchState(recipe.ingredients[2], prep).kind).toBe("alwaysAvailable");

    const gap = analyzeRecipeGaps([{ recipe, servings: 1 }], [beef, waterInFridge]);
    const names = gap.entries.map((e) => e.displayName);
    expect(names).toContain("牛肉");
    expect(names).toContain("干拉条子面");
    expect(names).not.toContain("热水");
    expect(names).not.toContain("高汤或热水");
    expect(gap.missingMainCount).toBe(1);

    const list = formatShoppingList(gap, new Set(), true, true);
    expect(list).toContain("干拉条子面");
    expect(list).not.toContain("热水");

    const plan = buildSilentDeductionPlan(recipe, 1, [beef, waterInFridge]);
    expect(plan.autoCandidates).toHaveLength(1);
    expect(plan.autoCandidates[0].itemName).toBe("牛里脊");
    expect(plan.autoCandidates[0].suggestedDeduction).toBe(200);

    const candidates = buildDeductionCandidates(recipe, 1, [beef, waterInFridge]);
    expect(candidates).toHaveLength(1);
  });

  it("parses and exports SOP recipes accurately", () => {
    const raw = `
打抛饭 SOP
份量：1份
食材：
猪肉馅200g
熟米饭150—180g
小米辣4根，约12g
酱汁：
蚝油20g
鱼露5g
步骤：
1. 炒锅烧热，中大火加热1分钟。
热量及营养：
总热量：约620kcal
蛋白质：约36g
脂肪：约22g
碳水化合物：约68g
`;
    const parsed = parseLocalRecipeText(raw, []);
    expect(parsed.title).toBe("打抛饭 SOP");
    expect(parsed.ingredients.find((i) => i.name === "小米辣")?.amount).toBe(12);
    expect(parsed.ingredients.find((i) => i.name === "熟米饭")?.amount).toBe(165);
    expect(parsed.ingredients.find((i) => i.name === "鱼露")?.isPantrySeasoning).toBe(true);
    expect(parsed.steps[0].timerSeconds).toBe(60);
    expect(parsed.perServingKcal).toBe(620);

    const exported = formatRecipeAsSOP(parsed, 2);
    expect(exported).toContain("份量：2份");
    expect(exported).toContain("400g");
  });

  it("redistributes skipped meal budgets and computes 16:8 fasting windows & expiry urgency", () => {
    const budgets = allocateBudgets(
      { kcal: 1500, proteinG: 120, carbsG: 150, fatG: 45 },
      [
        { slot: "breakfast", isSkipped: true, isCompleted: false, loggedNutrition: { kcal: 0, proteinG: 0, carbsG: 0, fatG: 0 } },
        { slot: "lunch", isSkipped: false, isCompleted: false, loggedNutrition: { kcal: 0, proteinG: 0, carbsG: 0, fatG: 0 } },
        { slot: "dinner", isSkipped: false, isCompleted: false, loggedNutrition: { kcal: 0, proteinG: 0, carbsG: 0, fatG: 0 } },
        { slot: "snack", isSkipped: true, isCompleted: false, loggedNutrition: { kcal: 0, proteinG: 0, carbsG: 0, fatG: 0 } },
      ],
    );
    expect(budgets.find((b) => b.slot === "lunch")?.allocatedBudget.kcal).toBeCloseTo(800, 1);
    expect(budgets.find((b) => b.slot === "dinner")?.allocatedBudget.kcal).toBeCloseTo(700, 1);

    const noonThirty = new Date(2026, 11, 12, 12, 30);
    const inside = computeFastingStatus("16:8", 720, 1200, noonThirty);
    expect(inside.isEatingWindow).toBe(true);
    expect(inside.minutesUntilTransition).toBe(450);
    expect(suggestedSkippedSlots("16:8", 720, 1200).has("breakfast")).toBe(true);

    const today = new Date(2026, 11, 12, 10, 0).getTime();
    expect(urgencyForExpiry(today - 86400_000, today)).toBe("expired");
    expect(urgencyForExpiry(today + 86400_000, today)).toBe("urgent");
    expect(urgencyForExpiry(today + 3 * 86400_000, today)).toBe("soon");
    expect(urgencyForExpiry(today + 5 * 86400_000, today)).toBe("fresh");
  });

  it("scales custom-weight rice and staple nutrition accurately and formats titles", () => {
    const rice = DEFAULT_STAPLE_PRESET;
    expect(rice.id).toBe("cooked_white_rice");

    const bowl = calculateStapleNutrition(rice, 150);
    expect(bowl.kcal).toBe(174);
    expect(bowl.proteinG).toBe(3.9);
    expect(bowl.carbsG).toBe(38.9);
    expect(bowl.fatG).toBe(0.5);
    expect(formatStapleMealTitle(rice.name, 150)).toBe("熟白米饭 150g");
    expect(formatStapleMealTitle(rice.name, 125.5)).toBe("熟白米饭 125.5g");

    const zero = calculateStapleNutrition(rice, -50);
    expect(zero.kcal).toBe(0);
    expect(zero.carbsG).toBe(0);

    const rawRice = STAPLE_FOOD_PRESETS.find((p) => p.id === "raw_white_rice")!;
    const raw75 = calculateStapleNutrition(rawRice, 75);
    expect(raw75.kcal).toBe(259.5);
    expect(raw75.carbsG).toBe(57.8);

    expect(suggestedStapleGrams(rice, 232)).toBe(200);
    expect(suggestedStapleGrams(rice, 20)).toBeNull();
    expect(suggestedStapleGrams(rice, 1200)).toBe(400);
  });
});

describe("Recipe library", () => {
  it("removes old seed copies regardless of ID, preserving personal recipes and later imports", () => {
    const seed = { ...makeRecipe("咖喱牛肉", []), sourceRaw: "seed" as const, createdAtMs: 10 };
    const manual = { ...seed, sourceRaw: "manual" as const, id: "00000000-0000-4000-8200-000000000001" };
    const later = { ...seed, id: "later", createdAtMs: 11 };
    const records = [seed, { ...seed, id: "another-phone" }, manual, later];
    expect(withoutClearedSeeds(records)).toEqual(records);
    expect(withoutClearedSeeds(records, 10)).toEqual([manual, later]);
  });

  it("counts completed non-deducted meals, excluding skipped, undone and already counted meals", () => {
    const r = { ...makeRecipe("牛肉", []), cookedCount: 2 };
    const entry = { recipeId: r.id, inventoryDeducted: false, isCompleted: true, isSkipped: false };
    const others = [{ ...entry, isSkipped: true }, { ...entry, isCompleted: false }, { ...entry, inventoryDeducted: true }];
    expect(cookingCounts([r], [entry, ...others]).get(r.id)).toBe(3);
    expect(cookingCounts([r], others).get(r.id)).toBe(2);
    const deducted = { ...entry, inventoryDeducted: true };
    expect(rollbackCounts([r], [deducted, entry], 100)[0].cookedCount).toBe(1);
    expect(rollbackCounts([r], [deducted, deducted, deducted], 101)[0].cookedCount).toBe(0);
  });

  it("scales the poster by servings and excludes private notes and instructions", () => {
    const ingredient = { id: "1", name: "牛肉", amount: 180, unit: "g", note: "私人备注", isOptional: false, isPantrySeasoning: false, estimatedKcal: 0 };
    const r = makeRecipe("咖喱牛肉", [ingredient, { ...ingredient, id: "2", name: "盐", amount: 0, isPantrySeasoning: true, isOptional: true }]);
    r.steps = [{ id: "3", index: 1, instruction: "私人步骤" }];
    r.baseServings = 2;
    const data = posterContent(r, 3);
    expect(data.kcal).toBe(1200);
    expect(data.metrics[0].value).toBe("90.0 g");
    expect(data.groups[0].rows).toEqual([{ label: "牛肉", amount: "270g" }]);
    expect(data.groups[1].rows).toEqual([{ label: "盐 · 可选", amount: "适量" }]);
    expect(JSON.stringify(data)).not.toContain("私人");
  });
});
