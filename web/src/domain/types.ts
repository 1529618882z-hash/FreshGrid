export type AppTab = "fridge" | "recommend" | "plan" | "kitchen" | "search";
export type LaunchTabOption = "fridge" | "recommend";

export type AppThemeColor =
  | "sage"
  | "celadonBlue"
  | "terracotta"
  | "oatCamel"
  | "mistPlum"
  | "roseClay"
  | "graphite";

export interface ThemeColorSpec {
  id: AppThemeColor;
  title: string;
  lightHex: string;
  darkHex: string;
}

export const APP_THEME_COLORS: ThemeColorSpec[] = [
  { id: "sage", title: "鼠尾草绿", lightHex: "#5F7A61", darkHex: "#84A586" },
  { id: "celadonBlue", title: "雾岚青蓝", lightHex: "#4E6E81", darkHex: "#7CA0B5" },
  { id: "terracotta", title: "暖陶赤褐", lightHex: "#A6634B", darkHex: "#C8846B" },
  { id: "oatCamel", title: "燕麦焦糖", lightHex: "#8C6F4C", darkHex: "#B89972" },
  { id: "mistPlum", title: "烟紫藤灰", lightHex: "#6F5F7D", darkHex: "#9786A8" },
  { id: "roseClay", title: "豆沙蔷薇", lightHex: "#9C6268", darkHex: "#BE848A" },
  { id: "graphite", title: "静谧石墨", lightHex: "#3E4340", darkHex: "#6A736E" },
];

export type StorageZoneType = "chilled" | "softFreeze" | "frozen" | "pantry";
export type InventoryItemKind = "fresh" | "condiment" | "instantMeal";
export type MeasureMode = "exact" | "fuzzyLevel" | "percentage";
export type MeasurementUnit = "g" | "kg" | "ml" | "l" | "piece" | "pack" | "bottle" | "serving";
export type FuzzyRemainingLevel = "full" | "half" | "low" | "empty";
export type ExpirySource = "ruleTable" | "aiEstimate" | "packageLabel" | "manual";
export type ExpiryUrgency = "expired" | "urgent" | "soon" | "fresh" | "unknown";
export type NutritionBasis = "per100g" | "per100ml" | "perServing" | "perPiece";
export type CoverStyle = "symbol" | "circlePhoto" | "cutoutCircle" | "cutoutBowl" | "aiDish";
export type BowlTemplate = "ceramic_white" | "matte_stone" | "warm_wood" | "clear_glass";
export type InventoryStatus = "active" | "consumed" | "discarded";
export type BarcodeSource =
  | "localHistory"
  | "mxnzp"
  | "customAPI"
  | "openFoodFacts"
  | "upcItemDB"
  | "offlineNutritionOCR"
  | "aiNutritionOCR"
  | "manual";

export type FoodCategoryGroup =
  | "meat"
  | "poultry"
  | "seafood"
  | "vegetable"
  | "mushroom"
  | "fruit"
  | "eggDairy"
  | "tofu"
  | "grain"
  | "condiment"
  | "oil"
  | "pickle"
  | "instantMeal"
  | "frozenFood"
  | "dryNut"
  | "beverage"
  | "leftover"
  | "other";

export type CookwareCategory = "electric" | "stovetop" | "bake" | "prep" | "noCook";
export type RecipeSource =
  | "seed"
  | "aiGenerated"
  | "importedText"
  | "importedImage"
  | "importedVideo"
  | "manual";
export type FlavorPreference = "不限" | "清淡" | "咸鲜" | "酸辣" | "重口";
export type DietGoal = "fatLoss" | "balanced" | "indulgent";
export type InventoryMatchStrategy = "expiringFirst" | "highMatch" | "randomNoInventory";
export type MealStyleFilter = "不限" | "正餐烹饪" | "速食混搭" | "电饭煲一锅出" | "免开火快手";
export type MealSlot = "breakfast" | "lunch" | "dinner" | "snack";
export type FastingMode = "none" | "16:8" | "18:6" | "custom";
export type ConsumableCategory =
  | "waterFilter"
  | "kitchenSupply"
  | "appliance"
  | "cleaning"
  | "home"
  | "other";
export type InventoryActivityAction =
  | "added"
  | "deducted"
  | "consumedAll"
  | "discardedExpired"
  | "adjusted";

