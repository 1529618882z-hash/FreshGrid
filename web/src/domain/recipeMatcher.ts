import { daysRemaining, isItemAvailableForCooking, urgencyForExpiry, urgencyRank } from "./shelfLifeCalculator";
import {
  formatIngredientAmount,
  FUZZY_META,
  FuzzyRemainingLevel,
  IngredientAliasRule,
  InventoryItem,
  MeasureMode,
  MeasurementUnit,
  RecipeIngredient,
  RecipeRecord,
} from "./types";

export type InventoryMatchKind = "exact" | "subtype" | "substitute";

export interface InventoryMatchHit {
  item: InventoryItem;
  isFlexible: boolean;
  matchKind: InventoryMatchKind;
}

export interface InventoryMatchGroup {
  items: InventoryItem[];
  matchKind: InventoryMatchKind;
  tier: number;
  isFlexible: boolean;
}

export interface RecipeMatchResult {
  recipe: RecipeRecord;
  score: number;
  mainMatchRatio: number;
  matchedNames: string[];
  expiringMatchedNames: string[];
  missingNames: string[];
  missingCookwareCodes: string[];
  reasonText: string;
}

export type IngredientStockMatchState =
  | { kind: "abundant"; itemName: string; label: string }
  | { kind: "subtypeMatch"; itemName: string; daysLeft: number | null; label: string }
  | { kind: "expiringSoon"; itemName: string; daysLeft: number; label: string }
  | { kind: "substitute"; itemName: string; daysLeft: number | null; label: string }
  | { kind: "lowStock"; itemName: string; label: string }
  | { kind: "alwaysAvailable"; label: string }
  | { kind: "missing"; label: string };

export interface DeductionCandidate {
  itemId: string;
  itemName: string;
  ingredientName: string;
  isFlexibleMatch: boolean;
  isSubstituteMatch: boolean;
  isUnitMismatch: boolean;
  recipeAmountText: string;
  measureMode: MeasureMode;
  currentQuantity: number;
  unit: MeasurementUnit;
  suggestedDeduction: number;
  currentFuzzyLevel: FuzzyRemainingLevel;
  targetFuzzyLevel: FuzzyRemainingLevel;
  currentPercent: number;
  targetPercent: number;
  isSelected: boolean;
}

export interface SilentDeductionPlan {
  allCandidates: DeductionCandidate[];
  autoCandidates: DeductionCandidate[];
  skippedManualCount: number;
}

type CulinaryForm =
  | "wholeRaw"
  | "stewCut"
  | "boneIn"
  | "minced"
  | "processed"
  | "stapleOrBaked"
  | "cookingOil"
  | "sauceOrCondiment"
  | "drySpiceOrPowder";

const STRIPPABLE_PREFIXES = [
  "去皮去骨", "去骨去皮", "特级初榨", "黑安格斯", "肥瘦相间", "二八肥瘦", "三七肥瘦",
  "去虾线", "可生食", "零添加", "无公害", "安格斯", "炒制用", "腌制用", "烹饪用",
  "凉拌用", "煎制用", "炖煮用", "带皮", "带骨", "去皮", "去骨", "剔骨", "无骨",
  "无刺", "去籽", "去蒂", "去核", "去壳", "去根", "去筋", "洗净", "沥干", "新鲜",
  "冷鲜", "冰鲜", "冷冻", "速冻", "解冻", "原切", "鲜切", "现切", "手切", "厚切",
  "薄切", "谷饲", "草饲", "供港", "高原", "霜打", "生态", "无抗", "精品", "精选",
  "优选", "特选", "优质", "正宗", "澳洲", "进口", "国产", "安心", "严选", "纯瘦",
  "农家", "有机", "散养", "薄盐", "低钠", "低脂", "脱脂", "全脂", "无糖", "特级",
  "即食", "整颗", "整个", "手撕", "鲜嫩", "切块", "切片", "切丁", "切丝", "切碎",
  "广式", "川味", "日式", "韩式", "泰式", "五常", "东北",
  "熟", "生", "鲜", "嫩", "老", "纯", "大", "小",
];

const CUT_SUFFIXES = [
  "绞肉", "肉馅", "肉末", "肉丁", "肉丝", "肉片", "肉块",
  "丁", "丝", "片", "块", "末", "蓉", "泥", "段", "圈", "条", "碎", "粒", "瓣", "头", "馅", "柳", "卷",
];

const EXACT_ALIASES: Record<string, string> = {
  西红柿: "番茄", 马铃薯: "土豆", 洋芋: "土豆", 西蓝花: "西兰花", 绿菜花: "西兰花", 花椰菜: "菜花",
  小葱: "葱", 香葱: "葱", 葱花: "葱", 葱段: "葱", 葱末: "葱",
  大蒜: "蒜", 蒜瓣: "蒜", 蒜头: "蒜", 蒜末: "蒜", 蒜片: "蒜", 蒜蓉: "蒜", 蒜泥: "蒜", 独头蒜: "蒜",
  生姜: "姜", 姜片: "姜", 姜丝: "姜", 姜末: "姜", 姜蓉: "姜", 老姜: "姜", 嫩姜: "姜",
  食盐: "盐", 海盐: "盐", 精盐: "盐",
  白砂糖: "白糖", 细砂糖: "白糖", 绵白糖: "白糖",
  生粉: "淀粉", 玉米淀粉: "淀粉",
  炒制用油: "食用油", 腌制用油: "食用油", 底油: "食用油", 炒菜油: "食用油", 色拉油: "食用油", 植物油: "食用油",
  辣白菜: "泡菜", 韩式泡菜: "泡菜",
  卷心菜: "包菜", 圆白菜: "包菜", 甘蓝: "包菜",
  小米辣: "小米辣", 小米椒: "小米辣", 朝天椒: "小米辣", 指天椒: "小米辣", 泰椒: "小米辣",
  小苏打: "小苏打", 老干妈: "老干妈", 大葱: "大葱", 大白菜: "大白菜", 小白菜: "小白菜",
  小排: "小排", 小番茄: "小番茄", 小油菜: "小油菜", 老豆腐: "老豆腐", 老抽: "老抽",
  生抽: "生抽", 生菜: "生菜", 嫩豆腐: "嫩豆腐", 熟米饭: "熟米饭",
};

