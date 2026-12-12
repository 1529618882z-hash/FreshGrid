import { canonicalCore, expandAlternatives, isAlwaysAvailableBasic } from "./recipeMatcher";
import { matchShelfLifeRule } from "./shelfLifeCalculator";
import {
  formatIngredientAmount,
  makeId,
  NutritionSnapshot,
  RecipeIngredient,
  RecipeQualityStandards,
  RecipeRecord,
  RecipeStep,
  scaleNutrition,
  ShelfLifeRule,
} from "./types";

const COOKWARE_KEYWORDS: Array<[string, string[]]> = [
  ["rice_cooker", ["电饭煲", "电饭锅", "煮饭键", "焖饭"]],
  ["steamer", ["电蒸锅", "蒸锅", "上汽", "隔水蒸", "蒸箱"]],
  ["air_fryer", ["空气炸锅", "炸锅"]],
  ["microwave", ["微波炉", "微波", "高火叮", "叮"]],
  ["oven", ["烤箱", "上下火", "预热"]],
  ["nonstick_pan", ["不粘锅", "平底锅", "香煎", "少油煎"]],
  ["wok", ["炒锅", "爆香", "翻炒", "颠锅", "大火炒", "热锅"]],
  ["soup_pot", ["汤锅", "奶锅", "砂锅", "炖锅", "煮面", "水沸", "沸水"]],
  ["blender", ["破壁机", "榨汁机", "料理机", "搅拌机"]],
  ["health_pot", ["养生壶"]],
  ["no_cook", ["免开火", "凉拌", "直接组装", "无需加热"]],
];

const INGREDIENT_HEADERS: Array<[string, string, boolean]> = [
  ["炒制调料", "炒制调料", true],
  ["腌制调料", "腌料", true],
  ["腌制料", "腌料", true],
  ["准备材料", "主料", false],
  ["所需食材", "主料", false],
  ["调味汁", "酱汁", true],
  ["调味料", "炒制调料", true],
  ["主料", "主料", false],
  ["食材", "主料", false],
  ["材料", "主料", false],
  ["用料", "主料", false],
  ["配料", "辅料", false],
  ["辅料", "辅料", false],
  ["配菜", "辅料", false],
  ["腌料", "腌料", true],
  ["酱汁", "酱汁", true],
  ["料汁", "酱汁", true],
  ["碗汁", "酱汁", true],
  ["蘸料", "酱汁", true],
  ["汤底", "酱汁", true],
  ["调料", "炒制调料", true],
  ["调味", "炒制调料", true],
];

const STEP_HEADERS: Array<[string, string]> = [
  ["制作步骤", "烹饪"], ["制作方法", "烹饪"], ["烹饪步骤", "烹饪"],
  ["前期处理", "预处理"], ["准备工作", "预处理"], ["预处理", "预处理"], ["备菜", "预处理"],
  ["炒制", "炒制"], ["烹制", "烹饪"], ["烹饪", "烹饪"], ["炖煮", "炖煮"],
  ["煮制", "煮制"], ["蒸制", "蒸制"], ["焖煮", "焖煮"], ["烘烤", "烘烤"],
  ["煎制", "煎制"], ["组装", "组装"], ["收尾", "收尾"],
  ["步骤", "步骤"], ["做法", "做法"], ["教程", "步骤"], ["操作", "步骤"],
];

const SEASONING_KEYWORDS = new Set([
  "盐", "食盐", "生抽", "老抽", "酱油", "蚝油", "鱼露", "陈醋", "香醋", "米醋", "白醋", "醋",
  "料酒", "花雕酒", "食用油", "炒制用油", "腌制用油", "底油", "花生油", "橄榄油", "香油", "芝麻油", "花椒油", "辣椒油",
  "白糖", "白砂糖", "冰糖", "红糖", "糖", "黑胡椒", "白胡椒", "胡椒粉", "孜然", "孜然粉", "五香粉",
  "十三香", "辣椒面", "辣椒粉", "鸡精", "味精", "松鲜鲜", "淀粉", "玉米淀粉", "生粉",
  "小葱", "葱花", "葱", "生姜", "姜", "姜片", "大蒜", "蒜", "蒜末", "蒜瓣", "香菜",
  "老干妈", "豆瓣酱", "郫县豆瓣", "韩式辣酱", "剁椒", "番茄酱", "照烧汁", "油醋汁", "沙拉酱", "芝麻酱", "花生酱",
]);