export const ZONE_TYPE_META: Record<
  StorageZoneType,
  { title: string; defaultTemp: string; icon: string; cssVar: string }
> = {
  chilled: { title: "冷藏区", defaultTemp: "4-8°C", icon: "refrigerator", cssVar: "var(--zone-chilled)" },
  softFreeze: {
    title: "半冷藏区",
    defaultTemp: "0-4°C",
    icon: "thermometer.low",
    cssVar: "var(--zone-soft-freeze)",
  },
  frozen: { title: "急冻区", defaultTemp: "-18°C", icon: "snowflake", cssVar: "var(--zone-frozen)" },
  pantry: { title: "常温橱柜", defaultTemp: "常温", icon: "cabinet", cssVar: "var(--zone-pantry)" },
};

export const UNIT_META: Record<MeasurementUnit, { symbol: string; step: number }> = {
  g: { symbol: "g", step: 50 },
  kg: { symbol: "kg", step: 0.5 },
  ml: { symbol: "ml", step: 50 },
  l: { symbol: "L", step: 0.5 },
  piece: { symbol: "个", step: 1 },
  pack: { symbol: "袋", step: 1 },
  bottle: { symbol: "瓶", step: 1 },
  serving: { symbol: "份", step: 1 },
};

export const FUZZY_META: Record<
  FuzzyRemainingLevel,
  { title: string; approxPercent: number; segments: number; steppedDown: FuzzyRemainingLevel }
> = {
  full: { title: "充足", approxPercent: 90, segments: 4, steppedDown: "half" },
  half: { title: "余半", approxPercent: 50, segments: 2, steppedDown: "low" },
  low: { title: "见底", approxPercent: 15, segments: 1, steppedDown: "empty" },
  empty: { title: "用尽", approxPercent: 0, segments: 0, steppedDown: "empty" },
};

export const FOOD_GROUP_META: Record<
  FoodCategoryGroup,
  { title: string; itemKind: InventoryItemKind; suggestedZone: StorageZoneType }
> = {
  meat: { title: "肉类", itemKind: "fresh", suggestedZone: "softFreeze" },
  poultry: { title: "禽肉", itemKind: "fresh", suggestedZone: "softFreeze" },
  seafood: { title: "鱼虾海鲜", itemKind: "fresh", suggestedZone: "softFreeze" },
  vegetable: { title: "蔬菜类", itemKind: "fresh", suggestedZone: "chilled" },
  mushroom: { title: "菌菇类", itemKind: "fresh", suggestedZone: "chilled" },
  fruit: { title: "水果类", itemKind: "fresh", suggestedZone: "chilled" },
  eggDairy: { title: "蛋奶类", itemKind: "fresh", suggestedZone: "chilled" },
  tofu: { title: "豆制品", itemKind: "fresh", suggestedZone: "chilled" },
  grain: { title: "米面杂粮", itemKind: "fresh", suggestedZone: "pantry" },
  condiment: { title: "酱料调味", itemKind: "condiment", suggestedZone: "pantry" },
  oil: { title: "食用油", itemKind: "condiment", suggestedZone: "pantry" },
  pickle: { title: "泡菜咸菜", itemKind: "condiment", suggestedZone: "chilled" },
  instantMeal: { title: "速食简餐", itemKind: "instantMeal", suggestedZone: "pantry" },
  frozenFood: { title: "速冻半成品", itemKind: "instantMeal", suggestedZone: "frozen" },
  dryNut: { title: "干货坚果", itemKind: "fresh", suggestedZone: "pantry" },
  beverage: { title: "饮品茶咖", itemKind: "instantMeal", suggestedZone: "chilled" },
  leftover: { title: "熟食剩菜", itemKind: "fresh", suggestedZone: "chilled" },
  other: { title: "其他", itemKind: "fresh", suggestedZone: "chilled" },
};

export const MEAL_SLOT_META: Record<
  MealSlot,
  { title: string; weight: number; typicalMinute: number }
> = {
  breakfast: { title: "早餐", weight: 0.25, typicalMinute: 8 * 60 },
  lunch: { title: "午餐", weight: 0.4, typicalMinute: 12 * 60 + 30 },
  dinner: { title: "晚餐", weight: 0.35, typicalMinute: 18 * 60 + 30 },
  snack: { title: "加餐", weight: 0.1, typicalMinute: 15 * 60 + 30 },
};