const FLEXIBLE_GROUPS: string[][] = [
  ["牛肉", "牛里脊", "牛柳", "菲力", "牛上脑", "上脑", "眼肉", "牛眼肉", "肉眼", "西冷", "沙朗", "板腱", "牡蛎肉", "吊龙", "匙仁", "匙柄", "嫩牛肉", "雪花牛", "雪花牛肉", "牛霖", "牛梅花", "牛肩", "牛肩肉", "牛前腿", "牛后腿", "瘦牛肉", "牛排", "黄牛肉", "和牛", "安格斯牛", "肥牛", "肥牛卷", "牛肉卷", "牛五花", "牛米龙", "牛臀肉", "牛胸口"],
  ["牛腩", "牛腩块", "牛腱", "牛腱子", "牛腱心", "牛肋条", "牛窝骨", "牛筋"],
  ["牛肉馅", "牛肉末", "牛绞肉", "牛肉糜", "牛肉沫", "黄牛肉馅", "黄牛肉末"],
  ["猪肉", "猪里脊", "猪柳", "里脊肉", "猪瘦肉", "瘦肉", "猪梅花", "梅花肉", "五花肉", "猪五花", "前腿肉", "后腿肉", "前槽肉", "二刀肉", "夹心肉", "猪颈肉", "松板肉", "雪花猪肉", "黑猪肉", "猪腩", "猪排", "猪肩肉"],
  ["猪肉馅", "猪肉末", "肉馅", "肉末", "猪绞肉", "肉糜", "猪肉沫"],
  ["排骨", "肋排", "小排", "仔排", "猪排骨", "筒骨", "脊骨", "龙骨", "猪蹄", "猪脚"],
  ["鸡腿肉", "鸡腿", "琵琶腿", "鸡全腿", "鸡上腿", "鸡排", "手枪腿"],
  ["鸡胸肉", "鸡胸", "鸡脯肉", "鸡小胸", "鸡柳", "即食鸡胸"],
  ["鸡肉", "三黄鸡", "童子鸡", "乌鸡", "土鸡", "柴鸡", "清远鸡", "整鸡", "鸡块"],
  ["鸡翅中", "鸡翅", "鸡翅根", "鸡全翅", "翅中", "翅根"],
  ["羊肉", "羊肉卷", "肥羊", "肥羊卷", "羊腿肉", "羊后腿", "羊前腿", "羊里脊", "羊肩肉"],
  ["羊腩", "羊排", "羊蝎子"],
  ["鸭肉", "鸭胸", "鸭胸肉", "鸭腿", "老鸭", "麻鸭"],
  ["食用油", "花生油", "菜籽油", "玉米油", "大豆油", "葵花籽油", "橄榄油", "调和油", "牛油果油", "稻米油", "山茶油", "茶籽油", "核桃油", "亚麻籽油", "芥花油", "色拉油", "植物油", "油"],
  ["生抽", "酱油", "味极鲜", "一品鲜", "蒸鱼豉油", "豉油", "薄盐生抽", "头抽"],
  ["老抽", "红烧酱油", "草菇老抽"],
  ["陈醋", "香醋", "米醋", "白醋", "食醋", "黑醋", "醋"],
  ["料酒", "花雕酒", "黄酒", "味淋", "米酒", "广东米酒"],
  ["白糖", "冰糖", "红糖", "代糖", "黄冰糖", "赤藓糖醇", "糖"],
  ["淀粉", "土豆淀粉", "红薯淀粉", "太白粉", "豌豆淀粉", "木薯淀粉", "生粉", "玉米淀粉"],
  ["打抛叶", "金不换", "罗勒", "九层塔", "圣罗勒"],
  ["青椒", "红椒", "黄椒", "彩椒", "甜椒", "柿子椒", "灯笼椒", "圆椒", "螺丝椒", "薄皮椒", "杭椒", "牛角椒", "尖椒", "青尖椒", "线椒", "青线椒", "菜椒"],
  ["小米辣", "小米椒", "朝天椒", "泰椒", "指天椒", "美人椒", "红尖椒", "二荆条", "红线椒", "干辣椒", "野山椒", "泡椒"],
  ["番茄", "圣女果", "小番茄", "千禧果", "水果番茄", "沙瓤番茄"],
  ["青菜", "小白菜", "上海青", "油菜", "小油菜", "鸡毛菜", "菜心", "广东菜心", "奶白菜", "快菜"],
  ["生菜", "油麦菜", "罗马生菜", "球生菜", "奶油生菜", "紫叶生菜", "意大利生菜"],
  ["娃娃菜", "大白菜", "白菜", "黄心菜"],
  ["洋葱", "紫洋葱", "黄洋葱", "白洋葱", "紫皮洋葱", "黄皮洋葱"],
  ["米饭", "熟米饭", "隔夜饭", "即食米饭", "大米", "丝苗米", "珍珠米", "香米", "糙米", "五常大米", "东北大米"],
  ["鱼", "鱼片", "鱼柳", "巴沙鱼", "龙利鱼", "鳕鱼", "鲈鱼", "黑鱼", "三文鱼", "鲷鱼", "罗非鱼", "草鱼", "鲫鱼", "带鱼", "黄花鱼", "青花鱼", "鲭鱼"],
  ["虾", "虾仁", "基围虾", "白虾", "南美白虾", "大虾", "青虾", "黑虎虾", "明虾", "罗氏虾", "北极甜虾"],
  ["豆腐", "嫩豆腐", "内酯豆腐", "绢豆腐", "老豆腐", "北豆腐", "南豆腐", "卤水豆腐", "韧豆腐", "千叶豆腐"],
  ["豆干", "豆腐干", "香干", "豆皮", "千张", "百叶", "腐竹", "油豆皮"],
  ["蘑菇", "菌菇", "香菇", "鲜香菇", "口蘑", "白蘑菇", "杏鲍菇", "平菇", "蟹味菇", "白玉菇", "海鲜菇", "金针菇", "秀珍菇", "茶树菇", "鸡腿菇", "鹿茸菇"],
  ["牛奶", "纯牛奶", "鲜牛奶", "鲜奶", "巴氏奶", "巴氏杀菌乳", "有机奶", "有机牛奶", "脱脂牛奶", "脱脂奶", "低脂牛奶", "低脂奶", "全脂牛奶", "全脂奶", "水牛奶", "娟姗奶", "酪蛋白", "a2牛奶", "a2鲜奶"],
  ["酸奶", "希腊酸奶", "无糖酸奶", "老酸奶", "发酵乳", "风味发酵乳"],
  ["鸡蛋", "土鸡蛋", "草鸡蛋", "柴鸡蛋", "鲜鸡蛋", "乌鸡蛋", "无菌蛋", "鸭蛋"],
  ["芝士", "芝士片", "马苏里拉", "马苏里拉芝士", "奶酪", "切达", "切达芝士", "帕玛森"],
  ["火腿", "火腿肠", "午餐肉", "培根", "烤肠", "香肠", "脆皮肠", "热狗肠"],
  ["吐司", "全麦吐司", "白吐司", "牛奶吐司", "厚吐司", "面包", "贝果", "全麦面包", "法棍"],
  ["面条", "干拉条子面", "拉条子", "拉条子面", "新疆拌面", "挂面", "荞麦面", "全麦面", "拉面", "鲜面条", "乌冬面", "意面", "意大利面", "手擀面", "宽面", "细面", "刀削面", "烩面", "扯面", "碱水面", "竹升面", "阳春面", "鸡蛋面", "龙须面", "魔芋面"],
  ["粉丝", "粉条", "宽粉", "红薯粉条", "土豆粉", "米粉", "米线", "河粉", "桂林米粉", "魔芋丝"],
  ["蚝油", "鲍鱼汁"],
  ["鱼露", "虾油"],
  ["香油", "芝麻油", "小磨香油"],
  ["黑胡椒", "白胡椒", "胡椒粉", "黑胡椒粉", "白胡椒粉", "黑胡椒碎", "黑椒碎", "胡椒"],
  ["葱", "大葱", "京葱", "蒜苗", "青蒜", "红葱头", "干葱"],
  ["豆芽", "绿豆芽", "黄豆芽"],
  ["包菜", "手撕包菜", "牛心菜", "紫甘蓝"],
  ["西兰花", "菜花", "有机菜花", "松花菜"],
  ["辣椒油", "红油", "油泼辣子", "辣油"],
];

const GENERIC_PARENT_FAMILIES: Record<string, string[]> = {
  牛肉: FLEXIBLE_GROUPS[0],
  瘦牛肉: ["牛里脊", "牛柳", "菲力", "牛霖", "牛后腿", "板腱", "吊龙", "瘦牛肉"],
  牛排: ["眼肉", "牛眼肉", "肉眼", "西冷", "沙朗", "菲力", "板腱", "牛上脑", "牛排"],
  牛肉馅: FLEXIBLE_GROUPS[2],
  牛肉末: FLEXIBLE_GROUPS[2],
  猪肉: FLEXIBLE_GROUPS[3],
  瘦肉: ["猪里脊", "猪柳", "里脊肉", "猪瘦肉", "前腿肉", "后腿肉", "猪梅花", "梅花肉"],
  猪肉馅: FLEXIBLE_GROUPS[4],
  猪肉末: FLEXIBLE_GROUPS[4],
  鸡肉: [...FLEXIBLE_GROUPS[6], ...FLEXIBLE_GROUPS[7], ...FLEXIBLE_GROUPS[8]],
  羊肉: FLEXIBLE_GROUPS[10],
  鸭肉: FLEXIBLE_GROUPS[12],
  食用油: FLEXIBLE_GROUPS[13].filter((t) => t !== "油"),
  油: FLEXIBLE_GROUPS[13].filter((t) => t !== "油"),
  牛奶: FLEXIBLE_GROUPS[34],
  面条: FLEXIBLE_GROUPS[40].filter((t) => t !== "魔芋面"),
  大米: ["大米", "丝苗米", "珍珠米", "香米", "糙米", "五常大米", "东北大米"],
  青菜: FLEXIBLE_GROUPS[24],
  鸡蛋: ["鸡蛋", "土鸡蛋", "草鸡蛋", "柴鸡蛋", "鲜鸡蛋", "乌鸡蛋", "无菌蛋"],
  洋葱: FLEXIBLE_GROUPS[27],
  豆腐: FLEXIBLE_GROUPS[31].filter((t) => t !== "千叶豆腐"),
  辣椒: ["青椒", "红椒", "螺丝椒", "杭椒", "尖椒", "青尖椒", "线椒", "小米辣", "小米椒", "朝天椒", "美人椒", "红尖椒", "二荆条", "干辣椒"],
  鱼: FLEXIBLE_GROUPS[29],
  虾: FLEXIBLE_GROUPS[30].filter((t) => t !== "北极甜虾"),
  蘑菇: FLEXIBLE_GROUPS[33],
  菌菇: FLEXIBLE_GROUPS[33],
  酱油: FLEXIBLE_GROUPS[14],
  醋: FLEXIBLE_GROUPS[16].filter((t) => t !== "醋"),
  糖: FLEXIBLE_GROUPS[18].filter((t) => t !== "糖"),
};

