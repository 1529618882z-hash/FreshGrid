import { formatRecipeAsSOP } from "../domain/localRecipeTextParser";
import {
  FoodCategoryGroup,
  InventoryItem,
  InventoryItemKind,
  makeId,
  MeasurementUnit,
  NutritionBasis,
  NutritionSnapshot,
  parseFlexibleUnit,
  RecipeIngredient,
  RecipeRecord,
  StorageZoneType,
} from "../domain/types";
import { apiClient } from "./apiClient";

export interface RecognizedItemDraft {
  id: string;
  name: string;
  brand: string | null;
  itemKind: InventoryItemKind;
  categoryTag: string;
  quantity: number;
  unit: MeasurementUnit;
  nutritionBasis: NutritionBasis;
  kcal: number;
  proteinG: number;
  carbsG: number;
  fatG: number;
  suggestedZoneType: StorageZoneType;
  suggestedShelfLifeDays: number | null;
  totalPrice: number | null;
  isSelected: boolean;
}

const SOP_PROMPT_RULES = `强制规则：
1. 像「小米辣4根，约12g」合并为一条食材：name="小米辣", amount=12, unit="g", note="4根"。
2. 像「熟米饭150—180g」取中间值 amount=165, unit="g", note="150-180g"。
3. 食材分组 group 必填：主料、配菜辅料、肉类腌料、酱汁料汁、炒制调料、炒制用油、煮面汤底、出锅点缀。
4. isPantrySeasoning 仅对油、盐、糖、生抽、老抽、蚝油、醋、料酒、鱼露、淀粉、小苏打、胡椒、孜然等基础调料设为 true。
5. 每条食材 estimatedKcal 必填（盐/水/小苏打填 0），每步 phase 必填。
6. requiredCookwareCodes 仅用：rice_cooker, steamer, wok, nonstick_pan, soup_pot, air_fryer, microwave, oven, induction, blender, health_pot, no_cook。
严格只输出 JSON 对象：
{"title":"菜名","summary":"亮点","baseServings":1,"prepMinutes":15,"flavorTags":["咸鲜"],"goalTags":["均衡"],"includesInstantFood":false,"requiredCookwareCodes":["wok"],"ingredients":[{"name":"食材","amount":150,"unit":"g","group":"主料","note":null,"isOptional":false,"isPantrySeasoning":false,"estimatedKcal":180}],"steps":[{"index":1,"phase":"炒制","instruction":"步骤","timerSeconds":120}],"qualityStandards":{"color":"","texture":"","taste":"","state":""},"perServingKcal":400,"perServingProteinG":30,"perServingCarbsG":35,"perServingFatG":14}`;