const UNIT_TO_GRAMS: Record<string, number> = {
  g: 1, 克: 1, kg: 1000, 千克: 1000, 公斤: 1000, 斤: 500, 两: 50,
  ml: 1, 毫升: 1, l: 1000, 升: 1000,
  勺: 15, 大勺: 15, 汤匙: 15, tbsp: 15, 小勺: 5, 茶匙: 5, tsp: 5,
  杯: 200, 碗: 180, 瓣: 4, 片: 12, 段: 10, 根: 15, 把: 30, 撮: 2, 颗: 25,
  袋: 120, 包: 120, 盒: 200, 罐: 150, 瓶: 250, 份: 150, 块: 40,
};

const STANDARD_UNITS =
  "kg|g|ml|l|tbsp|tsp|千克|公斤|毫升|克|升|斤|两|大勺|小勺|汤匙|茶匙|勺|个|颗|根|枚|只|片|块|把|瓣|段|袋|包|盒|罐|瓶|碗|杯|份|撮";

function canonicalUnit(raw: string): string {
  const l = raw.toLowerCase();
  if (l === "克") return "g";
  if (l === "千克" || l === "公斤") return "kg";
  if (l === "毫升") return "ml";
  if (l === "升") return "L";
  return raw;
}

function matchRuleFlexible(name: string, rules: ShelfLifeRule[]): ShelfLifeRule | null {
  const direct = matchShelfLifeRule(name, rules);
  if (direct) return direct;
  for (const alt of expandAlternatives(name)) {
    const core = canonicalCore(alt);
    const hit = matchShelfLifeRule(core, rules);
    if (hit) return hit;
  }
  return null;
}

function estimateGrams(amount: number, unit: string, rule: ShelfLifeRule, isSeasoning: boolean): number {
  const u = unit.trim().toLowerCase();
  if (amount <= 0) return isSeasoning ? 3 : 50;
  if (["个", "枚", "只", "piece"].includes(u)) return amount * (rule.gramsPerPiece ?? 100);
  if (UNIT_TO_GRAMS[u] !== undefined) return amount * UNIT_TO_GRAMS[u];
  if (rule.gramsPerPiece) return amount * rule.gramsPerPiece;
  return amount;
}

export function estimateIngredientKcal(
  name: string,
  amount: number,
  unit: string,
  isSeasoning: boolean,
  rules: ShelfLifeRule[],
): number {
  if (isAlwaysAvailableBasic(name)) return 0;
  const rule = matchRuleFlexible(name, rules);
  if (!rule || rule.defaultKcalPer100g === null || rule.defaultKcalPer100g === undefined) return 0;
  const grams = estimateGrams(amount, unit, rule, isSeasoning);
  return Math.round((rule.defaultKcalPer100g * grams) / 100);
}

export function estimateRecipeNutrition(
  ingredients: RecipeIngredient[],
  servings: number,
  rules: ShelfLifeRule[],
): NutritionSnapshot {
  let kcal = 0;
  let proteinG = 0;
  let carbsG = 0;
  let fatG = 0;
  for (const ing of ingredients) {
    if (isAlwaysAvailableBasic(ing.name)) continue;
    const rule = matchRuleFlexible(ing.name, rules);
    if (rule && rule.defaultKcalPer100g !== null && rule.defaultKcalPer100g !== undefined) {
      const factor = estimateGrams(ing.amount, ing.unit, rule, ing.isPantrySeasoning) / 100;
      kcal += rule.defaultKcalPer100g * factor;
      proteinG += (rule.defaultProteinPer100g ?? 0) * factor;
      carbsG += (rule.defaultCarbsPer100g ?? 0) * factor;
      fatG += (rule.defaultFatPer100g ?? 0) * factor;
    } else if (ing.estimatedKcal > 0) {
      kcal += ing.estimatedKcal;
    }
  }
  const d = Math.max(1, servings);
  return {
    kcal: Math.round(kcal / d),
    proteinG: Math.round(proteinG / d),
    carbsG: Math.round(carbsG / d),
    fatG: Math.round(fatG / d),
  };
}

export function groupedIngredients(
  list: RecipeIngredient[],
): Array<{ title: string; items: RecipeIngredient[] }> {
  const hasGroup = list.some((i) => Boolean(i.group?.trim()));
  if (!hasGroup) {
    const mains = list.filter((i) => !i.isPantrySeasoning);
    const seasonings = list.filter((i) => i.isPantrySeasoning);
    const res: Array<{ title: string; items: RecipeIngredient[] }> = [];
    if (mains.length > 0) res.push({ title: "主料", items: mains });
    if (seasonings.length > 0) res.push({ title: "调料", items: seasonings });
    return res.length > 0 ? res : [{ title: "主料", items: list }];
  }
  const order: string[] = [];
  const map = new Map<string, RecipeIngredient[]>();
  for (const item of list) {
    const key = item.group?.trim() || (item.isPantrySeasoning ? "炒制调料" : "主料");
    if (!map.has(key)) {
      order.push(key);
      map.set(key, []);
    }
    map.get(key)!.push(item);
  }
  return order.map((title) => ({ title, items: map.get(title) ?? [] }));
}