const FAMILY_BY_GROUP_INDEX: Array<[number, string]> = [
  [0, "beef"], [1, "beef"], [2, "beef"],
  [3, "pork"], [4, "pork"], [5, "pork"],
  [6, "chicken"], [7, "chicken"], [8, "chicken"], [9, "chicken"],
  [10, "lamb"], [11, "lamb"],
  [12, "duck"],
  [13, "cookingOil"],
  [23, "tomato"],
  [29, "fish"],
  [30, "shrimp"],
  [31, "tofu"],
  [33, "mushroom"],
  [34, "milk"],
  [35, "yogurt"],
  [36, "egg"],
  [37, "cheese"],
  [40, "noodle"],
];

const NON_BEEF_WORDS = ["牛油果", "牛奶", "牛蒡", "蜗牛", "牛角椒", "牛角包", "牛轧糖", "牛心菜", "牛油", "蜗"];
const NON_FINFISH_WORDS = ["鱿鱼", "章鱼", "墨鱼", "鲍鱼", "八爪鱼", "鱼露", "鱼豆腐", "鱼丸", "木鱼花", "鱼腥草", "鳄鱼"];
const NON_RAW_OIL_VEGGIES = ["油菜", "小油菜", "油麦菜", "油豆腐", "油豆皮", "油面筋", "奶油生菜", "黄油生菜", "奶油白菜", "奶油草莓", "牛油果"];
const COOKING_OIL_TOKENS = [
  "食用油", "花生油", "菜籽油", "玉米油", "大豆油", "葵花籽油", "橄榄油",
  "调和油", "牛油果油", "稻米油", "山茶油", "茶籽油", "核桃油", "亚麻籽油",
  "芥花油", "色拉油", "植物油", "炒制用油", "腌制用油", "底油", "炒菜油",
];
const DRY_NOODLE_TOKENS = [
  "肠粉", "粉丝", "粉条", "宽粉", "红薯粉条", "土豆粉", "米粉", "桂林米粉",
  "米线", "河粉", "凉粉", "酸辣粉", "螺蛳粉", "通心粉", "魔芋丝",
];
const DRY_SPICE_FACE_TOKENS = ["辣椒面", "孜然面", "胡椒面", "花椒面", "五香面", "干碟"];
const PROTECTED_TERMS = new Set(FLEXIBLE_GROUPS.flat());

const ALWAYS_AVAILABLE_BASIC_TERMS = new Set([
  "水", "清水", "热水", "温水", "冷水", "凉水", "冰水", "开水", "沸水", "滚水",
  "白水", "白开水", "凉白开", "温开水", "热开水", "冷开水", "凉开水",
  "温热水", "温热开水", "滚开水", "滚烫开水", "滚烫热水", "烫水",
  "常温水", "室温水", "自来水", "饮用水", "纯净水", "纯水", "净水", "直饮水", "过滤水", "食用水",
  "热清水", "温清水", "冷清水", "凉清水", "冰凉水", "冰镇水",
  "煮面水", "煮面的水", "底水", "水量", "加水量",
  "冰", "冰块", "碎冰", "食用冰", "食用冰块", "冰水混合物",
  "water", "hotwater", "warmwater", "coldwater", "coolwater", "boilingwater", "boiledwater",
  "icewater", "icedwater", "tapwater", "drinkingwater", "filteredwater", "purifiedwater",
  "plainwater", "roomtemperaturewater", "lukewarmwater",
  "ice", "icecube", "icecubes", "crushedice",
]);

const ALWAYS_AVAILABLE_LEADING_MODIFIERS = [
  "刚烧开的", "刚烧开", "烧开的", "烧开", "煮沸的", "煮沸", "沸腾的", "沸腾",
  "滚烫的", "滚烫", "微温的", "微温", "温热的", "温热", "常温的", "常温",
  "室温的", "室温", "凉透的", "晾凉的", "放凉的", "干净的", "干净",
  "适量", "足量", "少量", "少许", "大量", "多量", "一点点", "一点", "加",
];

const ALWAYS_AVAILABLE_TRAILING_MODIFIERS = ["适量", "少许", "若干", "足量"];

const PLAIN_WATER_SUFFIX_TARGETS = [
  "白开水", "凉白开", "温开水", "热开水", "冷开水", "凉开水",
  "纯净水", "饮用水", "自来水", "清水", "热水", "温水", "冷水",
  "凉水", "冰水", "开水", "沸水", "滚水", "水",
];

export function stripParentheticals(input: string): string {
  if (!/[()（）【】[\]]/.test(input)) return input;
  let out = "";
  let parenDepth = 0;
  let bracketDepth = 0;
  for (const ch of input) {
    if (ch === "(" || ch === "（") parenDepth += 1;
    else if ((ch === ")" || ch === "）") && parenDepth > 0) parenDepth -= 1;
    else if (ch === "【" || ch === "[") bracketDepth += 1;
    else if ((ch === "】" || ch === "]") && bracketDepth > 0) bracketDepth -= 1;
    else if (parenDepth === 0 && bracketDepth === 0) out += ch;
  }
  return out;
}

export function normalizeLiteral(raw: string): string {
  return raw.trim().toLowerCase().replace(/\s+/g, "");
}

export function normalizeStripped(raw: string): string {
  return normalizeLiteral(stripParentheticals(raw));
}

export function expandAlternatives(raw: string): string[] {
  const cleaned = stripParentheticals(raw).trim();
  const parts = cleaned
    .replace(/或者/g, "或")
    .split(/[或/|]/)
    .map((p) => p.trim())
    .filter(Boolean);
  return parts.length > 0 ? parts : [cleaned];
}

function isSingleAlwaysAvailableBasic(stripped: string): boolean {
  let s = stripped;
  if (!s) return false;
  if (ALWAYS_AVAILABLE_BASIC_TERMS.has(s)) return true;

  let trimmedTail = true;
  while (trimmedTail) {
    trimmedTail = false;
    for (const suffix of ALWAYS_AVAILABLE_TRAILING_MODIFIERS) {
      if (s.endsWith(suffix) && s.length > suffix.length) {
        s = s.slice(0, -suffix.length);
        trimmedTail = true;
        break;
      }
    }
  }
  if (ALWAYS_AVAILABLE_BASIC_TERMS.has(s)) return true;

  s = s.replace(
    /^(?:约|大约|大概)?[0-9]+(?:\.[0-9]+)?(?:[-—–~～至到][0-9]+(?:\.[0-9]+)?)?(?:℃|°c|度)(?:左右)?(?:的)?/i,
    "",
  );
  if (ALWAYS_AVAILABLE_BASIC_TERMS.has(s)) return true;

  let trimmedHead = true;
  while (trimmedHead) {
    trimmedHead = false;
    for (const prefix of ALWAYS_AVAILABLE_LEADING_MODIFIERS) {
      if (s.startsWith(prefix) && s.length > prefix.length) {
        s = s.slice(prefix.length);
        trimmedHead = true;
        break;
      }
    }
  }
  if (ALWAYS_AVAILABLE_BASIC_TERMS.has(s)) return true;

  if (s.startsWith("的") && s.length > 1 && ALWAYS_AVAILABLE_BASIC_TERMS.has(s.slice(1))) {
    return true;
  }
  if (s.endsWith("用水") && s.length >= 3) return true;
  if (
    s.startsWith("没过") &&
    PLAIN_WATER_SUFFIX_TARGETS.some((t) => s.endsWith(`的${t}`) || s.endsWith(t))
  ) {
    return true;
  }
  return false;
}

export function isAlwaysAvailableBasic(rawName: string): boolean {
  const alts = expandAlternatives(rawName)
    .map((a) => normalizeStripped(a))
    .filter(Boolean);
  return alts.length > 0 && alts.every((a) => isSingleAlwaysAvailableBasic(a));
}

export function hasAlwaysAvailableFallback(rawName: string): boolean {
  const alts = expandAlternatives(rawName)
    .map((a) => normalizeStripped(a))
    .filter(Boolean);
  return alts.length > 0 && alts.some((a) => isSingleAlwaysAvailableBasic(a));
}