export const MEAL_SLOTS_ORDER: MealSlot[] = ["breakfast", "lunch", "dinner", "snack"];

export const FASTING_MODE_META: Record<
  FastingMode,
  { title: string; eatingWindowMinutes: number | null }
> = {
  none: { title: "无断食", eatingWindowMinutes: null },
  "16:8": { title: "16-8 断食", eatingWindowMinutes: 8 * 60 },
  "18:6": { title: "18-6 断食", eatingWindowMinutes: 6 * 60 },
  custom: { title: "自定义窗口", eatingWindowMinutes: null },
};

export const DIET_GOAL_TITLES: Record<DietGoal, string> = {
  fatLoss: "减脂",
  balanced: "均衡",
  indulgent: "放纵",
};

export const RECIPE_SOURCE_TITLES: Record<RecipeSource, string> = {
  seed: "内置精选",
  aiGenerated: "AI 推荐",
  importedText: "文案导入",
  importedImage: "截图导入",
  importedVideo: "视频导入",
  manual: "手动创建",
};

export const COOKWARE_CATEGORY_TITLES: Record<CookwareCategory, string> = {
  electric: "厨房小家电",
  stovetop: "明火锅具",
  bake: "烘烤设备",
  prep: "备菜电器",
  noCook: "免开火",
};

export const CONSUMABLE_CATEGORY_META: Record<ConsumableCategory, { title: string; icon: string }> = {
  waterFilter: { title: "净水滤芯", icon: "drop.fill" },
  kitchenSupply: { title: "厨房日耗", icon: "shippingbox.fill" },
  appliance: { title: "厨电维护", icon: "fan.fill" },
  cleaning: { title: "清洁用品", icon: "sparkles" },
  home: { title: "家居个护", icon: "house.fill" },
  other: { title: "其他", icon: "hourglass" },
};

export interface BuiltInCookwareSpec {
  code: string;
  name: string;
  category: CookwareCategory;
  icon: string;
  defaultOwned: boolean;
}

export const DEFAULT_COOKWARE_SPECS: BuiltInCookwareSpec[] = [
  { code: "rice_cooker", name: "电饭煲", category: "electric", icon: "cooktop", defaultOwned: true },
  { code: "steamer", name: "电蒸锅", category: "electric", icon: "humidifier.and.droplets", defaultOwned: true },
  { code: "wok", name: "炒锅", category: "stovetop", icon: "frying.pan", defaultOwned: true },
  { code: "nonstick_pan", name: "平底不粘锅", category: "stovetop", icon: "frying.pan.fill", defaultOwned: true },
  { code: "soup_pot", name: "汤锅/奶锅", category: "stovetop", icon: "mug", defaultOwned: true },
  { code: "air_fryer", name: "空气炸锅", category: "bake", icon: "wind", defaultOwned: false },
  { code: "microwave", name: "微波炉", category: "electric", icon: "microwave", defaultOwned: true },
  { code: "oven", name: "烤箱", category: "bake", icon: "oven", defaultOwned: false },
  { code: "induction", name: "电磁炉", category: "stovetop", icon: "flame", defaultOwned: false },
  { code: "blender", name: "破壁机", category: "prep", icon: "blender", defaultOwned: false },
  { code: "health_pot", name: "养生壶", category: "electric", icon: "waterbottle", defaultOwned: false },
  { code: "no_cook", name: "免开火工具", category: "noCook", icon: "fork.knife", defaultOwned: true },
];

export interface ConsumablePreset {
  name: string;
  category: ConsumableCategory;
  iconName: string;
  cycleDays: number;
  remindLeadDays: number;
  noteHint: string;
}