export function groupedSteps(list: RecipeStep[]): Array<{ title: string; items: RecipeStep[] }> {
  const sorted = [...list].sort((a, b) => a.index - b.index);
  if (!sorted.some((s) => Boolean(s.phase?.trim()))) {
    return [{ title: "烹饪步骤", items: sorted }];
  }
  const order: string[] = [];
  const map = new Map<string, RecipeStep[]>();
  for (const s of sorted) {
    const key = s.phase?.trim() || "炒制";
    if (!map.has(key)) {
      order.push(key);
      map.set(key, []);
    }
    map.get(key)!.push(s);
  }
  return order.map((title) => ({ title, items: map.get(title) ?? [] }));
}

export function inferStepPhase(instruction: string): string {
  const text = instruction.trim();
  if (!text) return "烹饪";
  const hasActiveStirFry = ["翻炒", "爆香", "热锅", "炒锅", "下锅", "滑炒", "煸炒", "锅烧热"].some((k) => text.includes(k));
  if (
    ["料汁", "酱汁", "碗汁", "调味汁", "蘸料", "调汁", "拌面汁", "炒面汁"].some((k) => text.includes(k)) &&
    ["混合", "调匀", "拌匀", "搅匀", "搅散", "调成"].some((k) => text.includes(k)) &&
    !hasActiveStirFry &&
    !text.includes("倒入")
  ) {
    return "调制料汁";
  }
  if (["腌制", "腌", "上浆", "抓匀", "静置", "抓拌", "锁水", "小苏打", "嫩肉"].some((k) => text.includes(k)) && !hasActiveStirFry) {
    return "腌制上浆";
  }
  if (["煮面", "焯水", "飞水", "水烧开", "水开后", "沸水", "烧开水", "过凉", "过冷水", "烫熟", "煮熟", "煮沸"].some((k) => text.includes(k)) && !hasActiveStirFry) {
    return "焯水煮面";
  }
  if (["上汽", "隔水蒸", "蒸锅", "电蒸锅", "蒸制", "蒸熟"].some((k) => text.includes(k))) return "蒸制";
  if (["焖煮", "焖饭", "电饭煲", "电饭锅", "加盖焖", "小火焖", "焖"].some((k) => text.includes(k))) return "焖煮";
  if (["炖煮", "小火炖", "慢炖", "砂锅", "煲汤", "炖"].some((k) => text.includes(k))) return "炖煮";
  if (["烤箱", "空气炸锅", "炸锅", "烘烤", "上下火", "烤至", "烤"].some((k) => text.includes(k))) return "烘烤";
  if (["平底锅", "香煎", "干煎", "煎至", "两面微焦", "煎熟", "煎"].some((k) => text.includes(k))) return "煎制";
  if (
    ["收汁", "关火", "装盘", "摆盘", "撒葱花", "撒上葱花", "撒芝麻", "即可食用", "淋香油"].some((k) => text.includes(k)) &&
    !["热锅", "爆香", "烧热"].some((k) => text.includes(k))
  ) {
    return "收汁出锅";
  }
  if (hasActiveStirFry || ["炒出", "炒熟", "炒香", "中大火", "大火炒", "倒油", "炒"].some((k) => text.includes(k))) {
    return "炒制";
  }
  if (["切", "洗", "浸泡", "泡发", "剥", "刮", "拍碎", "捣碎", "打散", "沥干", "控干", "撕", "去皮", "去骨", "去籽", "改刀", "备用"].some((k) => text.includes(k))) {
    return "备菜切配";
  }
  if (["铺在", "浇在", "盖在", "拌匀", "组装", "盛米饭"].some((k) => text.includes(k))) return "组装";
  if (text.includes("出锅") || text.includes("盛出")) return "收汁出锅";
  return "烹饪";
}

function normalizeChineseNumerals(text: string): string {
  let r = text
    .replace(/一个半/g, "1.5个")
    .replace(/一勺半/g, "1.5勺")
    .replace(/两勺半/g, "2.5勺");
  const pairs: Array<[string, string]> = [
    ["半", "0.5"], ["一", "1"], ["两", "2"], ["二", "2"],
    ["三", "3"], ["四", "4"], ["五", "5"], ["六", "6"], ["七", "7"], ["八", "8"],
  ];
  const unitGroup = "(?:大勺|小勺|汤匙|茶匙|勺|个|颗|根|枚|只|片|块|把|瓣|段|袋|包|盒|罐|瓶|碗|杯|份|斤|两)";
  for (const [cn, num] of pairs) {
    r = r.replace(new RegExp(`${cn}(?=${unitGroup})`, "g"), num);
  }
  return r;
}