export function detectCulinaryForm(stripped: string): CulinaryForm {
  if (!stripped) return "wholeRaw";
  if (stripped === "油" || COOKING_OIL_TOKENS.some((t) => stripped === t || stripped.endsWith(t))) {
    return "cookingOil";
  }
  if (DRY_SPICE_FACE_TOKENS.some((t) => stripped.includes(t))) return "drySpiceOrPowder";
  if (DRY_NOODLE_TOKENS.some((t) => stripped.includes(t))) return "stapleOrBaked";

  const sauceSuffixes = [
    "酱", "汁", "膏", "露", "醋", "沙司", "底料", "汤底", "卤料", "蘸料", "腌料", "调料", "料汁",
    "高汤", "浓汤宝", "糖浆", "酱油", "生抽", "老抽", "豉油", "蚝油", "香油", "芝麻油",
    "辣椒油", "红油", "辣油", "花椒油", "藤椒油", "葱油", "虾油", "牛油", "黄油", "猪油", "奶油",
    "料酒", "花雕酒", "黄酒", "味淋", "米酒",
  ];
  if (
    ["醋", "老干妈", "剁椒", "腐乳", "味极鲜", "一品鲜", "油泼辣子", "蜂蜜", "豆瓣", "郫县豆瓣"].includes(stripped) ||
    stripped.includes("咖喱") ||
    stripped.includes("老干妈") ||
    stripped.includes("浓汤宝") ||
    sauceSuffixes.some((s) => stripped.endsWith(s))
  ) {
    if (!NON_RAW_OIL_VEGGIES.some((v) => stripped === v || stripped.endsWith(v))) {
      return "sauceOrCondiment";
    }
  }

  const dryPowderSuffixes = [
    "淀粉", "生粉", "太白粉", "鸡精", "鸡粉", "味精", "奶粉", "藕粉", "泡打粉",
    "酵母粉", "面粉", "糯米粉", "粘米粉", "玉米面", "松茸鲜", "小苏打", "食用碱",
    "胡椒", "胡椒粉", "胡椒碎", "胡椒粒", "黑椒碎", "孜然", "孜然粉", "孜然粒",
    "花椒", "花椒粉", "辣椒粉", "蒜粉", "姜粉", "洋葱粉", "五香粉", "十三香", "糖醇",
  ];
  if (
    stripped === "盐" ||
    stripped === "糖" ||
    stripped.endsWith("盐") ||
    stripped.endsWith("糖") ||
    (stripped.endsWith("粉") && !stripped.endsWith("凉粉") && !stripped.endsWith("宽粉")) ||
    dryPowderSuffixes.some((s) => stripped === s || stripped.endsWith(s))
  ) {
    return "drySpiceOrPowder";
  }

  const stapleTokens = [
    "吐司", "面包", "贝果", "可颂", "法棍", "馒头", "包子", "花卷", "烧麦",
    "饺子", "水饺", "煎饺", "蒸饺", "馄饨", "云吞", "抄手", "汤圆", "元宵",
    "蛋挞", "蛋卷", "蛋糕", "饼干", "华夫", "松饼", "手抓饼", "馅饼", "葱油饼", "煎饼", "烙饼", "披萨",
    "拉条子", "拌面", "挂面", "拉面", "荞麦面", "全麦面", "乌冬面", "意面", "意大利面",
    "方便面", "泡面", "面条", "宽面", "细面", "刀削面", "烩面", "扯面", "碱水面",
    "手擀面", "竹升面", "阳春面", "鸡蛋面", "龙须面", "魔芋面", "冷面", "年糕",
  ];
  if (stapleTokens.some((t) => stripped.includes(t)) || stripped.endsWith("饼")) {
    return "stapleOrBaked";
  }

  const processedTokens = [
    "火腿", "培根", "午餐肉", "肉松", "肉干", "肉脯", "肉枣", "罐头",
    "鱼豆腐", "鱼饼", "蟹棒", "蟹柳", "虾滑", "虾皮", "虾米", "虾条", "蟹排",
    "烤肠", "香肠", "腊肠", "脆皮肠", "热狗肠", "牛肉肠", "鸡肉肠", "淀粉肠",
    "牛肉丸", "牛丸", "肉丸", "鱼丸", "虾丸", "贡丸", "鸡肉丸", "猪肉丸",
    "卤牛肉", "酱牛肉", "风干牛", "卤蛋", "皮蛋", "松花蛋", "咸鸭蛋", "咸蛋", "茶叶蛋",
    "腊肉", "咸肉", "鸡米花", "木鱼花", "牛轧糖",
  ];
  if (
    processedTokens.some((t) => stripped.includes(t)) ||
    stripped.endsWith("丸") ||
    stripped.endsWith("肉干") ||
    stripped.endsWith("肉脯") ||
    stripped.endsWith("肉松") ||
    stripped.endsWith("肠")
  ) {
    if (!["肥肠", "大肠", "鹅肠", "鸭肠"].some((t) => stripped.includes(t))) {
      return "processed";
    }
  }

  const mincedTokens = ["绞肉", "肉馅", "肉末", "肉糜", "肉泥", "肉臊", "肉沫", "牛馅", "猪馅", "鸡馅", "羊馅", "虾泥"];
  if (mincedTokens.some((t) => stripped.includes(t)) || stripped.endsWith("馅")) {
    return "minced";
  }

  const boneInTokens = [
    "排骨", "肋排", "小排", "仔排", "筒骨", "脊骨", "龙骨", "棒骨", "扇骨", "大骨",
    "猪蹄", "猪脚", "牛尾", "牛骨", "牛蝎子", "羊蝎子", "羊排",
    "鸡爪", "凤爪", "鸡架", "鸡脖", "鸡翅", "翅中", "翅根",
    "鸭脖", "鸭翅", "鸭掌", "鸭架", "鸭爪",
  ];
  if (boneInTokens.some((t) => stripped.includes(t))) return "boneIn";

  const stewTokens = ["牛腩", "牛腱", "牛肋条", "牛窝骨", "牛筋", "羊腩"];
  if (stewTokens.some((t) => stripped.includes(t))) return "stewCut";

  return "wholeRaw";
}

export function canonicalCore(raw: string): string {
  let value = normalizeStripped(raw);
  if (EXACT_ALIASES[value]) return EXACT_ALIASES[value];

  let changed = true;
  while (changed && !PROTECTED_TERMS.has(value)) {
    changed = false;
    for (const prefix of STRIPPABLE_PREFIXES) {
      if (value.startsWith(prefix) && value.length - prefix.length >= 2) {
        value = value.slice(prefix.length);
        changed = true;
        break;
      }
    }
  }
  if (EXACT_ALIASES[value]) return EXACT_ALIASES[value];

  if (!PROTECTED_TERMS.has(value)) {
    for (const suffix of CUT_SUFFIXES) {
      if (value.endsWith(suffix)) {
        const stem = value.slice(0, -suffix.length);
        if (suffix.startsWith("肉") && stem.length >= 1) {
          value = `${stem}肉`;
          break;
        }
        if (stem.length >= 2) {
          value = stem;
          break;
        }
      }
    }
  }
  return EXACT_ALIASES[value] ?? value;
}

function isEggTerm(stripped: string): boolean {
  return (
    stripped.endsWith("蛋") ||
    stripped.includes("鸡蛋") ||
    stripped.includes("鸭蛋") ||
    stripped.includes("鹅蛋") ||
    stripped.includes("鹌鹑蛋")
  );
}

function explicitMeatSpecies(
  stripped: string,
  isNonBeef: boolean,
  isNonFish: boolean,
  isEgg: boolean,
  isMushroom: boolean,
): string | null {
  if (isEgg || isMushroom || stripped.includes("鸡毛菜") || stripped.includes("菜心")) return null;
  if (stripped.includes("牛") && !isNonBeef) return "beef";
  if (stripped.includes("猪")) return "pork";
  if (stripped.includes("鸡")) return "chicken";
  if (stripped.includes("羊")) return "lamb";
  if (stripped.includes("鸭")) return "duck";
  if (stripped.includes("鹅")) return "goose";
  if (stripped.includes("鱼") && !isNonFish) return "fish";
  if (stripped.includes("虾")) return "shrimp";
  return null;
}

