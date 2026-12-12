import seedRecipesRaw from "@seed/SeedRecipes.json";
import shelfLifeRulesRaw from "@seed/ShelfLifeRules.json";
import {
  AppPreferences,
  CookwareItem,
  DEFAULT_COOKWARE_SPECS,
  makeId,
  RecipeRecord,
  ShelfLifeRule,
  StorageZone,
  UserProfileSettings,
} from "../domain/types";

export const SHELF_LIFE_RULES: ShelfLifeRule[] = shelfLifeRulesRaw as ShelfLifeRule[];

interface SeedRecipeDTO {
  title: string;
  summary: string;
  baseServings: number;
  prepMinutes: number;
  flavorTags: string[];
  goalTags: string[];
  includesInstantFood: boolean;
  requiredCookwareCodes: string[];
  ingredients: Array<{
    name: string;
    amount: number;
    unit: string;
    isOptional?: boolean;
    isPantrySeasoning?: boolean;
    estimatedKcal?: number;
  }>;
  steps: Array<{
    index: number;
    phase?: string | null;
    instruction: string;
    timerSeconds?: number | null;
  }>;
  perServingKcal: number;
  perServingProteinG: number;
  perServingCarbsG: number;
  perServingFatG: number;
}

export function createDefaultZones(now = Date.now()): StorageZone[] {
  return [
    {
      id: "00000000-0000-4000-8000-000000000001",
      name: "冷藏区",
      zoneTypeRaw: "chilled",
      temperatureLabel: "4-8°C",
      sortOrder: 0,
      columnSpan: 2,
      heightWeight: 1.4,
      iconName: "refrigerator",
      isArchived: false,
      updatedAtMs: now,
    },
    {
      id: "00000000-0000-4000-8000-000000000002",
      name: "半冷藏区",
      zoneTypeRaw: "softFreeze",
      temperatureLabel: "0-4°C",
      sortOrder: 1,
      columnSpan: 1,
      heightWeight: 1.0,
      iconName: "thermometer.low",
      isArchived: false,
      updatedAtMs: now,
    },
    {
      id: "00000000-0000-4000-8000-000000000003",
      name: "急冻区",
      zoneTypeRaw: "frozen",
      temperatureLabel: "-18°C",
      sortOrder: 2,
      columnSpan: 1,
      heightWeight: 1.0,
      iconName: "snowflake",
      isArchived: false,
      updatedAtMs: now,
    },
    {
      id: "00000000-0000-4000-8000-000000000004",
      name: "常温橱柜",
      zoneTypeRaw: "pantry",
      temperatureLabel: "常温",
      sortOrder: 3,
      columnSpan: 2,
      heightWeight: 1.0,
      iconName: "cabinet",
      isArchived: false,
      updatedAtMs: now,
    },
  ];
}

export function createDefaultCookware(now = Date.now()): CookwareItem[] {
  return DEFAULT_COOKWARE_SPECS.map((spec, idx) => ({
    id: `00000000-0000-4000-8100-${String(idx + 1).padStart(12, "0")}`,
    code: spec.code,
    name: spec.name,
    categoryRaw: spec.category,
    iconName: spec.icon,
    isOwned: spec.defaultOwned,
    isBuiltIn: true,
    sortOrder: idx,
    updatedAtMs: now,
  }));
}

export function createDefaultSeedRecipes(now = Date.now()): RecipeRecord[] {
  const dtos = seedRecipesRaw as SeedRecipeDTO[];
  return dtos.map((dto, idx) => ({
    id: `00000000-0000-4000-8200-${String(idx + 1).padStart(12, "0")}`,
    title: dto.title,
    summary: dto.summary,
    sourceRaw: "seed",
    baseServings: dto.baseServings,
    prepMinutes: dto.prepMinutes,
    flavorTags: dto.flavorTags,
    goalTags: dto.goalTags,
    includesInstantFood: dto.includesInstantFood,
    requiredCookwareCodes: dto.requiredCookwareCodes,
    ingredients: dto.ingredients.map((i) => ({
      id: makeId(),
      name: i.name,
      amount: i.amount,
      unit: i.unit,
      group: null,
      note: null,
      isOptional: Boolean(i.isOptional),
      isPantrySeasoning: Boolean(i.isPantrySeasoning),
      estimatedKcal: i.estimatedKcal ?? 0,
    })),
    steps: dto.steps.map((s) => ({
      id: makeId(),
      index: s.index,
      phase: s.phase ?? null,
      instruction: s.instruction,
      timerSeconds: s.timerSeconds ?? null,
    })),
    qualityStandards: null,
    perServingKcal: dto.perServingKcal,
    perServingProteinG: dto.perServingProteinG,
    perServingCarbsG: dto.perServingCarbsG,
    perServingFatG: dto.perServingFatG,
    coverFileName: null,
    isFavorite: false,
    cookedCount: 0,
    folderName: "",
    createdAtMs: now - idx * 1000,
    updatedAtMs: now,
  }));
}

export function createDefaultProfile(now = Date.now()): UserProfileSettings {
  return {
    id: "00000000-0000-4000-8300-000000000001",
    profileKey: "default",
    defaultServings: 1,
    defaultGoalRaw: "balanced",
    dailyKcalTarget: 1600,
    dailyProteinTargetG: 100,
    dailyCarbsTargetG: 160,
    dailyFatTargetG: 55,
    fastingModeRaw: "none",
    eatingWindowStartMinute: 720,
    eatingWindowEndMinute: 1200,
    fastingRemindersEnabled: false,
    expiryRemindersEnabled: true,
    defaultLaunchTabRaw: "fridge",
    expiryLeadDays: [3, 1, 0],
    reminderHour: 9,
    reminderMinute: 0,
    updatedAtMs: now,
  };
}

export function createDefaultPreferences(now = Date.now()): AppPreferences {
  return {
    id: "00000000-0000-4000-8400-000000000001",
    recipeLibraryTitle: "我的统一菜谱库",
    recipeFolders: [],
    themeColor: "sage",
    updatedAtMs: now,
  };
}
