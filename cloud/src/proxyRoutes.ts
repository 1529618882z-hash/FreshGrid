import { jsonResponse } from "./auth";
import { loadDecryptedAIConfig, loadDecryptedBarcodeConfig } from "./serviceConfigRoutes";
import type { AIConfigSecretPayload, BarcodeConfigSecretPayload, Env } from "./types";

function resolveChatURL(baseURL: string): string | null {
  const cleaned = baseURL.trim().replace(/\/+$/, "");
  if (!cleaned.startsWith("http://") && !cleaned.startsWith("https://")) return null;
  if (cleaned.endsWith("/chat/completions")) return cleaned;
  return `${cleaned}/chat/completions`;
}

function effectiveVisionModel(cfg: AIConfigSecretPayload): string {
  const v = cfg.visionModel.trim();
  if (cfg.reuseTextModelForVision || !v) return cfg.textModel.trim();
  return v;
}

function stripThinkAndFence(raw: string): string {
  let s = raw.replace(/<think>[\s\S]*?<\/think>/gi, "").trim();
  const fence = s.match(/```(?:json)?\s*([\s\S]*?)```/i);
  if (fence && fence[1]) {
    s = fence[1].trim();
  }
  const startObj = s.indexOf("{");
  const startArr = s.indexOf("[");
  let start = -1;
  if (startObj >= 0 && startArr >= 0) start = Math.min(startObj, startArr);
  else start = Math.max(startObj, startArr);
  if (start > 0) s = s.slice(start);
  const endObj = s.lastIndexOf("}");
  const endArr = s.lastIndexOf("]");
  const end = Math.max(endObj, endArr);
  if (end >= 0) s = s.slice(0, end + 1);
  // Strip trailing commas before } or ]
  s = s.replace(/,\s*([}\]])/g, "$1");
  return s.trim();
}

function salvageCompleteRecipeObjects(raw: string): Record<string, unknown>[] {
  const cleaned = raw.replace(/<think>[\s\S]*?<\/think>/gi, "").trim();
  const keyMatch = cleaned.match(/"recipes"\s*:\s*\[/i);
  const startIdx = keyMatch?.index !== undefined ? keyMatch.index + keyMatch[0].length : cleaned.indexOf("[");
  if (startIdx < 0) return [];
  const results: Record<string, unknown>[] = [];
  let depth = 0;
  let objStart = -1;
  let inStr = false;
  let escaped = false;
  for (let i = startIdx; i < cleaned.length; i++) {
    const ch = cleaned[i];
    if (inStr) {
      if (escaped) escaped = false;
      else if (ch === "\\") escaped = true;
      else if (ch === '"') inStr = false;
      continue;
    }
    if (ch === '"') {
      inStr = true;
      continue;
    }
    if (ch === "{") {
      if (depth === 0) objStart = i;
      depth += 1;
    } else if (ch === "}") {
      depth -= 1;
      if (depth === 0 && objStart >= 0) {
        const snippet = cleaned.slice(objStart, i + 1).replace(/,\s*([}\]])/g, "$1");
        try {
          const parsed = JSON.parse(snippet) as Record<string, unknown>;
          if (parsed && typeof parsed.title === "string" && parsed.title.trim()) {
            results.push(parsed);
          }
        } catch {
          // ignore malformed fragment
        }
        objStart = -1;
      }
    } else if (ch === "]" && depth === 0) {
      break;
    }
  }
  return results;
}