function isIncompatibleLexicalOrForm(
  queryStripped: string,
  queryForm: CulinaryForm,
  itemStripped: string,
  itemForm: CulinaryForm,
): boolean {
  if (queryStripped.includes("豆芽") !== itemStripped.includes("豆芽")) return true;
  const qNonBeef = NON_BEEF_WORDS.some((w) => queryStripped.includes(w));
  const iNonBeef = NON_BEEF_WORDS.some((w) => itemStripped.includes(w));
  if (
    (qNonBeef && itemStripped.includes("牛") && !iNonBeef) ||
    (iNonBeef && queryStripped.includes("牛") && !qNonBeef)
  ) {
    return true;
  }
  if (!(queryForm === "cookingOil" && itemForm === "cookingOil")) {
    if (queryStripped.includes("牛油果") !== itemStripped.includes("牛油果")) return true;
  }
  const qNonFish = NON_FINFISH_WORDS.some((w) => queryStripped.includes(w));
  const iNonFish = NON_FINFISH_WORDS.some((w) => itemStripped.includes(w));
  if (
    (qNonFish && itemStripped.includes("鱼") && !iNonFish) ||
    (iNonFish && queryStripped.includes("鱼") && !qNonFish)
  ) {
    return true;
  }
  const qIsEgg = isEggTerm(queryStripped);
  const iIsEgg = isEggTerm(itemStripped);
  if ((queryForm === "wholeRaw" || itemForm === "wholeRaw") && qIsEgg !== iIsEgg) return true;
  const qIsMush = /[菇菌蘑]/.test(queryStripped);
  const iIsMush = /[菇菌蘑]/.test(itemStripped);
  if (queryForm === "wholeRaw" && itemForm === "wholeRaw" && qIsMush !== iIsMush) return true;

  const isRawOrMeat = (f: CulinaryForm) =>
    f === "wholeRaw" || f === "stewCut" || f === "boneIn" || f === "minced" || f === "processed";
  if (isRawOrMeat(queryForm) && isRawOrMeat(itemForm)) {
    const qSp = explicitMeatSpecies(queryStripped, qNonBeef, qNonFish, qIsEgg, qIsMush);
    const iSp = explicitMeatSpecies(itemStripped, iNonBeef, iNonFish, iIsEgg, iIsMush);
    if (qSp && iSp && qSp !== iSp) return true;
  }

  if (queryForm === itemForm) return false;
  if (
    (queryForm === "wholeRaw" && (itemForm === "stewCut" || itemForm === "minced")) ||
    (itemForm === "wholeRaw" && (queryForm === "stewCut" || queryForm === "minced"))
  ) {
    return false;
  }
  return true;
}

function flexibleGroupMask(core: string, stripped: string, form: CulinaryForm): Set<number> {
  const mask = new Set<number>();
  const isNonBeef = NON_BEEF_WORDS.some((w) => stripped.includes(w));
  const isNonFish = NON_FINFISH_WORDS.some((w) => stripped.includes(w));
  const isExplicitOtherMeat =
    (stripped.includes("牛") && !isNonBeef) ||
    stripped.includes("鸡") ||
    stripped.includes("羊") ||
    stripped.includes("鸭") ||
    stripped.includes("鹅") ||
    (stripped.includes("鱼") && !isNonFish) ||
    stripped.includes("虾");
  const isPlantNotChicken = /[菇菌菜]/.test(stripped);

  for (let idx = 0; idx < FLEXIBLE_GROUPS.length; idx++) {
    if ((idx === 0 || idx === 1 || idx === 2) && isNonBeef) continue;
    if ((idx === 3 || idx === 4 || idx === 5) && isExplicitOtherMeat) continue;
    if ((idx === 6 || idx === 7 || idx === 8 || idx === 9) && (isPlantNotChicken || isEggTerm(stripped))) continue;
    if (idx === 21 && (stripped.includes("红尖椒") || stripped.includes("红线椒"))) continue;
    if (idx === 26 && (stripped.includes("小白菜") || stripped.includes("奶白菜"))) continue;
    if (idx === 31 && (stripped.includes("豆腐干") || stripped.includes("豆干"))) continue;
    if (idx === 40 && (stripped.includes("面包") || stripped.includes("吐司"))) continue;
    if (idx === 29 && isNonFish) continue;
    if (idx === 13 && form !== "cookingOil") continue;
    if (idx === 14 && (stripped.includes("老抽") || stripped.includes("红烧酱油"))) continue;
    if ([14, 15, 16, 17, 42, 43, 44, 50].includes(idx) && form !== "sauceOrCondiment") continue;
    if ([18, 19, 45].includes(idx) && form !== "drySpiceOrPowder") continue;
    if (idx === 38 && form !== "processed") continue;
    if ([39, 40, 41].includes(idx) && form !== "stapleOrBaked") continue;
    if ((idx === 2 || idx === 4) && form !== "minced") continue;
    if ([0, 3, 6, 7, 8, 10, 12].includes(idx) && form !== "wholeRaw") continue;
    if (idx === 1 && form !== "stewCut") continue;
    if ((idx === 5 || idx === 9) && form !== "boneIn") continue;
    if ([23, 29, 30, 34, 36].includes(idx) && form !== "wholeRaw") continue;

    if (
      FLEXIBLE_GROUPS[idx].some(
        (token) =>
          token === core ||
          token === stripped ||
          (token.length >= 2 && (core.includes(token) || stripped.includes(token))),
      )
    ) {
      mask.add(idx);
    }
  }
  return mask;
}

function inferFamily(mask: Set<number>): string | null {
  for (const [idx, fam] of FAMILY_BY_GROUP_INDEX) {
    if (mask.has(idx)) return fam;
  }
  return null;
}

function categoryTagFamily(rawTag: string): string | null {
  const tag = rawTag.trim().toLowerCase();
  if (!tag || tag === "other") return null;
  if (["beef", "beefgeneric", "beeftenderloin", "beefsteak", "beeffatroll", "beefbrisket", "beefshank", "beefmince"].includes(tag)) return "beef";
  if (["pork", "porkgeneric", "porktenderloin", "porkbelly", "porkcollar", "porkribs", "porkmince"].includes(tag)) return "pork";
  if (["chicken", "chickenbreast", "chickenthigh", "chickenwhole", "rtcchicken"].includes(tag)) return "chicken";
  if (["lamb", "mutton"].includes(tag)) return "lamb";
  if (tag === "duck") return "duck";
  if (["milk", "freshmilk", "wholemilk", "skimmilk"].includes(tag)) return "milk";
  if (["yogurt", "greekyogurt"].includes(tag)) return "yogurt";
  if (["cheeseslice", "cheese"].includes(tag)) return "cheese";
  if (tag === "egg") return "egg";
  if (["salmon", "basafish", "codfish", "fishgeneric", "fish"].includes(tag)) return "fish";
  if (["shrimp", "prawn"].includes(tag)) return "shrimp";
  if (["cookingoil", "oliveoil"].includes(tag)) return "cookingOil";
  if (["tomato", "cherrytomato"].includes(tag)) return "tomato";
  if (["softtofu", "firmtofu", "qianyietofu", "tofu"].includes(tag)) return "tofu";
  if (["buttonmushroom", "mushroom", "driedmushroom"].includes(tag)) return "mushroom";
  if (["drynoodle", "sobanoodle", "pasta", "latiaozi", "konjacnoodle", "noodle"].includes(tag)) return "noodle";
  return null;
}

interface CompiledAlias {
  leftRaw: string;
  leftStripped: string;
  leftCore: string;
  rightRaw: string;
  rightStripped: string;
  rightCore: string;
}

function compileAliases(rules: IngredientAliasRule[]): CompiledAlias[] {
  return rules.map((r) => ({
    leftRaw: normalizeLiteral(r.recipeTerm),
    leftStripped: normalizeStripped(r.recipeTerm),
    leftCore: canonicalCore(r.recipeTerm),
    rightRaw: normalizeLiteral(r.inventoryTerm),
    rightStripped: normalizeStripped(r.inventoryTerm),
    rightCore: canonicalCore(r.inventoryTerm),
  }));
}

function aliasSideMatches(
  raw: string,
  stripped: string,
  core: string,
  tRaw: string,
  tStripped: string,
  tCore: string,
): boolean {
  if (raw === tRaw) return true;
  if (stripped && tStripped && stripped === tStripped) return true;
  if (core && tCore && core === tCore) return true;
  return false;
}

export interface PreparedInventoryItem {
  item: InventoryItem;
  rawNormalized: string;
  strippedNormalized: string;
  core: string;
  form: CulinaryForm;
  groupMask: Set<number>;
  family: string | null;
  tagFamily: string | null;
}

export interface PreparedInventory {
  entries: PreparedInventoryItem[];
  aliases: CompiledAlias[];
}

interface PreparedQueryAlt {
  raw: string;
  stripped: string;
  core: string;
  form: CulinaryForm;
  mask: Set<number>;
  family: string | null;
  directChildren: string[] | null;
}