function splitInlineIngredientsSmart(line: string): string[] {
  const trimmed = line.trim();
  if (!trimmed) return [];
  const placeholder = "§APPROX§";
  const protectedStr = trimmed.replace(
    /[，,、;；]\s*(?=(?:重?约|大约|大概|左右|净重|去皮后约|去骨后约)?\s*[0-9一两二三四五六七八半]+(?:\.[0-9]+)?(?:\s*[-—–~～至到]\s*[0-9]+(?:\.[0-9]+)?)?\s*(?:kg|g|ml|l|克|千克|毫升|升))/gi,
    placeholder,
  );
  return protectedStr
    .split(/[、，,;；]/)
    .map((p) => p.replaceAll(placeholder, "，").trim())
    .filter(Boolean);
}

function isLikelySeasoning(name: string, rules: ShelfLifeRule[]): boolean {
  if (SEASONING_KEYWORDS.has(name)) return true;
  if (name.endsWith("用油") || name.endsWith("底油") || name.endsWith("酱汁")) return true;
  const rule = matchRuleFlexible(name, rules);
  return rule?.foodGroup === "condiment" || rule?.foodGroup === "oil";
}

function parseIngredientLine(
  rawLine: string,
  group: string,
  forceSeasoning: boolean,
  rules: ShelfLifeRule[],
): RecipeIngredient | null {
  let line = rawLine
    .trim()
    .replace(/^[-•·*▪▸◆●]\s*/, "")
    .replace(/^[0-9]+[、.．]\s*/, "")
    .trim();
  if (!line || line.endsWith(":")) return null;

  const isOptional = /可选|选放|可不放/.test(line);
  line = line.replace(/[（(][^）)]*(?:可选|选放|可不放)[^）)]*[）)]/g, "").trim();
  const normalizedLine = normalizeChineseNumerals(line);

  const dualRe = /^([^\d:，,(（]+?)\s*([0-9]+(?:\.[0-9]+)?)\s*(个|颗|根|枚|只|片|块|把|瓣|段|袋|包|盒|罐|瓶|碗|杯|份|勺|大勺|小勺)\s*(?:[，,/\s]+|[（(])\s*(?:重?约|大约|大概|净重|去皮后约|去骨后约)?\s*([0-9]+(?:\.[0-9]+)?)(?:\s*[-—–~～至到]\s*([0-9]+(?:\.[0-9]+)?))?\s*(kg|g|ml|l|千克|公斤|毫升|克|升)\s*[）)]?$/i;
  const dual = normalizedLine.match(dualRe);
  if (dual) {
    const name = dual[1].trim();
    const countNote = `${dual[2]}${dual[3]}`;
    const low = Number(dual[4]);
    const high = dual[5] ? Number(dual[5]) : null;
    const unit = canonicalUnit(dual[6]);
    const finalWeight = high !== null ? Math.round(((low + high) / 2) * 10) / 10 : low;
    const note = high !== null ? `${countNote}，约${dual[4]}-${dual[5]}${unit}` : countNote;
    const isSeasoning = forceSeasoning || isLikelySeasoning(name, rules);
    return {
      id: makeId(), name, amount: finalWeight, unit, group, note, isOptional,
      isPantrySeasoning: isSeasoning,
      estimatedKcal: estimateIngredientKcal(name, finalWeight, unit, isSeasoning, rules),
    };
  }

  const rangeRe = new RegExp(`^([^\\d:]+?)[\\s:]*(?:约|大约)?\\s*([0-9]+(?:\\.[0-9]+)?)\\s*[-—–~～至到]+\\s*([0-9]+(?:\\.[0-9]+)?)\\s*(${STANDARD_UNITS})?$`, "i");
  const rangeM = normalizedLine.match(rangeRe);
  if (rangeM) {
    const name = rangeM[1].trim();
    const low = Number(rangeM[2]);
    const high = Number(rangeM[3]);
    const unit = rangeM[4] ? canonicalUnit(rangeM[4]) : "g";
    const mid = Math.round(((low + high) / 2) * 10) / 10;
    const isSeasoning = forceSeasoning || isLikelySeasoning(name, rules);
    return {
      id: makeId(), name, amount: mid, unit, group, note: `${rangeM[2]}-${rangeM[3]}${unit}`, isOptional,
      isPantrySeasoning: isSeasoning,
      estimatedKcal: estimateIngredientKcal(name, mid, unit, isSeasoning, rules),
    };
  }

  const vagueM = line.match(/(适量|少许|若干|一点|一点点|按口味)$/);
  if (vagueM && vagueM.index !== undefined) {
    const name = line.slice(0, vagueM.index).replace(/[:\s]+$/, "").trim();
    if (!name) return null;
    return {
      id: makeId(), name, amount: 0, unit: "适量", group, note: null, isOptional,
      isPantrySeasoning: true,
      estimatedKcal: estimateIngredientKcal(name, 0, "g", true, rules),
    };
  }

  const tailRe = new RegExp(`^([^\\d:]+?)[\\s:]*(?:约|大约|大概)?\\s*([0-9]+(?:\\.[0-9]+)?)\\s*(${STANDARD_UNITS})?(?:左右)?$`, "i");
  const tailM = normalizedLine.match(tailRe);
  if (tailM) {
    const name = tailM[1].replace(/(?:约|大约|大概)$/, "").trim();
    const amount = Number(tailM[2]);
    const unit = tailM[3] ? canonicalUnit(tailM[3]) : "个";
    if (!name) return null;
    const isSeasoning = forceSeasoning || isLikelySeasoning(name, rules);
    return {
      id: makeId(), name, amount, unit, group, note: null, isOptional,
      isPantrySeasoning: isSeasoning,
      estimatedKcal: estimateIngredientKcal(name, amount, unit, isSeasoning, rules),
    };
  }

  const headRe = new RegExp(`^(?:约|大约)?\\s*([0-9]+(?:\\.[0-9]+)?)\\s*(${STANDARD_UNITS})\\s*(.+)$`, "i");
  const headM = normalizedLine.match(headRe);
  if (headM) {
    const amount = Number(headM[1]);
    const unit = canonicalUnit(headM[2]);
    const name = headM[3].trim();
    if (!name) return null;
    const isSeasoning = forceSeasoning || isLikelySeasoning(name, rules);
    return {
      id: makeId(), name, amount, unit, group, note: null, isOptional,
      isPantrySeasoning: isSeasoning,
      estimatedKcal: estimateIngredientKcal(name, amount, unit, isSeasoning, rules),
    };
  }

  if (["约", "大约", "大概"].includes(line)) return null;
  const isSeasoning = forceSeasoning || isLikelySeasoning(line, rules);
  return {
    id: makeId(),
    name: line.slice(0, 28),
    amount: isSeasoning ? 0 : 1,
    unit: isSeasoning ? "适量" : "份",
    group,
    note: null,
    isOptional,
    isPantrySeasoning: isSeasoning,
    estimatedKcal: estimateIngredientKcal(line, isSeasoning ? 0 : 1, isSeasoning ? "g" : "份", isSeasoning, rules),
  };
}