export const CONSUMABLE_PRESETS: ConsumablePreset[] = [
  { name: "净水器 PPC 滤芯", category: "waterFilter", iconName: "drop.fill", cycleDays: 180, remindLeadDays: 14, noteHint: "前置复合滤芯" },
  { name: "净水器 RO 滤芯", category: "waterFilter", iconName: "drop.halffull", cycleDays: 365, remindLeadDays: 30, noteHint: "反渗透主滤芯" },
  { name: "冰箱除味盒", category: "appliance", iconName: "refrigerator", cycleDays: 60, remindLeadDays: 7, noteHint: "活性炭/除味盒" },
  { name: "百洁布海绵", category: "cleaning", iconName: "sparkles", cycleDays: 14, remindLeadDays: 2, noteHint: "厨房洗碗海绵" },
  { name: "抽油烟机滤网", category: "appliance", iconName: "fan.fill", cycleDays: 30, remindLeadDays: 3, noteHint: "吸油棉/防油网" },
  { name: "洗碗机软水盐", category: "appliance", iconName: "washer.fill", cycleDays: 45, remindLeadDays: 5, noteHint: "软水盐或亮碟剂" },
  { name: "厨房抹布", category: "cleaning", iconName: "leaf.fill", cycleDays: 30, remindLeadDays: 3, noteHint: "定期更换抑菌" },
  { name: "咖啡机除垢", category: "appliance", iconName: "cup.and.saucer.fill", cycleDays: 90, remindLeadDays: 7, noteHint: "除垢片/水路清洗" },
  { name: "空气净化器滤芯", category: "home", iconName: "wind", cycleDays: 180, remindLeadDays: 14, noteHint: "HEPA 复合滤网" },
  { name: "电动牙刷头", category: "home", iconName: "mouth.fill", cycleDays: 90, remindLeadDays: 7, noteHint: "每季度更换" },
];

export interface NutritionSnapshot {
  kcal: number;
  proteinG: number;
  carbsG: number;
  fatG: number;
}

export const ZERO_NUTRITION: NutritionSnapshot = { kcal: 0, proteinG: 0, carbsG: 0, fatG: 0 };

export function scaleNutrition(n: NutritionSnapshot, factor: number): NutritionSnapshot {
  return {
    kcal: Math.max(0, n.kcal * factor),
    proteinG: Math.max(0, n.proteinG * factor),
    carbsG: Math.max(0, n.carbsG * factor),
    fatG: Math.max(0, n.fatG * factor),
  };
}

export function addNutrition(a: NutritionSnapshot, b: NutritionSnapshot): NutritionSnapshot {
  return {
    kcal: a.kcal + b.kcal,
    proteinG: a.proteinG + b.proteinG,
    carbsG: a.carbsG + b.carbsG,
    fatG: a.fatG + b.fatG,
  };
}

export function subtractNutrition(a: NutritionSnapshot, b: NutritionSnapshot): NutritionSnapshot {
  return {
    kcal: Math.max(0, a.kcal - b.kcal),
    proteinG: Math.max(0, a.proteinG - b.proteinG),
    carbsG: Math.max(0, a.carbsG - b.carbsG),
    fatG: Math.max(0, a.fatG - b.fatG),
  };
}

export interface StorageZone {
  id: string;
  name: string;
  zoneTypeRaw: StorageZoneType;
  temperatureLabel: string;
  sortOrder: number;
  columnSpan: number;
  heightWeight: number;
  iconName: string;
  isArchived: boolean;
  updatedAtMs: number;
}

export interface InventoryItem {
  id: string;
  name: string;
  brand: string | null;
  itemKindRaw: InventoryItemKind;
  foodGroupRaw: FoodCategoryGroup;
  categoryTag: string;
  zoneId: string | null;
  measureModeRaw: MeasureMode;
  quantity: number;
  unitRaw: MeasurementUnit;
  fuzzyLevelRaw: FuzzyRemainingLevel;
  remainingPercent: number;
  isOpened: boolean;
  openedAtMs: number | null;
  addedAtMs: number;
  suggestedExpiryAtMs: number | null;
  expiryAtMs: number | null;
  expirySourceRaw: ExpirySource;
  nutritionBasisRaw: NutritionBasis;
  gramsPerUnit: number | null;
  kcal: number;
  proteinG: number;
  carbsG: number;
  fatG: number;
  unitPrice: number | null;
  totalPrice: number | null;
  currencyCode: string;
  barcode: string | null;
  coverFileName: string | null;
  coverStyleRaw: CoverStyle;
  bowlTemplateId: BowlTemplate | null;
  statusRaw: InventoryStatus;
  notes: string;
  updatedAtMs: number;
}

export interface RecipeIngredient {
  id: string;
  name: string;
  amount: number;
  unit: string;
  group?: string | null;
  note?: string | null;
  isOptional: boolean;
  isPantrySeasoning: boolean;
  estimatedKcal: number;
}

export interface RecipeStep {
  id: string;
  index: number;
  phase?: string | null;
  instruction: string;
  timerSeconds?: number | null;
}

export interface RecipeQualityStandards {
  color: string;
  texture: string;
  taste: string;
  state: string;
}