export function prepareInventory(
  items: InventoryItem[],
  aliases: IngredientAliasRule[] = [],
  referenceMs: number = Date.now(),
): PreparedInventory {
  const entries: PreparedInventoryItem[] = [];
  for (const item of items) {
    if (!isItemAvailableForCooking(item, referenceMs)) continue;
    const raw = normalizeLiteral(item.name);
    const stripped = normalizeStripped(item.name);
    const core = canonicalCore(item.name);
    if (!core) continue;
    const form = detectCulinaryForm(stripped);
    const mask = flexibleGroupMask(core, stripped, form);
    entries.push({
      item,
      rawNormalized: raw,
      strippedNormalized: stripped,
      core,
      form,
      groupMask: mask,
      family: inferFamily(mask),
      tagFamily: categoryTagFamily(item.categoryTag),
    });
  }
  return { entries, aliases: compileAliases(aliases) };
}

function prepareQueryAlts(ingredientName: string): { alts: PreparedQueryAlt[]; hasMultiple: boolean } {
  const alternatives = expandAlternatives(ingredientName);
  const alts: PreparedQueryAlt[] = [];
  for (const alt of alternatives) {
    const raw = normalizeLiteral(alt);
    const stripped = normalizeStripped(alt);
    if (!stripped || isSingleAlwaysAvailableBasic(stripped)) continue;
    const core = canonicalCore(alt);
    if (!core) continue;
    const form = detectCulinaryForm(stripped);
    const mask = flexibleGroupMask(core, stripped, form);
    alts.push({
      raw,
      stripped,
      core,
      form,
      mask,
      family: inferFamily(mask),
      directChildren: GENERIC_PARENT_FAMILIES[core] ?? GENERIC_PARENT_FAMILIES[stripped] ?? null,
    });
  }
  return { alts, hasMultiple: alternatives.length > 1 };
}

function masksIntersect(a: Set<number>, b: Set<number>): boolean {
  for (const x of a) if (b.has(x)) return true;
  return false;
}

function scoreEntry(
  entry: PreparedInventoryItem,
  alts: PreparedQueryAlt[],
  hasMultipleAlts: boolean,
  aliases: CompiledAlias[],
): { tier: number; matchKind: InventoryMatchKind; isFlexible: boolean } | null {
  let best: { tier: number; matchKind: InventoryMatchKind; isFlexible: boolean } | null = null;
  const consider = (tier: number, matchKind: InventoryMatchKind, isFlexible: boolean) => {
    if (!best || tier < best.tier) best = { tier, matchKind, isFlexible };
  };

  for (const alt of alts) {
    if (
      aliases.some(
        (rule) =>
          (aliasSideMatches(alt.raw, alt.stripped, alt.core, rule.leftRaw, rule.leftStripped, rule.leftCore) &&
            aliasSideMatches(entry.rawNormalized, entry.strippedNormalized, entry.core, rule.rightRaw, rule.rightStripped, rule.rightCore)) ||
          (aliasSideMatches(alt.raw, alt.stripped, alt.core, rule.rightRaw, rule.rightStripped, rule.rightCore) &&
            aliasSideMatches(entry.rawNormalized, entry.strippedNormalized, entry.core, rule.leftRaw, rule.leftStripped, rule.leftCore)),
      )
    ) {
      return { tier: 0, matchKind: "exact", isFlexible: false };
    }

    if (entry.rawNormalized === alt.raw || entry.strippedNormalized === alt.stripped) {
      return { tier: 0, matchKind: "exact", isFlexible: false };
    }
    if (entry.core === alt.core && entry.form === alt.form) {
      const needsLabel =
        entry.rawNormalized !== alt.raw &&
        EXACT_ALIASES[alt.raw] !== entry.core &&
        EXACT_ALIASES[entry.rawNormalized] !== alt.core &&
        EXACT_ALIASES[alt.stripped] !== entry.core &&
        EXACT_ALIASES[entry.strippedNormalized] !== alt.core &&
        hasMultipleAlts;
      return { tier: 0, matchKind: needsLabel ? "substitute" : "exact", isFlexible: needsLabel };
    }

    if (isIncompatibleLexicalOrForm(alt.stripped, alt.form, entry.strippedNormalized, entry.form)) {
      continue;
    }

    if (entry.form === alt.form && alt.directChildren) {
      const hitChild = alt.directChildren.some(
        (token) =>
          entry.core === token ||
          entry.strippedNormalized === token ||
          (token.length >= 2 && (entry.core.includes(token) || entry.strippedNormalized.includes(token))),
      );
      if (hitChild) {
        consider(1, "subtype", true);
        continue;
      }
    }

    if (entry.form === alt.form) {
      const minLen = Math.min(entry.core.length, alt.core.length);
      if (minLen >= 2 && (entry.core.includes(alt.core) || alt.core.includes(entry.core))) {
        consider(2, "substitute", true);
        continue;
      }
    }

    if (entry.form === alt.form && masksIntersect(alt.mask, entry.groupMask)) {
      consider(3, "substitute", true);
      continue;
    }

    if (alt.family && entry.family && alt.family === entry.family) {
      if (
        (alt.form === "wholeRaw" && entry.form === "stewCut") ||
        (alt.form === "stewCut" && entry.form === "wholeRaw")
      ) {
        consider(4, "substitute", true);
        continue;
      }
      if (
        (alt.form === "wholeRaw" && entry.form === "minced") ||
        (alt.form === "minced" && entry.form === "wholeRaw")
      ) {
        consider(5, "substitute", true);
        continue;
      }
    }

    if (entry.form === alt.form && alt.family && entry.tagFamily && alt.family === entry.tagFamily) {
      consider(6, "substitute", true);
    }
  }
  return best;
}

export function bestMatch(
  ingredientName: string,
  prepared: PreparedInventory,
  referenceMs: number = Date.now(),
): InventoryMatchHit | null {
  if (prepared.entries.length === 0) return null;
  const { alts, hasMultiple } = prepareQueryAlts(ingredientName);
  if (alts.length === 0) return null;

  let best: {
    item: InventoryItem;
    tier: number;
    matchKind: InventoryMatchKind;
    isFlexible: boolean;
  } | null = null;

  for (const entry of prepared.entries) {
    const scored = scoreEntry(entry, alts, hasMultiple, prepared.aliases);
    if (!scored) continue;
    if (!best) {
      best = { item: entry.item, ...scored };
    } else {
      const uA = urgencyRank(urgencyForExpiry(entry.item.expiryAtMs, referenceMs));
      const uB = urgencyRank(urgencyForExpiry(best.item.expiryAtMs, referenceMs));
      const expA = entry.item.expiryAtMs ?? Number.MAX_SAFE_INTEGER;
      const expB = best.item.expiryAtMs ?? Number.MAX_SAFE_INTEGER;
      const better =
        scored.tier !== best.tier
          ? scored.tier < best.tier
          : uA !== uB
            ? uA < uB
            : expA < expB;
      if (better) best = { item: entry.item, ...scored };
    }
  }
  return best ? { item: best.item, isFlexible: best.isFlexible, matchKind: best.matchKind } : null;
}