function matchSingleHeader(stripped: string, header: string): string | null {
  if (stripped === header || stripped === `${header}:` || stripped === `${header}】` || stripped === `${header}]`) {
    return "";
  }
  if (stripped.startsWith(`${header}:`)) return stripped.slice(header.length + 1).trim();
  if (stripped.startsWith(`${header}】`) || stripped.startsWith(`${header}]`)) {
    return stripped.slice(header.length + 1).replace(/^[:\s]+/, "").trim();
  }
  return null;
}

function extractTimerSeconds(step: string): number | null {
  const hr = step.match(/([0-9]+(?:\.[0-9]+)?)\s*(?:小时|h)/i);
  if (hr && Number(hr[1]) > 0 && Number(hr[1]) <= 6) return Math.round(Number(hr[1]) * 3600);
  const min = step.match(/([0-9]+)\s*(?:分钟|分)(?!钟?后?加)/);
  if (min && Number(min[1]) > 0 && Number(min[1]) <= 180) return Number(min[1]) * 60;
  const sec = step.match(/([0-9]+)\s*秒/);
  if (sec && Number(sec[1]) >= 10 && Number(sec[1]) <= 600) return Number(sec[1]);
  const cn: Array<[string, number]> = [
    ["十五分钟", 15], ["二十分钟", 20], ["三十分钟", 30], ["十分钟", 10],
    ["八分钟", 8], ["六分钟", 6], ["五分钟", 5], ["三分钟", 3], ["两分钟", 2], ["一分钟", 1],
  ];
  for (const [w, m] of cn) if (step.includes(w)) return m * 60;
  return null;
}