export interface RecipeRecord {
  id: string;
  title: string;
  summary: string;
  sourceRaw: RecipeSource;
  baseServings: number;
  prepMinutes: number;
  flavorTags: string[];
  goalTags: string[];
  includesInstantFood: boolean;
  requiredCookwareCodes: string[];
  ingredients: RecipeIngredient[];
  steps: RecipeStep[];
  qualityStandards: RecipeQualityStandards | null;
  perServingKcal: number;
  perServingProteinG: number;
  perServingCarbsG: number;
  perServingFatG: number;
  coverFileName: string | null;
  isFavorite: boolean;
  cookedCount: number;
  folderName: string;
  matchReason?: string | null;
  createdAtMs: number;
  updatedAtMs: number;
}

export interface AppliedInventoryDeduction {
  itemId: string;
  itemName: string;
  measureMode: MeasureMode;
  deductedQuantity: number;
  unit: MeasurementUnit;
  previousFuzzyLevel?: FuzzyRemainingLevel | null;
  previousPercent?: number | null;
  wasExhausted: boolean;
}

export interface MealPlanEntry {
  id: string;
  dateKey: string;
  slotRaw: MealSlot;
  sortOrder: number;
  isSkipped: boolean;
  recipeId: string | null;
  customTitle: string | null;
  servings: number;
  kcal: number;
  proteinG: number;
  carbsG: number;
  fatG: number;
  isCompleted: boolean;
  inventoryDeducted: boolean;
  deductionSnapshot: AppliedInventoryDeduction[];
  updatedAtMs: number;
}

export interface CookwareItem {
  id: string;
  code: string;
  name: string;
  categoryRaw: CookwareCategory;
  iconName: string;
  isOwned: boolean;
  isBuiltIn: boolean;
  sortOrder: number;
  updatedAtMs: number;
}

export interface BarcodeCatalogEntry {
  id: string;
  barcode: string;
  name: string;
  brand: string | null;
  itemKindRaw: InventoryItemKind;
  categoryTag: string;
  defaultQuantity: number;
  defaultUnitRaw: MeasurementUnit;
  defaultShelfLifeDays: number | null;
  openedShelfLifeDays: number | null;
  nutritionBasisRaw: NutritionBasis;
  kcal: number;
  proteinG: number;
  carbsG: number;
  fatG: number;
  lastKnownPrice: number | null;
  sourceRaw: BarcodeSource;
  updatedAtMs: number;
}

export interface UserProfileSettings {
  id: string;
  profileKey: string;
  defaultServings: number;
  defaultGoalRaw: DietGoal;
  dailyKcalTarget: number;
  dailyProteinTargetG: number;
  dailyCarbsTargetG: number;
  dailyFatTargetG: number;
  fastingModeRaw: FastingMode;
  eatingWindowStartMinute: number;
  eatingWindowEndMinute: number;
  fastingRemindersEnabled: boolean;
  expiryRemindersEnabled: boolean;
  defaultLaunchTabRaw: LaunchTabOption;
  expiryLeadDays: number[];
  reminderHour: number;
  reminderMinute: number;
  updatedAtMs: number;
}

export interface InventoryActivityLog {
  id: string;
  itemId: string | null;
  itemNameSnapshot: string;
  actionRaw: InventoryActivityAction;
  deltaQuantity: number | null;
  unitRaw: MeasurementUnit | null;
  priceSnapshot: number | null;
  createdAtMs: number;
}

export interface ConsumableCountdown {
  id: string;
  name: string;
  category: ConsumableCategory;
  iconName: string;
  cycleDays: number;
  lastReplacedAtMs: number;
  remindLeadDays: number;
  reminderEnabled: boolean;
  replacedCount: number;
  historyDatesMs: number[];
  notes: string;
  updatedAtMs: number;
}

export interface IngredientAliasRule {
  id: string;
  recipeTerm: string;
  inventoryTerm: string;
  createdAtMs: number;
}

export interface AppPreferences {
  id: string;
  recipeLibraryTitle: string;
  recipeFolders: string[];
  seedRecipesClearedAtMs?: number;
  themeColor: AppThemeColor;
  updatedAtMs: number;
}