function rawToRecipeRecord(raw: Record<string, unknown>, source: RecipeRecord["sourceRaw"]): RecipeRecord {
  const now = Date.now();
  const rawIngs = Array.isArray(raw.ingredients) ? (raw.ingredients as Record<string, unknown>[]) : [];
  const rawSteps = Array.isArray(raw.steps) ? (raw.steps as Record<string, unknown>[]) : [];
  const qs = raw.qualityStandards as Record<string, unknown> | undefined;
  return {
    id: makeId(),
    title: String(raw.title ?? "AI 生成菜谱").trim() || "AI 生成菜谱",
    summary: String(raw.summary ?? "").trim(),
    sourceRaw: source,
    baseServings: Math.max(1, Number(raw.baseServings) || 1),
    prepMinutes: Math.max(3, Number(raw.prepMinutes) || 15),
    flavorTags: Array.isArray(raw.flavorTags) ? raw.flavorTags.map(String) : ["咸鲜"],
    goalTags: Array.isArray(raw.goalTags) ? raw.goalTags.map(String) : ["均衡"],
    includesInstantFood: Boolean(raw.includesInstantFood),
    requiredCookwareCodes: Array.isArray(raw.requiredCookwareCodes) ? raw.requiredCookwareCodes.map(String) : [],
    ingredients: rawIngs
      .map((i) => ({
        id: makeId(),
        name: String(i.name ?? "").trim(),
        amount: Math.max(0, Number(i.amount) || 0),
        unit: String(i.unit ?? "g"),
        group: i.group ? String(i.group) : null,
        note: i.note ? String(i.note) : null,
        isOptional: Boolean(i.isOptional),
        isPantrySeasoning: Boolean(i.isPantrySeasoning),
        estimatedKcal: Math.max(0, Number(i.estimatedKcal) || 0),
      }))
      .filter((i) => i.name.length > 0),
    steps: rawSteps
      .map((s, idx) => ({
        id: makeId(),
        index: Number(s.index) || idx + 1,
        phase: s.phase ? String(s.phase) : null,
        instruction: String(s.instruction ?? "").trim(),
        timerSeconds: Number(s.timerSeconds) > 0 ? Math.round(Number(s.timerSeconds)) : null,
      }))
      .filter((s) => s.instruction.length > 0),
    qualityStandards:
      qs && (qs.color || qs.texture || qs.taste || qs.state)
        ? {
            color: String(qs.color ?? ""),
            texture: String(qs.texture ?? ""),
            taste: String(qs.taste ?? ""),
            state: String(qs.state ?? ""),
          }
        : null,
    perServingKcal: Math.max(0, Number(raw.perServingKcal) || 0),
    perServingProteinG: Math.max(0, Number(raw.perServingProteinG) || 0),
    perServingCarbsG: Math.max(0, Number(raw.perServingCarbsG) || 0),
    perServingFatG: Math.max(0, Number(raw.perServingFatG) || 0),
    coverFileName: null,
    isFavorite: false,
    cookedCount: 0,
    folderName: "",
    matchReason: raw.matchReason ? String(raw.matchReason) : null,
    createdAtMs: now,
    updatedAtMs: now,
  };
}