async function callOpenAICompatible(
  cfg: AIConfigSecretPayload,
  options: {
    model: string;
    systemPrompt: string;
    userText: string;
    imagesDataUrls?: string[];
    temperature?: number;
    maxTokens?: number;
  },
): Promise<{ content: string; finishReason: string | null }> {
  if (!cfg.apiKey.trim() || !cfg.baseURL.trim() || !cfg.textModel.trim()) {
    throw new Error("尚未配置云端 AI 接口与 API Key，请前往「厨房 > AI 模型与接口」填写。");
  }
  const url = resolveChatURL(cfg.baseURL);
  if (!url) throw new Error("Base URL 格式无效，请以 https:// 或 http:// 开头。");

  const images = options.imagesDataUrls ?? [];
  const userContent =
    images.length === 0
      ? options.userText
      : [
          { type: "text", text: options.userText },
          ...images.slice(0, 2).map((dataUrl) => ({
            type: "image_url",
            image_url: { url: dataUrl },
          })),
        ];

  const resp = await fetch(url, {
    method: "POST",
    signal: AbortSignal.timeout(55_000),
    headers: {
      "content-type": "application/json",
      authorization: `Bearer ${cfg.apiKey.trim()}`,
    },
    body: JSON.stringify({
      model: options.model,
      temperature: options.temperature ?? 0.2,
      max_tokens: options.maxTokens ?? 2048,
      messages: [
        { role: "system", content: options.systemPrompt },
        { role: "user", content: userContent },
      ],
    }),
  });

  if (resp.status === 401 || resp.status === 403) {
    throw new Error("AI 接口鉴权失败，请检查 API Key 或余额。");
  }
  if (!resp.ok) {
    const snippet = (await resp.text()).slice(0, 240);
    throw new Error(`AI 接口返回异常 ${resp.status}：${snippet}`);
  }

  const root = (await resp.json()) as {
    choices?: Array<{
      finish_reason?: string;
      message?: { content?: string | Array<{ text?: string }>; reasoning_content?: string };
    }>;
  };
  const first = root.choices?.[0];
  const msg = first?.message;
  let content = "";
  if (typeof msg?.content === "string") {
    content = msg.content;
  } else if (Array.isArray(msg?.content)) {
    content = msg.content.map((p) => p.text ?? "").join("\n");
  }
  if (!content.trim()) {
    if (typeof msg?.reasoning_content === "string" && msg.reasoning_content.trim()) {
      throw new Error(
        `模型仅返回思考过程未输出 JSON（finish_reason=${first?.finish_reason ?? "unknown"}），请切换非纯思考模型或重试。`,
      );
    }
    throw new Error("模型未返回有效文本内容。");
  }
  return { content, finishReason: first?.finish_reason ?? null };
}

/**
 * Generic authenticated OpenAI-compatible proxy endpoint:
 * Clients send structured prompt parameters (or action name + payload) and Worker injects
 * the encrypted API key server-side so secrets never touch browser JavaScript.
 */
export async function handleAIProxy(
  action: string,
  request: Request,
  env: Env,
): Promise<Response> {
  const { config } = await loadDecryptedAIConfig(env);

  if (action === "test") {
    const start = Date.now();
    try {
      await callOpenAICompatible(config, {
        model: config.textModel,
        systemPrompt: '你是连通性检测助手，只输出 JSON：{"ok":true}',
        userText: "ping",
        temperature: 0,
        maxTokens: 32,
      });
      return jsonResponse({
        ok: true,
        latencyMs: Date.now() - start,
        model: config.textModel,
      });
    } catch (err) {
      return jsonResponse({ error: err instanceof Error ? err.message : "连通性测试失败" }, 400);
    }
  }

  let body: {
    systemPrompt?: string;
    userText?: string;
    imagesDataUrls?: string[];
    useVisionModel?: boolean;
    temperature?: number;
    maxTokens?: number;
    parseJson?: boolean;
  };
  try {
    body = (await request.json()) as typeof body;
  } catch {
    return jsonResponse({ error: "请求 JSON 无效" }, 400);
  }

  try {
    const model = body.useVisionModel ? effectiveVisionModel(config) : config.textModel;
    const result = await callOpenAICompatible(config, {
      model,
      systemPrompt: body.systemPrompt || "严格只输出合法 JSON。",
      userText: body.userText || "",
      imagesDataUrls: body.imagesDataUrls,
      temperature: body.temperature,
      maxTokens: body.maxTokens,
    });

    if (body.parseJson !== false) {
      const cleaned = stripThinkAndFence(result.content);
      try {
        const parsed = JSON.parse(cleaned);
        return jsonResponse({
          ok: true,
          data: parsed,
          raw: result.content,
          finishReason: result.finishReason,
          model,
        });
      } catch {
        // Salvage complete recipe objects if output was truncated mid-array by max_tokens
        if (action === "recommend") {
          const salvaged = salvageCompleteRecipeObjects(result.content);
          if (salvaged.length > 0) {
            return jsonResponse({
              ok: true,
              data: { recipes: salvaged },
              raw: result.content,
              finishReason: result.finishReason,
              model,
            });
          }
        }
        return jsonResponse({
          ok: true,
          data: null,
          raw: result.content,
          cleaned,
          finishReason: result.finishReason,
          model,
        });
      }
    }

    return jsonResponse({
      ok: true,
      raw: result.content,
      finishReason: result.finishReason,
      model,
    });
  } catch (err) {
    return jsonResponse({ error: err instanceof Error ? err.message : "AI 请求失败" }, 502);
  }
}