export function parseLocalRecipeText(rawText: string, rules: ShelfLifeRule[]): RecipeRecord {
  const now = Date.now();
  const normalized = rawText.replace(/\r\n/g, "\n").replace(/\r/g, "\n").replace(/：/g, ":");
  const lines = normalized.split("\n").map((l) => l.trim()).filter(Boolean);

  type Mode =
    | { kind: "header" }
    | { kind: "ingredients"; group: string; isSeasoning: boolean }
    | { kind: "steps"; phase: string }
    | { kind: "quality" }
    | { kind: "nutrition" };

  let mode: Mode = { kind: "header" };
  let title = "";
  const summaryParts: string[] = [];
  const rawIngredients: Array<{ line: string; group: string; isSeasoning: boolean }> = [];
  const rawSteps: Array<{ line: string; phase: string }> = [];
  const quality: RecipeQualityStandards = { color: "", texture: "", taste: "", state: "" };
  const nutritionLines: string[] = [];

  const consumeQuality = (line: string) => {
    const cleaned = line.replace(/^[-•·*▪▸◆●]\s*/, "").trim();
    const c = matchSingleHeader(cleaned, "色泽");
    if (c !== null) { quality.color = c; return; }
    const t = matchSingleHeader(cleaned, "口感");
    if (t !== null) { quality.texture = t; return; }
    const ta = matchSingleHeader(cleaned, "味道") ?? matchSingleHeader(cleaned, "风味");
    if (ta !== null) { quality.taste = ta; return; }
    const st = matchSingleHeader(cleaned, "状态");
    if (st !== null) { quality.state = st; return; }
    if (cleaned) quality.state = quality.state ? `${quality.state}；${cleaned}` : cleaned;
  };

  for (const rawLine of lines) {
    if (
      /^[-—–=_*~·\s]{2,}$/.test(rawLine) ||
      /^20[0-9]{2}年[0-9]{1,2}月[0-9]{1,2}日(?:\s+[0-9]{1,2}:[0-9]{2})?$/.test(rawLine) ||
      /^[a-zA-Z]$/.test(rawLine) ||
      (rawLine.startsWith("#") && !rawLine.includes(":") && rawLine.split(/\s+/).every((p) => p.startsWith("#")))
    ) {
      continue;
    }

    const stripped = rawLine.replace(/^[#【[\s*•·▪◆●]+/, "").replace(/\*+$/, "").trim();

    let handled = false;
    for (const h of ["成品标准", "出锅标准", "验收标准", "成品要求"]) {
      const inline = matchSingleHeader(stripped, h);
      if (inline !== null) {
        mode = { kind: "quality" };
        if (inline) consumeQuality(inline);
        handled = true;
        break;
      }
    }
    if (handled) continue;

    for (const h of ["热量及营养", "营养及热量", "营养成分", "热量参考", "热量估算", "营养信息", "营养数据"]) {
      const inline = matchSingleHeader(stripped, h);
      if (inline !== null) {
        mode = { kind: "nutrition" };
        if (inline) nutritionLines.push(inline);
        handled = true;
        break;
      }
    }
    if (handled) continue;

    for (const [h, group, isSeasoning] of INGREDIENT_HEADERS) {
      const inline = matchSingleHeader(stripped, h);
      if (inline !== null) {
        mode = { kind: "ingredients", group, isSeasoning };
        if (inline) {
          for (const part of splitInlineIngredientsSmart(inline)) {
            rawIngredients.push({ line: part, group, isSeasoning });
          }
        }
        handled = true;
        break;
      }
    }
    if (handled) continue;

    for (const [h, phase] of STEP_HEADERS) {
      const inline = matchSingleHeader(stripped, h);
      if (inline !== null) {
        mode = { kind: "steps", phase };
        if (inline) rawSteps.push({ line: inline, phase });
        handled = true;
        break;
      }
    }
    if (handled) continue;

    if (/^(份量|分量|耗时|时间|人数|难度):/.test(rawLine)) continue;
    if (/^[-•·*]?\s*(总热量|热量|蛋白质|脂肪|碳水化合物|碳水):/.test(rawLine)) {
      nutritionLines.push(rawLine);
      continue;
    }

    const looksStep = /^(?:[0-9]{1,2}[.、．)）]|[①②③④⑤⑥⑦⑧⑨⑩]|第[一二三四五六七八九十0-9]+步|step\s*[0-9]+)/i.test(rawLine);
    const looksIng = /(?:[0-9]+(?:\.[0-9]+)?|半|一|两|二|三)\s*(?:g|kg|ml|l|克|毫升|勺|个|颗|根|片|块|袋|包|盒|把|瓣)|适量$|少许$/i.test(rawLine);

    if (mode.kind === "header") {
      if (!title) title = rawLine.replace(/^[#【[*]+\s*/, "").replace(/\s*[】\]*]+$/, "").trim();
      else if (looksStep) {
        mode = { kind: "steps", phase: "步骤" };
        rawSteps.push({ line: rawLine, phase: "步骤" });
      } else if (looksIng) {
        mode = { kind: "ingredients", group: "主料", isSeasoning: false };
        for (const p of splitInlineIngredientsSmart(rawLine)) {
          rawIngredients.push({ line: p, group: "主料", isSeasoning: false });
        }
      } else if (summaryParts.length < 2 && rawLine.length > 2) {
        summaryParts.push(rawLine);
      }
    } else if (mode.kind === "ingredients") {
      if (looksStep && rawLine.length > 10) {
        mode = { kind: "steps", phase: "步骤" };
        rawSteps.push({ line: rawLine, phase: "步骤" });
      } else {
        for (const p of splitInlineIngredientsSmart(rawLine)) {
          rawIngredients.push({ line: p, group: mode.group, isSeasoning: mode.isSeasoning });
        }
      }
    } else if (mode.kind === "steps") {
      rawSteps.push({ line: rawLine, phase: mode.phase });
    } else if (mode.kind === "quality") {
      consumeQuality(rawLine);
    } else {
      nutritionLines.push(rawLine);
    }
  }

  const cnMap: Record<string, number> = { 一: 1, 两: 2, 二: 2, 三: 3, 四: 4, 五: 5, 六: 6 };
  const servM =
    normalized.match(/(?:份量|分量|人数)\s*:\s*([1-8一两二三四五六])/) ??
    normalized.match(/([1-8一两二三四五六])\s*人(?:份|食)/);
  const baseServings = servM ? (Number(servM[1]) || cnMap[servM[1]] || 1) : 1;

  const ingredients = rawIngredients
    .map((e) => parseIngredientLine(e.line, e.group, e.isSeasoning, rules))
    .filter((x): x is RecipeIngredient => x !== null);

  const steps: RecipeStep[] = [];
  for (const s of rawSteps) {
    const cleaned = s.line
      .replace(/^(?:[0-9]{1,2}[.、．)）]\s*|[①②③④⑤⑥⑦⑧⑨⑩]\s*|第[一二三四五六七八九十0-9]+步[:\s]*|step\s*[0-9]+[:.\s]*|[-•·]\s*)/i, "")
      .trim();
    if (!cleaned) continue;
    const phase = s.phase === "步骤" || s.phase === "做法" ? inferStepPhase(cleaned) : s.phase;
    steps.push({
      id: makeId(),
      index: steps.length + 1,
      phase,
      instruction: cleaned,
      timerSeconds: extractTimerSeconds(cleaned),
    });
  }

  const totalTimerMins = Math.floor(steps.reduce((acc, s) => acc + (s.timerSeconds ?? 0), 0) / 60);
  const expMinM = normalized.match(/(?:耗时|总时间|烹饪时间|约需|用时)[^0-9]{0,4}([0-9]{1,3})\s*分/);
  const prepMinutes = Math.max(3, expMinM ? Number(expMinM[1]) : totalTimerMins > 0 ? totalTimerMins + 5 : 15);

  const cookware = COOKWARE_KEYWORDS.filter(([, kws]) => kws.some((k) => normalized.includes(k)))
    .map(([code]) => code)
    .slice(0, 3);

  const nutriText = nutritionLines.join("\n").replace(/千卡|大卡/g, "kcal").replace(/千焦/g, "kJ").replace(/克/g, "g");
  const extractMetric = (re: RegExp): number => {
    const m = nutriText.match(re);
    if (!m) return 0;
    const low = Number(m[1]) || 0;
    const high = m[2] ? Number(m[2]) : null;
    return high !== null ? Math.round(((low + high) / 2) * 10) / 10 : low;
  };
  let expKcal = extractMetric(/(?:总热量|热量|能量)[^0-9]{0,8}([0-9]+(?:\.[0-9]+)?)(?:\s*[-—–~～]\s*([0-9]+(?:\.[0-9]+)?))?\s*kcal/i);
  if (expKcal <= 0) expKcal = extractMetric(/(?:总热量|热量|能量)[^0-9]{0,8}([0-9]+(?:\.[0-9]+)?)/);
  const expP = extractMetric(/(?:蛋白质|蛋白)[^0-9]{0,8}([0-9]+(?:\.[0-9]+)?)(?:\s*[-—–~～]\s*([0-9]+(?:\.[0-9]+)?))?/);
  const expF = extractMetric(/脂肪[^0-9]{0,8}([0-9]+(?:\.[0-9]+)?)(?:\s*[-—–~～]\s*([0-9]+(?:\.[0-9]+)?))?/);
  const expC = extractMetric(/(?:碳水化合物|碳水)[^0-9]{0,8}([0-9]+(?:\.[0-9]+)?)(?:\s*[-—–~～]\s*([0-9]+(?:\.[0-9]+)?))?/);
  const isPerServ = /每份|单份/.test(nutriText);
  const div = isPerServ ? 1 : Math.max(1, baseServings);

  const perServing: NutritionSnapshot =
    expKcal > 0 || expP > 0 || expF > 0 || expC > 0
      ? {
          kcal: Math.round(expKcal / div),
          proteinG: Math.round(expP / div),
          carbsG: Math.round(expC / div),
          fatG: Math.round(expF / div),
        }
      : estimateRecipeNutrition(ingredients, baseServings, rules);

  const hasQuality = Boolean(quality.color || quality.texture || quality.taste || quality.state);

  const flavorTags = new Set<string>();
  if (["酸辣", "剁椒", "小米辣", "美人椒", "泡菜", "陈醋", "柠檬", "酸汤", "打抛"].some((k) => normalized.includes(k))) flavorTags.add("酸辣");
  if (["老干妈", "豆瓣酱", "麻辣", "红烧", "重口", "火锅", "咖喱", "孜然", "辣酱", "打抛", "鱼露"].some((k) => normalized.includes(k))) flavorTags.add("重口");
  if (["清淡", "白灼", "清蒸", "水煮", "少油", "无油", "沙拉", "酸奶"].some((k) => normalized.includes(k))) flavorTags.add("清淡");
  if (flavorTags.size === 0 || ["生抽", "蚝油", "咸鲜", "照烧", "黑椒", "番茄"].some((k) => normalized.includes(k))) flavorTags.add("咸鲜");

  const goalTags = new Set<string>();
  if (normalized.includes("减脂") || normalized.includes("低卡") || (perServing.kcal > 0 && perServing.kcal <= 420 && perServing.proteinG >= 20)) goalTags.add("减脂");
  if (normalized.includes("放纵") || normalized.includes("芝士") || normalized.includes("五花肉") || perServing.kcal >= 620) goalTags.add("放纵");
  if (goalTags.size === 0 || (perServing.kcal >= 300 && perServing.kcal <= 620)) goalTags.add("均衡");

  return {
    id: makeId(),
    title: (title || "导入菜谱").slice(0, 36),
    summary: summaryParts.join(" ").slice(0, 80) || "标准 SOP 菜谱，已自动量化食材与营养。",
    sourceRaw: "importedText",
    baseServings,
    prepMinutes,
    flavorTags: Array.from(flavorTags).sort(),
    goalTags: Array.from(goalTags).sort(),
    includesInstantFood: ["泡面", "方便面", "螺蛳粉", "速冻", "即食", "罐头", "料理包"].some((k) => normalized.includes(k)),
    requiredCookwareCodes: cookware,
    ingredients,
    steps,
    qualityStandards: hasQuality ? quality : null,
    perServingKcal: perServing.kcal,
    perServingProteinG: perServing.proteinG,
    perServingCarbsG: perServing.carbsG,
    perServingFatG: perServing.fatG,
    coverFileName: null,
    isFavorite: false,
    cookedCount: 0,
    folderName: "",
    createdAtMs: now,
    updatedAtMs: now,
  };
}

export function formatRecipeAsSOP(recipe: RecipeRecord, servings: number): string {
  const count = Math.max(1, servings);
  const scale = count / Math.max(1, recipe.baseServings);
  const out: string[] = [
    recipe.title.endsWith("SOP") ? recipe.title : `${recipe.title} SOP`,
    "",
    `份量：${count}份`,
    "",
  ];
  for (const sec of groupedIngredients(recipe.ingredients)) {
    out.push(`${sec.title}：`);
    for (const ing of sec.items) {
      const amt = formatIngredientAmount(ing, scale);
      out.push(ing.note ? `${ing.name} ${amt}（${ing.note}）` : `${ing.name} ${amt}`);
    }
    out.push("");
  }
  for (const ph of groupedSteps(recipe.steps)) {
    out.push(`${ph.title}：`);
    ph.items.forEach((step, idx) => out.push(`${idx + 1}. ${step.instruction}`));
    out.push("");
  }
  const q = recipe.qualityStandards;
  if (q && (q.color || q.texture || q.taste || q.state)) {
    out.push("成品标准：");
    if (q.color) out.push(`- 色泽：${q.color}`);
    if (q.texture) out.push(`- 口感：${q.texture}`);
    if (q.taste) out.push(`- 味道：${q.taste}`);
    if (q.state) out.push(`- 状态：${q.state}`);
    out.push("");
  }
  const total = scaleNutrition(
    {
      kcal: recipe.perServingKcal,
      proteinG: recipe.perServingProteinG,
      carbsG: recipe.perServingCarbsG,
      fatG: recipe.perServingFatG,
    },
    count,
  );
  out.push(
    "热量及营养：",
    `总热量：约${Math.round(total.kcal)}kcal`,
    `蛋白质：约${Math.round(total.proteinG)}g`,
    `脂肪：约${Math.round(total.fatG)}g`,
    `碳水化合物：约${Math.round(total.carbsG)}g`,
  );
  return out.join("\n");
}
