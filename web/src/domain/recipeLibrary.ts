import type { MealPlanEntry, RecipeRecord } from "./types";

export function isSeed(recipe: RecipeRecord): boolean {
  return recipe.sourceRaw === "seed";
}

export function withoutClearedSeeds(recipes: RecipeRecord[], cutoff?: number): RecipeRecord[] {
  if (!cutoff) return recipes;
  return recipes.filter((r) => !isSeed(r) || r.createdAtMs > cutoff);
}

// The persisted count includes deducted meals and standalone cooking. Meals
// without deductions contribute only while their check-in is active.
export function cookingCounts(
  recipes: RecipeRecord[],
  entries: Pick<MealPlanEntry, "recipeId" | "isSkipped" | "isCompleted" | "inventoryDeducted">[],
): Map<string, number> {
  const counts = new Map(recipes.map((r) => [r.id, r.cookedCount]));
  for (const e of entries) {
    if (e.recipeId && !e.isSkipped && e.isCompleted && !e.inventoryDeducted) {
      counts.set(e.recipeId, (counts.get(e.recipeId) ?? 0) + 1);
    }
  }
  return counts;
}

export function rollbackCounts(
  recipes: RecipeRecord[],
  entries: Pick<MealPlanEntry, "recipeId" | "inventoryDeducted">[],
  now: number,
): RecipeRecord[] {
  const deductions = new Map<string, number>();
  for (const entry of entries) {
    if (entry.inventoryDeducted && entry.recipeId) {
      deductions.set(entry.recipeId, (deductions.get(entry.recipeId) ?? 0) + 1);
    }
  }
  return recipes.filter((r) => deductions.has(r.id)).map((r) => ({
    ...r, cookedCount: Math.max(0, r.cookedCount - deductions.get(r.id)!), updatedAtMs: now,
  }));
}