// MARK: - Barcode multi-source lookup proxy

interface BarcodeTrace {
  sourceName: string;
  detail: string;
  hit: boolean;
}

interface BarcodeProxyResult {
  barcode: string;
  name: string;
  brand: string | null;
  itemKind: "fresh" | "condiment" | "instantMeal";
  categoryTag: string;
  defaultQuantity: number;
  defaultUnit: string;
  defaultShelfLifeDays: number | null;
  openedShelfLifeDays: number | null;
  nutritionBasis: "per100g" | "per100ml" | "perServing" | "perPiece";
  nutrition: { kcal: number; proteinG: number; carbsG: number; fatG: number };
  lastKnownPrice: number | null;
  source: string;
}

function parseSpecQuantity(spec: string): { quantity: number; unit: string } {
  const m = spec.match(/(\d+(?:\.\d+)?)\s*(kg|g|ml|l|克|千克|公斤|毫升|升|袋|包|瓶|个|盒)/i);
  if (!m) return { quantity: 1, unit: "pack" };
  const val = Number(m[1]) || 1;
  const u = m[2].toLowerCase();
  if (u === "g" || u === "克") return { quantity: val, unit: "g" };
  if (u === "kg" || u === "千克" || u === "公斤") return { quantity: val, unit: "kg" };
  if (u === "ml" || u === "毫升") return { quantity: val, unit: "ml" };
  if (u === "l" || u === "升") return { quantity: val, unit: "l" };
  if (u === "瓶") return { quantity: val, unit: "bottle" };
  if (u === "个") return { quantity: val, unit: "piece" };
  return { quantity: val, unit: "pack" };
}

function inferItemKind(name: string): "fresh" | "condiment" | "instantMeal" {
  if (/(酱|油|醋|生抽|老抽|蚝油|料酒|盐|糖|胡椒|孜然|调料|鸡精)/.test(name)) {
    return "condiment";
  }
  if (/(牛奶|鲜奶|酸奶|鸡蛋|牛肉|猪肉|鸡胸|蔬菜|番茄|黄瓜|水果)/.test(name)) {
    return "fresh";
  }
  return "instantMeal";
}

async function queryMXNZP(
  barcode: string,
  cfg: BarcodeConfigSecretPayload,
): Promise<{ result: BarcodeProxyResult | null; detail: string }> {
  const url = new URL("https://www.mxnzp.com/api/barcode/goods/details");
  url.searchParams.set("barcode", barcode);
  url.searchParams.set("app_id", cfg.mxnzpAppId.trim());
  url.searchParams.set("app_secret", cfg.mxnzpAppSecret.trim());

  try {
    const resp = await fetch(url.toString(), { signal: AbortSignal.timeout(8000) });
    if (!resp.ok) return { result: null, detail: `HTTP ${resp.status}` };
    const root = (await resp.json()) as {
      code?: number;
      msg?: string;
      data?: { goodsName?: string; brand?: string; standard?: string; price?: string | number };
    };
    if (root.code !== 1 || !root.data?.goodsName?.trim()) {
      return { result: null, detail: root.msg || "未命中" };
    }
    const name = root.data.goodsName.trim();
    const spec = parseSpecQuantity(root.data.standard || name);
    const price = Number(root.data.price);
    return {
      result: {
        barcode,
        name,
        brand: root.data.brand?.trim() || null,
        itemKind: inferItemKind(name),
        categoryTag: "other",
        defaultQuantity: spec.quantity,
        defaultUnit: spec.unit,
        defaultShelfLifeDays: null,
        openedShelfLifeDays: null,
        nutritionBasis: spec.unit === "ml" || spec.unit === "l" ? "per100ml" : "per100g",
        nutrition: { kcal: 0, proteinG: 0, carbsG: 0, fatG: 0 },
        lastKnownPrice: Number.isFinite(price) && price > 0 ? price : null,
        source: "mxnzp",
      },
      detail: `命中「${name}」`,
    };
  } catch (err) {
    return { result: null, detail: err instanceof Error ? err.message : "网络失败" };
  }
}