export function allMatchingItems(
  queryNames: string[],
  prepared: PreparedInventory,
  referenceMs: number = Date.now(),
): InventoryMatchGroup {
  if (prepared.entries.length === 0 || queryNames.length === 0) {
    return { items: [], matchKind: "exact", tier: Number.MAX_SAFE_INTEGER, isFlexible: false };
  }

  const querySets: Array<{ alts: PreparedQueryAlt[]; hasMultiple: boolean }> = [];
  let isGenericParentQuery = false;
  for (const q of queryNames) {
    const parsed = prepareQueryAlts(q);
    if (parsed.alts.length > 0) {
      if (parsed.alts.some((a) => a.directChildren !== null)) isGenericParentQuery = true;
      querySets.push(parsed);
    }
  }
  if (querySets.length === 0) {
    return { items: [], matchKind: "exact", tier: Number.MAX_SAFE_INTEGER, isFlexible: false };
  }

  const scoredEntries: Array<{ entry: PreparedInventoryItem; tier: number; kind: InventoryMatchKind }> = [];
  let minTier = Number.MAX_SAFE_INTEGER;

  for (const entry of prepared.entries) {
    let bestForEntry: { tier: number; kind: InventoryMatchKind } | null = null;
    for (const q of querySets) {
      const res = scoreEntry(entry, q.alts, q.hasMultiple, prepared.aliases);
      if (res && (!bestForEntry || res.tier < bestForEntry.tier)) {
        bestForEntry = { tier: res.tier, kind: res.matchKind };
      }
    }
    if (bestForEntry) {
      if (bestForEntry.tier < minTier) minTier = bestForEntry.tier;
      scoredEntries.push({ entry, tier: bestForEntry.tier, kind: bestForEntry.kind });
    }
  }

  if (scoredEntries.length === 0) {
    return { items: [], matchKind: "exact", tier: Number.MAX_SAFE_INTEGER, isFlexible: false };
  }

  scoredEntries.sort((a, b) => {
    if (a.tier !== b.tier) return a.tier - b.tier;
    const uA = urgencyRank(urgencyForExpiry(a.entry.item.expiryAtMs, referenceMs));
    const uB = urgencyRank(urgencyForExpiry(b.entry.item.expiryAtMs, referenceMs));
    if (uA !== uB) return uA - uB;
    return (a.entry.item.expiryAtMs ?? Number.MAX_SAFE_INTEGER) - (b.entry.item.expiryAtMs ?? Number.MAX_SAFE_INTEGER);
  });

  if (minTier <= 1) {
    const maxIncludedTier = isGenericParentQuery ? 1 : minTier;
    const kept = scoredEntries.filter((e) => e.tier <= maxIncludedTier);
    const hasSubtype = kept.some((e) => e.kind === "subtype");
    const hasExact = kept.some((e) => e.kind === "exact");
    const matchKind: InventoryMatchKind = hasSubtype ? "subtype" : hasExact ? "exact" : kept[0].kind;
    return {
      items: kept.map((e) => e.entry.item),
      matchKind,
      tier: minTier,
      isFlexible: matchKind !== "exact",
    };
  }

  const anchor = scoredEntries[0];
  const anchorCore = anchor.entry.core;
  const collected: InventoryItem[] = [];
  const seen = new Set<string>();
  for (const row of scoredEntries) {
    if (row.entry.core === anchorCore && !seen.has(row.entry.item.id)) {
      seen.add(row.entry.item.id);
      collected.push(row.entry.item);
    }
  }
  return {
    items: collected.length > 0 ? collected : [anchor.entry.item],
    matchKind: "substitute",
    tier: anchor.tier,
    isFlexible: true,
  };
}

export function evaluateRecipe(
  recipe: RecipeRecord,
  prepared: PreparedInventory,
  missingCookwareCodes: string[] = [],
  referenceMs: number = Date.now(),
): RecipeMatchResult {
  const candidateMains = recipe.ingredients.filter(
    (ing) => !ing.isPantrySeasoning && !ing.isOptional && !isAlwaysAvailableBasic(ing.name),
  );
  let countedMainsCount = 0;
  const matchedNames: string[] = [];
  const expiringMatchedSet = new Set<string>();
  const missingNames: string[] = [];
  let weightedMatched = 0;
  let urgencyBoost = 0;

  for (const ing of candidateMains) {
    const hit = bestMatch(ing.name, prepared, referenceMs);
    if (hit) {
      countedMainsCount += 1;
      matchedNames.push(ing.name);
      weightedMatched += hit.matchKind === "exact" ? 1.0 : hit.matchKind === "subtype" ? 0.98 : 0.85;
      const u = urgencyForExpiry(hit.item.expiryAtMs, referenceMs);
      if (u === "urgent") {
        expiringMatchedSet.add(hit.item.name);
        urgencyBoost += 0.6;
      } else if (u === "soon") {
        expiringMatchedSet.add(hit.item.name);
        urgencyBoost += 0.35;
      }
    } else if (hasAlwaysAvailableFallback(ing.name)) {
      continue;
    } else {
      countedMainsCount += 1;
      missingNames.push(ing.name);
    }
  }

  const ratio = countedMainsCount === 0 ? 1.0 : matchedNames.length / countedMainsCount;
  const weightedRatio = countedMainsCount === 0 ? 1.0 : weightedMatched / countedMainsCount;
  const score = 0.7 * weightedRatio + 0.3 * Math.min(1.0, urgencyBoost);
  const expiringMatchedNames = Array.from(expiringMatchedSet);

  let reasonText: string;
  if (recipe.matchReason) {
    reasonText = recipe.matchReason;
  } else if (expiringMatchedNames.length > 0) {
    reasonText = `优先消耗临期 ${expiringMatchedNames.slice(0, 2).join("、")}，主料匹配 ${Math.round(ratio * 100)}%`;
  } else if (matchedNames.length > 0) {
    reasonText = `主料命中 ${matchedNames.length}/${countedMainsCount} 项，耗时 ${recipe.prepMinutes} 分钟`;
  } else {
    reasonText = `耗时 ${recipe.prepMinutes} 分钟`;
  }

  return {
    recipe,
    score,
    mainMatchRatio: ratio,
    matchedNames,
    expiringMatchedNames,
    missingNames,
    missingCookwareCodes,
    reasonText,
  };
}

export function ingredientMatchState(
  ingredient: RecipeIngredient,
  prepared: PreparedInventory,
  referenceMs: number = Date.now(),
): IngredientStockMatchState {
  if (isAlwaysAvailableBasic(ingredient.name)) {
    return { kind: "alwaysAvailable", label: "免计库存" };
  }
  const hit = bestMatch(ingredient.name, prepared, referenceMs);
  if (!hit) {
    return hasAlwaysAvailableFallback(ingredient.name)
      ? { kind: "alwaysAvailable", label: "免计库存" }
      : { kind: "missing", label: "待补买" };
  }
  const item = hit.item;
  const daysLeft = daysRemaining(item.expiryAtMs, referenceMs);
  if (hit.matchKind === "substitute") {
    const label =
      daysLeft !== null && daysLeft <= 3
        ? `可用 ${item.name}·剩${Math.max(0, daysLeft)}天`
        : `可用 ${item.name}`;
    return { kind: "substitute", itemName: item.name, daysLeft, label };
  }
  if (item.measureModeRaw === "fuzzyLevel" && item.fuzzyLevelRaw === "low") {
    return { kind: "lowStock", itemName: item.name, label: "余量见底" };
  }
  if (item.measureModeRaw === "percentage" && item.remainingPercent <= 20) {
    return { kind: "lowStock", itemName: item.name, label: "余量见底" };
  }
  if (hit.matchKind === "subtype") {
    const label =
      daysLeft !== null && daysLeft <= 3
        ? daysLeft <= 0
          ? `有 ${item.name}·今日到期`
          : `有 ${item.name}·剩${daysLeft}天`
        : `有 ${item.name}`;
    return { kind: "subtypeMatch", itemName: item.name, daysLeft, label };
  }
  if (daysLeft !== null && daysLeft <= 3) {
    return {
      kind: "expiringSoon",
      itemName: item.name,
      daysLeft,
      label: daysLeft <= 0 ? "今日到期" : `剩 ${daysLeft} 天`,
    };
  }
  return { kind: "abundant", itemName: item.name, label: "在库充足" };
}

export function matchesSearchQuery(
  query: string,
  itemName: string,
  categoryTag = "other",
  aliases: IngredientAliasRule[] = [],
): boolean {
  const qNorm = normalizeLiteral(query);
  if (!qNorm) return true;
  const iRaw = normalizeLiteral(itemName);
  if (iRaw.includes(qNorm)) return true;

  const { alts, hasMultiple } = prepareQueryAlts(query);
  if (alts.length === 0) return false;
  const iStripped = normalizeStripped(itemName);
  const iCore = canonicalCore(itemName);
  if (!iCore) return false;
  const iForm = detectCulinaryForm(iStripped);
  const iMask = flexibleGroupMask(iCore, iStripped, iForm);

  const dummyEntry: PreparedInventoryItem = {
    item: {
      id: "dummy",
      name: itemName,
      brand: null,
      itemKindRaw: "fresh",
      foodGroupRaw: "other",
      categoryTag,
      zoneId: null,
      measureModeRaw: "exact",
      quantity: 1,
      unitRaw: "g",
      fuzzyLevelRaw: "full",
      remainingPercent: 100,
      isOpened: false,
      openedAtMs: null,
      addedAtMs: 0,
      suggestedExpiryAtMs: null,
      expiryAtMs: null,
      expirySourceRaw: "manual",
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
      updatedAtMs: 0,
    },
    rawNormalized: iRaw,
    strippedNormalized: iStripped,
    core: iCore,
    form: iForm,
    groupMask: iMask,
    family: inferFamily(iMask),
    tagFamily: categoryTagFamily(categoryTag),
  };

  return scoreEntry(dummyEntry, alts, hasMultiple, compileAliases(aliases)) !== null;
}