export interface ShelfLifeRule {
  categoryTag: string;
  displayName: string;
  keywords: string[];
  defaultKind: string;
  foodGroup?: string | null;
  chilledUnopened?: number | null;
  chilledOpened?: number | null;
  softFreezeUnopened?: number | null;
  softFreezeOpened?: number | null;
  frozenUnopened?: number | null;
  frozenOpened?: number | null;
  pantryUnopened?: number | null;
  pantryOpened?: number | null;
  defaultKcalPer100g?: number | null;
  defaultProteinPer100g?: number | null;
  defaultCarbsPer100g?: number | null;
  defaultFatPer100g?: number | null;
  defaultUnitHint?: string | null;
  gramsPerPiece?: number | null;
}

export interface AIConfigPublicSummary {
  baseURL: string;
  textModel: string;
  visionModel: string;
  reuseTextModelForVision: boolean;
  hasApiKey: boolean;
  apiKeyMask: string;
  isConfigured: boolean;
  updatedAtMs: number;
}

export interface BarcodeConfigPublicSummary {
  mxnzpAppId: string;
  hasMxnzpSecret: boolean;
  customURLTemplate: string;
  hasCustomAuthHeader: boolean;
  enableOpenFoodFactsCN: boolean;
  enableOpenFoodFactsGlobal: boolean;
  enableUPCItemDB: boolean;
  summaryLabel: string;
  updatedAtMs: number;
}

export function formatIngredientAmount(ing: RecipeIngredient, scale: number): string {
  const scaled = ing.amount * scale;
  if ((ing.isPantrySeasoning && scaled <= 0) || ing.unit === "适量") {
    return "适量";
  }
  const rounded = Math.round(scaled * 10) / 10;
  const numText = Number.isInteger(rounded) ? String(rounded) : rounded.toFixed(1);
  return `${numText}${ing.unit}`;
}

export function formatInventoryAmount(item: Pick<InventoryItem, "measureModeRaw" | "quantity" | "unitRaw" | "fuzzyLevelRaw" | "remainingPercent">): string {
  if (item.measureModeRaw === "fuzzyLevel") {
    return FUZZY_META[item.fuzzyLevelRaw]?.title ?? "充足";
  }
  if (item.measureModeRaw === "percentage") {
    return `${item.remainingPercent}%`;
  }
  const rounded = Math.round(item.quantity * 10) / 10;
  const text = Number.isInteger(rounded) ? String(rounded) : rounded.toFixed(1);
  return `${text}${UNIT_META[item.unitRaw]?.symbol ?? item.unitRaw}`;
}

export function parseFlexibleUnit(raw: string): MeasurementUnit {
  const n = raw.trim().toLowerCase();
  if (["g", "克", "gram", "grams"].includes(n)) return "g";
  if (["kg", "千克", "公斤", "kilogram"].includes(n)) return "kg";
  if (["ml", "毫升", "milliliter"].includes(n)) return "ml";
  if (["l", "升", "liter"].includes(n)) return "l";
  if (["piece", "个", "颗", "根", "枚", "只", "片", "块", "把"].includes(n)) return "piece";
  if (["pack", "袋", "包", "盒", "桶", "罐"].includes(n)) return "pack";
  if (["bottle", "瓶"].includes(n)) return "bottle";
  if (["serving", "份", "碗", "盘"].includes(n)) return "serving";
  return "g";
}

export function dateKeyForDate(d: Date = new Date()): string {
  const y = d.getFullYear();
  const m = String(d.getMonth() + 1).padStart(2, "0");
  const day = String(d.getDate()).padStart(2, "0");
  return `${y}-${m}-${day}`;
}

export function formatMinuteOfDay(minute: number): string {
  const clamped = ((minute % 1440) + 1440) % 1440;
  const h = String(Math.floor(clamped / 60)).padStart(2, "0");
  const m = String(clamped % 60).padStart(2, "0");
  return `${h}:${m}`;
}

export function cookwareDisplayName(code: string): string {
  return DEFAULT_COOKWARE_SPECS.find((s) => s.code === code)?.name ?? code;
}

export function makeId(): string {
  if (typeof crypto !== "undefined" && typeof crypto.randomUUID === "function") {
    return crypto.randomUUID().toUpperCase();
  }
  return "xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx"
    .replace(/[xy]/g, (c) => {
      const r = (Math.random() * 16) | 0;
      const v = c === "x" ? r : (r & 0x3) | 0x8;
      return v.toString(16);
    })
    .toUpperCase();
}