export const webAIService = {
  async parseRecipeText(rawText: string): Promise<RecipeRecord> {
    const res = await apiClient.callAI<Record<string, unknown>>("parse-recipe", {
      systemPrompt: `你是标准厨房 SOP 食谱结构化专家。将任意文案整理为标准 SOP JSON。\n${SOP_PROMPT_RULES}`,
      userText: rawText,
      temperature: 0.15,
      maxTokens: 4096,
    });
    if (!res.data) throw new Error("AI 返回的菜谱 JSON 解析失败");
    return rawToRecipeRecord(res.data, "importedText");
  },

  async optimizeRecipeSOP(recipe: RecipeRecord): Promise<RecipeRecord> {
    const res = await apiClient.callAI<Record<string, unknown>>("optimize-sop", {
      systemPrompt: `请对已有菜谱做完整 SOP 规范化优化，保留核心食材，补全分组、步骤阶段、计时与热量。\n${SOP_PROMPT_RULES}`,
      userText: formatRecipeAsSOP(recipe, recipe.baseServings),
      temperature: 0.15,
      maxTokens: 4096,
    });
    if (!res.data) throw new Error("AI 优化返回格式无效");
    const opt = rawToRecipeRecord(res.data, recipe.sourceRaw);
    return {
      ...opt,
      id: recipe.id,
      isFavorite: recipe.isFavorite,
      cookedCount: recipe.cookedCount,
      folderName: recipe.folderName,
      createdAtMs: recipe.createdAtMs,
    };
  },

  async recommendRecipes(
    inventory: InventoryItem[],
    ownedCookwareNames: string[],
    options: { flavor: string; goal: string; strategy: string; mealStyle: string; servings: number },
    remainingBudget: NutritionSnapshot | null,
  ): Promise<RecipeRecord[]> {
    const lines = [
      `用餐人数：${options.servings} 人`,
      `口味倾向：${options.flavor}`,
      `饮食目标：${options.goal}`,
      `库存策略：${options.strategy}`,
      `餐食形态：${options.mealStyle}`,
    ];
    if (ownedCookwareNames.length > 0) {
      lines.push(`已拥有厨具：${ownedCookwareNames.join("、")}`);
    }
    if (remainingBudget && remainingBudget.kcal > 0) {
      lines.push(
        `今日剩余营养预算：${Math.round(remainingBudget.kcal)} kcal，蛋白 ${Math.round(remainingBudget.proteinG)}g`,
      );
    }
    if (options.strategy !== "免库存随机灵感") {
      const active = inventory.filter((i) => i.statusRaw === "active").slice(0, 40);
      lines.push(
        active.length > 0
          ? `当前在库清单：${active.map((i) => `${i.name}(${i.quantity}${i.unitRaw})`).join("；")}`
          : "当前库存为空，请推荐常见易采购快手菜。",
      );
    }
    const res = await apiClient.callAI<{ recipes?: Record<string, unknown>[] }>("recommend", {
      systemPrompt: `你是家庭厨房与减脂配餐专家，生成恰好 3 道精炼中文食谱，严格只输出 JSON：{"recipes":[...]}，每项结构同下：\n${SOP_PROMPT_RULES}`,
      userText: lines.join("\n"),
      temperature: 0.45,
      maxTokens: 4096,
    });
    const list = Array.isArray(res.data?.recipes)
      ? res.data.recipes
      : Array.isArray(res.data)
        ? (res.data as Record<string, unknown>[])
        : [];
    if (list.length === 0) throw new Error("AI 未返回有效菜谱列表");
    return list.map((r) => rawToRecipeRecord(r, "aiGenerated"));
  },

  async estimateFoodNutrition(
    name: string,
    foodGroup: FoodCategoryGroup,
    zoneType: StorageZoneType,
    isOpened: boolean,
  ): Promise<{
    kcal: number;
    proteinG: number;
    carbsG: number;
    fatG: number;
    basis: NutritionBasis;
    suggestedShelfLifeDays: number | null;
  }> {
    const res = await apiClient.callAI<Record<string, unknown>>("estimate-food", {
      systemPrompt:
        '你是中国食物成分表营养估算助手，只输出 JSON：{"basis":"per100g","kcal":120,"proteinG":20,"carbsG":2,"fatG":3,"suggestedShelfLifeDays":5}',
      userText: `食材：${name}，分类：${foodGroup}，温区：${zoneType}，开封：${isOpened ? "是" : "否"}`,
      temperature: 0.1,
      maxTokens: 256,
    });
    const d = res.data ?? {};
    return {
      kcal: Math.max(0, Math.round(Number(d.kcal) || 0)),
      proteinG: Math.max(0, Math.round((Number(d.proteinG) || 0) * 10) / 10),
      carbsG: Math.max(0, Math.round((Number(d.carbsG) || 0) * 10) / 10),
      fatG: Math.max(0, Math.round((Number(d.fatG) || 0) * 10) / 10),
      basis: (d.basis as NutritionBasis) || "per100g",
      suggestedShelfLifeDays: Number(d.suggestedShelfLifeDays) > 0 ? Math.round(Number(d.suggestedShelfLifeDays)) : null,
    };
  },

  async estimateRecipeNutrition(
    title: string,
    servings: number,
    ingredients: RecipeIngredient[],
  ): Promise<{ ingredients: RecipeIngredient[]; perServing: NutritionSnapshot }> {
    const lines = ingredients.map((i, idx) => `${idx}. ${i.name} ${i.amount}${i.unit}`).join("\n");
    const res = await apiClient.callAI<{
      items?: Array<{ index: number; estimatedKcal: number }>;
      perServingKcal?: number;
      perServingProteinG?: number;
      perServingCarbsG?: number;
      perServingFatG?: number;
    }>("estimate-nutrition", {
      systemPrompt:
        '按序号估算每条食材总热量与单人份营养素，严格输出 JSON：{"items":[{"index":0,"estimatedKcal":180}],"perServingKcal":420,"perServingProteinG":30,"perServingCarbsG":40,"perServingFatG":12}',
      userText: `菜名：${title}\n总份数：${servings}\n食材：\n${lines}`,
      temperature: 0.1,
      maxTokens: 1600,
    });
    const d = res.data ?? {};
    const updated = ingredients.map((ing, idx) => {
      const hit = d.items?.find((x) => x.index === idx);
      return hit ? { ...ing, estimatedKcal: Math.max(0, Math.round(Number(hit.estimatedKcal) || 0)) } : ing;
    });
    return {
      ingredients: updated,
      perServing: {
        kcal: Math.max(0, Math.round(Number(d.perServingKcal) || 0)),
        proteinG: Math.max(0, Math.round(Number(d.perServingProteinG) || 0)),
        carbsG: Math.max(0, Math.round(Number(d.perServingCarbsG) || 0)),
        fatG: Math.max(0, Math.round(Number(d.perServingFatG) || 0)),
      },
    };
  },

  async recognizeImages(
    imagesDataUrls: string[],
    mode: "items" | "receipt",
    barcodeHint?: string | null,
  ): Promise<RecognizedItemDraft[]> {
    const prompt =
      mode === "receipt"
        ? '你是购物小票与订单截图解析助手，忽略运费和满减，仅提取食品条目。严格输出 JSON：{"items":[{"name":"商品名","itemKind":"fresh|condiment|instantMeal","categoryTag":"other","quantity":1,"unit":"g|kg|ml|l|piece|pack|bottle|serving","totalPrice":12.5,"suggestedZoneType":"chilled|softFreeze|frozen|pantry","suggestedShelfLifeDays":7}]}'
        : '你是食品与营养成分表视觉识别助手（千焦换算为千卡 1kcal=4.184kJ）。严格输出 JSON：{"items":[{"name":"名称","brand":null,"itemKind":"fresh|condiment|instantMeal","categoryTag":"other","quantity":1,"unit":"g|kg|ml|l|piece|pack|bottle|serving","nutritionBasis":"per100g","kcal":100,"proteinG":5,"carbsG":10,"fatG":3,"suggestedZoneType":"chilled|softFreeze|frozen|pantry","suggestedShelfLifeDays":7}]}';

    const res = await apiClient.callAI<{ items?: Record<string, unknown>[] }>(
      mode === "receipt" ? "parse-receipt" : "vision-items",
      {
        systemPrompt: prompt,
        userText: barcodeHint ? `请识别图片中的食品并关联条码 ${barcodeHint}。` : "请识别图片中的全部食品条目。",
        imagesDataUrls,
        useVisionModel: true,
        temperature: 0.15,
        maxTokens: 1600,
      },
    );
    const items = Array.isArray(res.data?.items) ? res.data.items : [];
    return items
      .map((r) => ({
        id: makeId(),
        name: String(r.name ?? "").trim(),
        brand: r.brand ? String(r.brand) : null,
        itemKind: (["fresh", "condiment", "instantMeal"].includes(String(r.itemKind))
          ? String(r.itemKind)
          : "fresh") as InventoryItemKind,
        categoryTag: String(r.categoryTag ?? "other"),
        quantity: Math.max(0.1, Number(r.quantity) || 1),
        unit: parseFlexibleUnit(String(r.unit ?? "g")),
        nutritionBasis: (["per100g", "per100ml", "perServing", "perPiece"].includes(String(r.nutritionBasis))
          ? String(r.nutritionBasis)
          : "per100g") as NutritionBasis,
        kcal: Math.max(0, Number(r.kcal) || 0),
        proteinG: Math.max(0, Number(r.proteinG) || 0),
        carbsG: Math.max(0, Number(r.carbsG) || 0),
        fatG: Math.max(0, Number(r.fatG) || 0),
        suggestedZoneType: (["chilled", "softFreeze", "frozen", "pantry"].includes(String(r.suggestedZoneType))
          ? String(r.suggestedZoneType)
          : "chilled") as StorageZoneType,
        suggestedShelfLifeDays: Number(r.suggestedShelfLifeDays) > 0 ? Math.round(Number(r.suggestedShelfLifeDays)) : null,
        totalPrice: Number(r.totalPrice) > 0 ? Number(r.totalPrice) : null,
        isSelected: true,
      }))
      .filter((x) => x.name.length > 0);
  },
};