export function convertAmountIfCompatible(
  amount: number,
  source: MeasurementUnit,
  target: MeasurementUnit,
): number | null {
  if (source === target) return amount;
  if (source === "g" && target === "kg") return amount / 1000;
  if (source === "kg" && target === "g") return amount * 1000;
  if (source === "ml" && target === "l") return amount / 1000;
  if (source === "l" && target === "ml") return amount * 1000;
  return null;
}

export function convertFlexibleAmount(
  amount: number,
  rawUnit: string,
  target: MeasurementUnit,
): number | null {
  const u = rawUnit.trim().toLowerCase();
  if (amount <= 0 || !u || u === "适量") return null;
  if (["g", "克", "gram", "grams"].includes(u)) return convertAmountIfCompatible(amount, "g", target);
  if (["kg", "千克", "公斤", "kilogram"].includes(u)) return convertAmountIfCompatible(amount, "kg", target);
  if (u === "斤") return convertAmountIfCompatible(amount * 500, "g", target);
  if (u === "两") return convertAmountIfCompatible(amount * 50, "g", target);
  if (["ml", "毫升", "milliliter"].includes(u)) return convertAmountIfCompatible(amount, "ml", target);
  if (["l", "升", "liter"].includes(u)) return convertAmountIfCompatible(amount, "l", target);
  if (["个", "枚", "只", "颗", "piece"].includes(u)) return target === "piece" ? amount : null;
  if (["袋", "包", "pack"].includes(u)) return target === "pack" ? amount : null;
  if (["瓶", "bottle"].includes(u)) return target === "bottle" ? amount : null;
  if (["份", "serving"].includes(u)) return target === "serving" ? amount : null;
  return null;
}

export function buildDeductionCandidates(
  recipe: RecipeRecord,
  servings: number,
  inventory: InventoryItem[],
  aliases: IngredientAliasRule[] = [],
  skipSubstitutes = false,
): DeductionCandidate[] {
  const prepared = prepareInventory(inventory, aliases);
  const scale = Math.max(0.25, servings) / Math.max(1, recipe.baseServings);

  const remainingByItemId = new Map<string, number>();
  for (const e of prepared.entries) {
    if (e.item.measureModeRaw === "exact") {
      remainingByItemId.set(e.item.id, Math.max(0, e.item.quantity));
    }
  }

  const indexByItemId = new Map<string, number>();
  const results: DeductionCandidate[] = [];

  for (const ing of recipe.ingredients) {
    if (isAlwaysAvailableBasic(ing.name)) continue;
    const group = allMatchingItems([ing.name], prepared);
    if (group.items.length === 0) continue;

    const isFlexible = group.isFlexible;
    const isSubstitute = group.matchKind === "substitute";
    if (skipSubstitutes && isSubstitute) continue;

    const scaledAmount = Math.max(0, ing.amount * scale);
    const amountText = formatIngredientAmount(ing, scale);

    const compatibleExact = group.items.filter(
      (item) =>
        item.measureModeRaw === "exact" &&
        convertFlexibleAmount(scaledAmount, ing.unit, item.unitRaw) !== null,
    );

    if (compatibleExact.length > 0 && scaledAmount > 0.001) {
      let remainingRecipeAmount = scaledAmount;
      for (const item of compatibleExact) {
        if (remainingRecipeAmount <= 0.001) break;
        const avail = remainingByItemId.get(item.id) ?? 0;
        if (avail <= 0.001) continue;
        const neededInUnit = convertFlexibleAmount(remainingRecipeAmount, ing.unit, item.unitRaw);
        if (!neededInUnit || neededInUnit <= 0) continue;

        const roundedNeed = Math.round(neededInUnit * 10) / 10;
        const take = Math.min(avail, Math.max(0, roundedNeed));
        if (take <= 0.001) continue;

        remainingByItemId.set(item.id, Math.max(0, Math.round((avail - take) * 10) / 10));
        const fraction = Math.min(1.0, take / neededInUnit);
        remainingRecipeAmount = Math.max(0, remainingRecipeAmount * (1.0 - fraction));

        const existingIdx = indexByItemId.get(item.id);
        if (existingIdx !== undefined) {
          const merged = Math.min(
            results[existingIdx].currentQuantity,
            Math.round((results[existingIdx].suggestedDeduction + take) * 10) / 10,
          );
          results[existingIdx].suggestedDeduction = merged;
          if (!results[existingIdx].ingredientName.includes(ing.name)) {
            results[existingIdx].ingredientName += `、${ing.name}`;
          }
          if (amountText && results[existingIdx].recipeAmountText) {
            results[existingIdx].recipeAmountText += ` + ${amountText}`;
          }
          results[existingIdx].isSelected =
            results[existingIdx].isSelected || (!isSubstitute && merged > 0);
        } else {
          indexByItemId.set(item.id, results.length);
          results.push({
            itemId: item.id,
            itemName: item.name,
            ingredientName: ing.name,
            isFlexibleMatch: isFlexible,
            isSubstituteMatch: isSubstitute,
            isUnitMismatch: false,
            recipeAmountText: amountText,
            measureMode: "exact",
            currentQuantity: item.quantity,
            unit: item.unitRaw,
            suggestedDeduction: take,
            currentFuzzyLevel: item.fuzzyLevelRaw,
            targetFuzzyLevel: item.fuzzyLevelRaw,
            currentPercent: item.remainingPercent,
            targetPercent: item.remainingPercent,
            isSelected: !isSubstitute || !ing.isPantrySeasoning,
          });
        }
      }
      continue;
    }

    const anchor = group.items[0];
    if (indexByItemId.has(anchor.id)) continue;
    indexByItemId.set(anchor.id, results.length);

    if (anchor.measureModeRaw === "exact") {
      results.push({
        itemId: anchor.id,
        itemName: anchor.name,
        ingredientName: ing.name,
        isFlexibleMatch: isFlexible,
        isSubstituteMatch: isSubstitute,
        isUnitMismatch: true,
        recipeAmountText: amountText,
        measureMode: "exact",
        currentQuantity: anchor.quantity,
        unit: anchor.unitRaw,
        suggestedDeduction: 0,
        currentFuzzyLevel: anchor.fuzzyLevelRaw,
        targetFuzzyLevel: anchor.fuzzyLevelRaw,
        currentPercent: anchor.remainingPercent,
        targetPercent: anchor.remainingPercent,
        isSelected: false,
      });
    } else {
      const targetFuzzy: FuzzyRemainingLevel = ing.isPantrySeasoning
        ? anchor.fuzzyLevelRaw
        : FUZZY_META[anchor.fuzzyLevelRaw].steppedDown;
      const targetPercent = ing.isPantrySeasoning
        ? Math.max(0, anchor.remainingPercent - 5)
        : Math.max(0, anchor.remainingPercent - 20);
      results.push({
        itemId: anchor.id,
        itemName: anchor.name,
        ingredientName: ing.name,
        isFlexibleMatch: isFlexible,
        isSubstituteMatch: isSubstitute,
        isUnitMismatch: false,
        recipeAmountText: amountText,
        measureMode: anchor.measureModeRaw,
        currentQuantity: anchor.quantity,
        unit: anchor.unitRaw,
        suggestedDeduction: 0,
        currentFuzzyLevel: anchor.fuzzyLevelRaw,
        targetFuzzyLevel: targetFuzzy,
        currentPercent: anchor.remainingPercent,
        targetPercent,
        isSelected: !ing.isPantrySeasoning,
      });
    }
  }
  return results;
}

export function buildSilentDeductionPlan(
  recipe: RecipeRecord,
  servings: number,
  inventory: InventoryItem[],
  aliases: IngredientAliasRule[] = [],
): SilentDeductionPlan {
  const allCandidates = buildDeductionCandidates(recipe, servings, inventory, aliases, false);
  const exactAndSubtype = buildDeductionCandidates(recipe, servings, inventory, aliases, true);

  const autoCandidates: DeductionCandidate[] = [];
  const autoById = new Map<string, number>();
  for (const c of exactAndSubtype) {
    if (
      c.measureMode === "exact" &&
      !c.isUnitMismatch &&
      !c.isSubstituteMatch &&
      c.suggestedDeduction > 0.001
    ) {
      autoCandidates.push({ ...c, isSelected: true });
      autoById.set(c.itemId, c.suggestedDeduction);
    }
  }

  let skippedManualCount = 0;
  for (const c of allCandidates) {
    const autoAmt = autoById.get(c.itemId);
    if (autoAmt !== undefined) {
      if (c.suggestedDeduction > autoAmt + 0.001) skippedManualCount += 1;
    } else {
      skippedManualCount += 1;
    }
  }
  return { allCandidates, autoCandidates, skippedManualCount };
}