async function queryOpenFoodFacts(
  barcode: string,
  host: string,
): Promise<{ result: BarcodeProxyResult | null; detail: string }> {
  try {
    const resp = await fetch(
      `https://${host}/api/v2/product/${encodeURIComponent(barcode)}.json`,
      {
        headers: { "user-agent": "FreshGrid-Cloud/1.0 (contact: local-app)" },
        signal: AbortSignal.timeout(8000),
      },
    );
    if (resp.status === 404) return { result: null, detail: "库内无此条码" };
    if (resp.status === 429) return { result: null, detail: "触发频控限制" };
    if (!resp.ok) return { result: null, detail: `HTTP ${resp.status}` };

    const root = (await resp.json()) as {
      status?: number;
      product?: Record<string, unknown>;
    };
    if (root.status !== 1 || !root.product) {
      return { result: null, detail: "库内无此条码" };
    }
    const p = root.product;
    const rawName = [
      p.product_name_zh,
      p["product_name_zh-hans"],
      p.product_name,
      p.generic_name_zh,
      p.generic_name,
    ]
      .map((v) => (typeof v === "string" ? v.trim() : ""))
      .find((v) => v.length > 0);
    if (!rawName) return { result: null, detail: "记录缺少商品名" };

    const brandRaw = typeof p.brands === "string" ? p.brands.split(",")[0]?.trim() || null : null;
    const spec = parseSpecQuantity(typeof p.quantity === "string" ? p.quantity : rawName);
    const nutriments = (p.nutriments ?? {}) as Record<string, unknown>;
    const kcalRaw =
      Number(nutriments["energy-kcal_100g"]) ||
      (Number(nutriments["energy-kj_100g"]) ? Number(nutriments["energy-kj_100g"]) / 4.184 : 0);

    return {
      result: {
        barcode,
        name: rawName,
        brand: brandRaw,
        itemKind: inferItemKind(rawName),
        categoryTag: "other",
        defaultQuantity: spec.quantity,
        defaultUnit: spec.unit,
        defaultShelfLifeDays: null,
        openedShelfLifeDays: null,
        nutritionBasis: spec.unit === "ml" || spec.unit === "l" ? "per100ml" : "per100g",
        nutrition: {
          kcal: Math.round(Math.max(0, kcalRaw || 0)),
          proteinG: Math.round(Math.max(0, Number(nutriments.proteins_100g) || 0) * 10) / 10,
          carbsG: Math.round(Math.max(0, Number(nutriments.carbohydrates_100g) || 0) * 10) / 10,
          fatG: Math.round(Math.max(0, Number(nutriments.fat_100g) || 0) * 10) / 10,
        },
        lastKnownPrice: null,
        source: "openFoodFacts",
      },
      detail: `命中「${rawName}」`,
    };
  } catch (err) {
    return { result: null, detail: err instanceof Error ? err.message : "网络失败" };
  }
}

export async function handleBarcodeLookup(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url);
  const barcode = (url.searchParams.get("code") || "").trim();
  if (!barcode) return jsonResponse({ error: "条码为空" }, 400);

  const { config } = await loadDecryptedBarcodeConfig(env);
  const traces: BarcodeTrace[] = [];

  if (config.mxnzpAppId.trim() && config.mxnzpAppSecret.trim()) {
    const r = await queryMXNZP(barcode, config);
    traces.push({ sourceName: "MXNZP 国内 69 码库", detail: r.detail, hit: r.result !== null });
    if (r.result) return jsonResponse({ barcode, result: r.result, traces });
  } else {
    traces.push({
      sourceName: "MXNZP 国内 69 码库",
      detail: "未配置 app_id 与 app_secret",
      hit: false,
    });
  }

  if (
    (config.customURLTemplate.startsWith("https://") ||
      config.customURLTemplate.startsWith("http://")) &&
    config.customURLTemplate.includes("{barcode}")
  ) {
    try {
      const target = config.customURLTemplate.replace("{barcode}", encodeURIComponent(barcode));
      const headers: HeadersInit = {};
      if (config.customAuthHeader.trim()) {
        headers["authorization"] = config.customAuthHeader.trim();
      }
      const resp = await fetch(target, { headers, signal: AbortSignal.timeout(8000) });
      if (resp.ok) {
        const json = (await resp.json()) as Record<string, unknown>;
        const dataObj = (json.data && typeof json.data === "object"
          ? json.data
          : json) as Record<string, unknown>;
        const name = String(
          dataObj.goodsName ?? dataObj.goods_name ?? dataObj.product_name ?? dataObj.name ?? "",
        ).trim();
        if (name) {
          const spec = parseSpecQuantity(String(dataObj.standard ?? dataObj.spec ?? name));
          const hit: BarcodeProxyResult = {
            barcode,
            name,
            brand: String(dataObj.brand ?? "").trim() || null,
            itemKind: inferItemKind(name),
            categoryTag: "other",
            defaultQuantity: spec.quantity,
            defaultUnit: spec.unit,
            defaultShelfLifeDays: null,
            openedShelfLifeDays: null,
            nutritionBasis: spec.unit === "ml" || spec.unit === "l" ? "per100ml" : "per100g",
            nutrition: { kcal: 0, proteinG: 0, carbsG: 0, fatG: 0 },
            lastKnownPrice: Number(dataObj.price) > 0 ? Number(dataObj.price) : null,
            source: "customAPI",
          };
          traces.push({ sourceName: "自定义条码接口", detail: `命中「${name}」`, hit: true });
          return jsonResponse({ barcode, result: hit, traces });
        }
      }
      traces.push({ sourceName: "自定义条码接口", detail: `HTTP ${resp.status}`, hit: false });
    } catch (err) {
      traces.push({
        sourceName: "自定义条码接口",
        detail: err instanceof Error ? err.message : "网络失败",
        hit: false,
      });
    }
  }

  if (config.enableOpenFoodFactsCN) {
    const r = await queryOpenFoodFacts(barcode, "cn.openfoodfacts.org");
    traces.push({ sourceName: "Open Food Facts 中国站", detail: r.detail, hit: r.result !== null });
    if (r.result) return jsonResponse({ barcode, result: r.result, traces });
  }

  if (config.enableOpenFoodFactsGlobal) {
    const r = await queryOpenFoodFacts(barcode, "world.openfoodfacts.org");
    traces.push({ sourceName: "Open Food Facts 全球站", detail: r.detail, hit: r.result !== null });
    if (r.result) return jsonResponse({ barcode, result: r.result, traces });
  }

  if (config.enableUPCItemDB) {
    try {
      const resp = await fetch(
        `https://api.upcitemdb.com/prod/trial/lookup?upc=${encodeURIComponent(barcode)}`,
        { signal: AbortSignal.timeout(8000) },
      );
      if (resp.ok) {
        const root = (await resp.json()) as {
          items?: Array<{ title?: string; brand?: string; size?: string }>;
        };
        const first = root.items?.[0];
        const name = first?.title?.trim() ?? "";
        if (name) {
          const spec = parseSpecQuantity(first?.size || name);
          const hit: BarcodeProxyResult = {
            barcode,
            name,
            brand: first?.brand?.trim() || null,
            itemKind: inferItemKind(name),
            categoryTag: "other",
            defaultQuantity: spec.quantity,
            defaultUnit: spec.unit,
            defaultShelfLifeDays: null,
            openedShelfLifeDays: null,
            nutritionBasis: spec.unit === "ml" || spec.unit === "l" ? "per100ml" : "per100g",
            nutrition: { kcal: 0, proteinG: 0, carbsG: 0, fatG: 0 },
            lastKnownPrice: null,
            source: "upcItemDB",
          };
          traces.push({ sourceName: "UPCitemdb 公开库", detail: `命中「${name}」`, hit: true });
          return jsonResponse({ barcode, result: hit, traces });
        }
      }
      traces.push({ sourceName: "UPCitemdb 公开库", detail: "未命中", hit: false });
    } catch (err) {
      traces.push({
        sourceName: "UPCitemdb 公开库",
        detail: err instanceof Error ? err.message : "网络失败",
        hit: false,
      });
    }
  }

  return jsonResponse({ barcode, result: null, traces });
}
