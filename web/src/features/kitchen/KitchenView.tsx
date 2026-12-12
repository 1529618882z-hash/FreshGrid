import React, { useEffect, useMemo, useState } from "react";
import {
  Barcode,
  Check,
  ChefHat,
  Cloud,
  Copy,
  Hourglass,
  Link2,
  Loader2,
  LogOut,
  Palette,
  Plus,
  RefreshCw,
  RotateCcw,
  SlidersHorizontal,
  Sparkles,
  Trash2,
} from "lucide-react";
import {
  ExpiryPillBadge,
  ModalSheet,
  SelectableCapsuleChip,
  SyncStatusBadge,
} from "../../components/CommonUI";
import { SFSymbol } from "../../components/Icons";
import { apiClient } from "../../data/apiClient";
import { useFreshGrid } from "../../data/store";
import {
  consumableBadgeText,
  consumableDaysRemaining,
  consumableUrgency,
  isConsumableAttentionNeeded,
} from "../../domain/shelfLifeCalculator";
import {
  APP_THEME_COLORS,
  CONSUMABLE_CATEGORY_META,
  CONSUMABLE_PRESETS,
  ConsumableCategory,
  ConsumableCountdown,
  COOKWARE_CATEGORY_TITLES,
  CookwareCategory,
  makeId,
} from "../../domain/types";
import { NutritionGoalSheet } from "../plan/NutritionGoalSheet";

type KitchenSheet =
  | "cookware"
  | "consumables"
  | "ai"
  | "barcode"
  | "aliases"
  | "goals"
  | null;

export function KitchenView() {
  const {
    data,
    syncState,
    lastSyncedAtMs,
    pendingOutboxCount,
    lastServerSeq,
    syncError,
    syncNow,
    forceRefreshFromCloud,
    logout,
    aiConfig,
    barcodeConfig,
    refreshServiceConfigs,
    aiSettingsRequestNonce,
    cleanupWebSeedRecipes,
    colorScheme,
    setColorScheme,
    updateThemeColor,
    updateProfile,
    toggleCookwareOwned,
    addCustomCookware,
    deleteCustomCookware,
    upsertConsumable,
    deleteConsumable,
    markConsumableReplaced,
    undoConsumableReplace,
    addIngredientAlias,
    deleteIngredientAlias,
  } = useFreshGrid();

  const [sheet, setSheet] = useState<KitchenSheet>(null);
  const [copiedOrigin, setCopiedOrigin] = useState(false);
  const [cleanupNotice, setCleanupNotice] = useState<string | null>(null);

  useEffect(() => {
    if (aiSettingsRequestNonce > 0) {
      setSheet("ai");
    }
  }, [aiSettingsRequestNonce]);

  const webSeedRecipeCount = useMemo(
    () =>
      data.recipes.filter(
        (r) =>
          r.sourceRaw === "seed" ||
          r.id.toUpperCase().startsWith("00000000-0000-4000-8200-"),
      ).length,
    [data.recipes],
  );

  // Cookware form
  const [newCwName, setNewCwName] = useState("");
  const [newCwCat, setNewCwCat] = useState<CookwareCategory>("electric");

  // Consumable form
  const [cName, setCName] = useState("");
  const [cCat, setCCat] = useState<ConsumableCategory>("kitchenSupply");
  const [cCycle, setCCycle] = useState("30");
  const [cLead, setCLead] = useState("5");

  // Alias form
  const [aliasRecipeTerm, setAliasRecipeTerm] = useState("");
  const [aliasInvTerm, setAliasInvTerm] = useState("");

  // AI form
  const [aiBaseURL, setAiBaseURL] = useState("https://api.openai.com/v1");
  const [aiApiKey, setAiApiKey] = useState("");
  const [aiTextModel, setAiTextModel] = useState("gpt-4o-mini");
  const [aiVisionModel, setAiVisionModel] = useState("gpt-4o-mini");
  const [aiReuseModel, setAiReuseModel] = useState(true);
  const [aiStatus, setAiStatus] = useState<string | null>(null);
  const [aiSaving, setAiSaving] = useState(false);
  const [aiTesting, setAiTesting] = useState(false);

  // Barcode form
  const [mxAppId, setMxAppId] = useState("");
  const [mxSecret, setMxSecret] = useState("");
  const [customUrl, setCustomUrl] = useState("");
  const [customAuth, setCustomAuth] = useState("");
  const [offCN, setOffCN] = useState(true);
  const [offGlobal, setOffGlobal] = useState(true);
  const [upcDB, setUpcDB] = useState(true);
  const [barcodeMsg, setBarcodeMsg] = useState<string | null>(null);

  useEffect(() => {
    if (sheet === "ai" && aiConfig) {
      setAiBaseURL(aiConfig.baseURL || "https://api.openai.com/v1");
      setAiTextModel(aiConfig.textModel || "gpt-4o-mini");
      setAiVisionModel(aiConfig.visionModel || "gpt-4o-mini");
      setAiReuseModel(aiConfig.reuseTextModelForVision);
      setAiApiKey("");
      setAiStatus(null);
    }
    if (sheet === "barcode" && barcodeConfig) {
      setMxAppId(barcodeConfig.mxnzpAppId || "");
      setMxSecret("");
      setCustomUrl(barcodeConfig.customURLTemplate || "");
      setCustomAuth("");
      setOffCN(barcodeConfig.enableOpenFoodFactsCN);
      setOffGlobal(barcodeConfig.enableOpenFoodFactsGlobal);
      setUpcDB(barcodeConfig.enableUPCItemDB);
      setBarcodeMsg(null);
    }
  }, [sheet, aiConfig, barcodeConfig]);

  const ownedCookwareCount = useMemo(
    () => data.cookware.filter((c) => c.isOwned).length,
    [data.cookware],
  );
  const dueConsumablesCount = useMemo(
    () => data.consumables.filter((c) => isConsumableAttentionNeeded(c)).length,
    [data.consumables],
  );

  const saveAIConfig = async (thenTest = false) => {
    setAiSaving(true);
    setAiStatus(null);
    try {
      await apiClient.saveAIConfig({
        baseURL: aiBaseURL.trim(),
        apiKey: aiApiKey.trim() || undefined,
        textModel: aiTextModel.trim(),
        visionModel: aiReuseModel ? aiTextModel.trim() : aiVisionModel.trim(),
        reuseTextModelForVision: aiReuseModel,
      });
      await refreshServiceConfigs();
      setAiApiKey("");
      if (thenTest) {
        setAiSaving(false);
        setAiTesting(true);
        try {
          const res = await apiClient.testAIConnection();
          setAiStatus(`保存并连通成功：模型 ${res.model} · 延迟 ${res.latencyMs}ms`);
        } catch (err) {
          setAiStatus(`配置已保存，但连通测试失败：${err instanceof Error ? err.message : "请检查接口与密钥"}`);
        } finally {
          setAiTesting(false);
        }
        return;
      }
      setAiStatus("已加密保存至 Cloudflare 云端，电脑端 AI 功能现已全部解锁");
    } catch (err) {
      setAiStatus(err instanceof Error ? err.message : "保存失败");
    } finally {
      setAiSaving(false);
    }
  };

  const clearAIKey = async () => {
    setAiSaving(true);
    setAiStatus(null);
    try {
      await apiClient.saveAIConfig({
        baseURL: aiBaseURL.trim(),
        textModel: aiTextModel.trim(),
        visionModel: aiVisionModel.trim(),
        reuseTextModelForVision: aiReuseModel,
        clearApiKey: true,
      });
      await refreshServiceConfigs();
      setAiApiKey("");
      setAiStatus("已清除云端保存的 API Key");
    } catch (err) {
      setAiStatus(err instanceof Error ? err.message : "清除失败");
    } finally {
      setAiSaving(false);
    }
  };

  const testAI = async () => {
    await saveAIConfig(true);
  };

  const saveBarcodeConfig = async () => {
    setBarcodeMsg(null);
    try {
      await apiClient.saveBarcodeConfig({
        mxnzpAppId: mxAppId.trim(),
        mxnzpAppSecret: mxSecret.trim() || undefined,
        customURLTemplate: customUrl.trim(),
        customAuthHeader: customAuth.trim() || undefined,
        enableOpenFoodFactsCN: offCN,
        enableOpenFoodFactsGlobal: offGlobal,
        enableUPCItemDB: upcDB,
      });
      await refreshServiceConfigs();
      setMxSecret("");
      setCustomAuth("");
      setBarcodeMsg("已加密保存至云端条码代理");
    } catch (err) {
      setBarcodeMsg(err instanceof Error ? err.message : "保存失败");
    }
  };

  const addConsumable = () => {
    if (!cName.trim()) return;
    const now = Date.now();
    const record: ConsumableCountdown = {
      id: makeId(),
      name: cName.trim(),
      category: cCat,
      iconName: CONSUMABLE_CATEGORY_META[cCat].icon,
      cycleDays: Math.max(1, Number(cCycle) || 30),
      lastReplacedAtMs: now,
      remindLeadDays: Math.max(0, Number(cLead) || 3),
      reminderEnabled: true,
      replacedCount: 0,
      historyDatesMs: [],
      notes: "",
      updatedAtMs: now,
    };
    upsertConsumable(record);
    setCName("");
  };

  const originUrl = typeof window !== "undefined" ? window.location.origin : "";

  return (
    <div className="space-y-4">
      <header className="flex items-center justify-between gap-3">
        <div>
          <h1 className="text-[26px] font-bold tracking-tight md:text-[28px]">厨房与云端设置</h1>
          <p className="text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
            管理厨具、耗材、莫兰迪主题与 Cloudflare 双端同步
          </p>
        </div>
        <button
          type="button"
          onClick={() => void logout()}
          className="fg-btn-surface inline-flex items-center gap-1.5 px-3.5 py-2 text-[13px] font-semibold cursor-pointer"
        >
          <LogOut size={14} />
          <span>锁定退出</span>
        </button>
      </header>

      {/* Cloud Sync Hero Card */}
      <section className="fg-zone-card space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center gap-2.5">
            <div
              className="flex h-10 w-10 items-center justify-center rounded-full"
              style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}
            >
              <Cloud size={20} />
            </div>
            <div>
              <div className="text-[16px] font-bold">双端实时云同步</div>
              <div className="text-[12px] tabular-nums" style={{ color: "var(--app-text-secondary)" }}>
                版本序列 #{lastServerSeq} · 待上传 {pendingOutboxCount} 条
                {lastSyncedAtMs
                  ? ` · 上次同步 ${new Date(lastSyncedAtMs).toLocaleTimeString("zh-CN", { hour12: false })}`
                  : ""}
              </div>
            </div>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <SyncStatusBadge
              state={syncState}
              pendingCount={pendingOutboxCount}
              onSyncNow={() => void syncNow()}
            />
            <button
              type="button"
              onClick={() => void syncNow()}
              className="fg-btn-accent inline-flex items-center gap-1.5 px-3.5 py-1.5 text-[12px] font-semibold cursor-pointer"
            >
              <RefreshCw size={13} />
              <span>立即同步</span>
            </button>
            <button
              type="button"
              onClick={() => void forceRefreshFromCloud()}
              className="fg-btn-surface inline-flex items-center gap-1.5 px-3 py-1.5 text-[12px] font-semibold cursor-pointer"
            >
              <span>全量刷新</span>
            </button>
          </div>
        </div>

        {webSeedRecipeCount > 0 && (
          <div
            className="flex flex-wrap items-center justify-between gap-2 rounded-[14px] px-3.5 py-2.5 text-[12px]"
            style={{ backgroundColor: "var(--status-soon-soft)", color: "var(--status-soon)" }}
          >
            <span>当前菜谱库共有 {webSeedRecipeCount} 道系统内置精选食谱，点击可一键删除并同步到手机端，你的自建与导入菜谱不受影响。</span>
            <button
              type="button"
              onClick={() => {
                const removed = cleanupWebSeedRecipes();
                setCleanupNotice(`已移除 ${removed} 道内置精选食谱，正在自动同步至手机端。`);
              }}
              className="rounded-full px-3 py-1 text-[12px] font-bold text-white cursor-pointer"
              style={{ backgroundColor: "var(--status-urgent)" }}
            >
              一键清理 {webSeedRecipeCount} 道内置食谱
            </button>
          </div>
        )}

        {cleanupNotice && (
          <div
            className="rounded-[12px] px-3 py-2 text-[12px] font-medium"
            style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}
          >
            {cleanupNotice}
          </div>
        )}

        {syncError && (
          <div
            className="rounded-[12px] px-3 py-2 text-[12px]"
            style={{ backgroundColor: "var(--status-urgent-soft)", color: "var(--status-urgent)" }}
          >
            {syncError}
          </div>
        )}

        <div
          className="flex flex-wrap items-center justify-between gap-2 rounded-[14px] px-3.5 py-2.5 text-[12px]"
          style={{ backgroundColor: "var(--app-surface-secondary)" }}
        >
          <div className="min-w-0">
            <span style={{ color: "var(--app-text-secondary)" }}>iPhone 端绑定地址：</span>
            <span className="font-mono font-semibold">{originUrl}</span>
          </div>
          <button
            type="button"
            onClick={async () => {
              await navigator.clipboard.writeText(originUrl);
              setCopiedOrigin(true);
              setTimeout(() => setCopiedOrigin(false), 1800);
            }}
            className="fg-btn-surface inline-flex items-center gap-1 px-2.5 py-1 text-[11px] font-semibold cursor-pointer"
          >
            {copiedOrigin ? <Check size={12} /> : <Copy size={12} />}
            <span>{copiedOrigin ? "已复制" : "复制地址"}</span>
          </button>
        </div>
      </section>

      {/* Theme & Appearance Card */}
      <section className="fg-zone-card space-y-3">
        <div className="flex flex-wrap items-center justify-between gap-2">
          <div className="flex items-center gap-2 text-[16px] font-bold">
            <Palette size={18} style={{ color: "var(--app-accent)" }} />
            <span>莫兰迪主题与外观</span>
          </div>
          <div className="flex gap-1.5">
            {(
              [
                ["system", "跟随系统"],
                ["light", "浅色"],
                ["dark", "深色"],
              ] as Array<["system" | "light" | "dark", string]>
            ).map(([m, label]) => (
              <SelectableCapsuleChip
                key={m}
                title={label}
                selected={colorScheme === m}
                onClick={() => setColorScheme(m)}
              />
            ))}
          </div>
        </div>

        <div className="grid grid-cols-2 gap-2 sm:grid-cols-3 lg:grid-cols-4 xl:grid-cols-7">
          {APP_THEME_COLORS.map((theme) => {
            const active = data.preferences.themeColor === theme.id;
            return (
              <button
                key={theme.id}
                type="button"
                onClick={() => updateThemeColor(theme.id)}
                className="flex items-center gap-2 rounded-[14px] px-3 py-2.5 text-left transition-transform active:scale-95 cursor-pointer"
                style={{
                  backgroundColor: "var(--app-surface-secondary)",
                  outline: active ? `2px solid ${theme.lightHex}` : "none",
                }}
              >
                <span
                  className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full text-white"
                  style={{ backgroundColor: theme.lightHex }}
                >
                  {active && <Check size={13} strokeWidth={3} />}
                </span>
                <span className="truncate text-[12px] font-semibold">{theme.title}</span>
              </button>
            );
          })}
        </div>
      </section>

      {/* Feature Modules Grid */}
      <div className="grid grid-cols-1 gap-3 md:grid-cols-2 lg:grid-cols-3">
        {[
          {
            id: "cookware" as KitchenSheet,
            title: "厨具清单",
            subtitle: `已拥有 ${ownedCookwareCount} / ${data.cookware.length} 件`,
            icon: ChefHat,
            badge: null,
          },
          {
            id: "consumables" as KitchenSheet,
            title: "生活耗材倒计时",
            subtitle: `已追踪 ${data.consumables.length} 项滤芯与日耗`,
            icon: Hourglass,
            badge: dueConsumablesCount > 0 ? `${dueConsumablesCount} 待换` : null,
          },
          {
            id: "ai" as KitchenSheet,
            title: "云端 AI 服务配置",
            subtitle: aiConfig?.isConfigured
              ? `${aiConfig.textModel} · 密钥已托管 (${aiConfig.apiKeyMask})`
              : "尚未配置 API Key，点击配置",
            icon: Sparkles,
            badge: aiConfig?.isConfigured ? "已就绪" : "待配置",
          },
          {
            id: "barcode" as KitchenSheet,
            title: "云端条码数据源",
            subtitle: barcodeConfig?.summaryLabel ?? "多源聚合查询",
            icon: Barcode,
            badge: null,
          },
          {
            id: "aliases" as KitchenSheet,
            title: "食材同义词映射",
            subtitle: `已自定义 ${data.aliases.length} 条菜谱↔库存别名`,
            icon: Link2,
            badge: null,
          },
          {
            id: "goals" as KitchenSheet,
            title: "营养目标与轻断食",
            subtitle: `日目标 ${Math.round(data.profile.dailyKcalTarget)} kcal · ${data.profile.fastingModeRaw === "none" ? "常规模式" : data.profile.fastingModeRaw}`,
            icon: SlidersHorizontal,
            badge: null,
          },
        ].map((card) => {
          const Icon = card.icon;
          return (
            <button
              key={card.id}
              type="button"
              onClick={() => setSheet(card.id)}
              className="fg-secondary-card flex items-start justify-between gap-3 text-left transition-transform active:scale-[0.99] hover:shadow-md cursor-pointer"
            >
              <div className="flex items-start gap-3 min-w-0">
                <div
                  className="flex h-10 w-10 shrink-0 items-center justify-center rounded-[14px]"
                  style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}
                >
                  <Icon size={19} />
                </div>
                <div className="min-w-0">
                  <div className="text-[15px] font-bold">{card.title}</div>
                  <div className="mt-0.5 line-clamp-2 text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
                    {card.subtitle}
                  </div>
                </div>
              </div>
              {card.badge && (
                <span
                  className="shrink-0 rounded-full px-2 py-0.5 text-[11px] font-semibold"
                  style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}
                >
                  {card.badge}
                </span>
              )}
            </button>
          );
        })}
      </div>

      {/* General Preferences */}
      <section className="fg-secondary-card flex flex-wrap items-center justify-between gap-4">
        <div className="flex items-center gap-3">
          <span className="text-[14px] font-bold">默认启动页</span>
          <div className="flex gap-1.5">
            <SelectableCapsuleChip
              title="冰箱库存"
              selected={data.profile.defaultLaunchTabRaw === "fridge"}
              onClick={() => updateProfile({ defaultLaunchTabRaw: "fridge" })}
            />
            <SelectableCapsuleChip
              title="菜谱库"
              selected={data.profile.defaultLaunchTabRaw === "recommend"}
              onClick={() => updateProfile({ defaultLaunchTabRaw: "recommend" })}
            />
          </div>
        </div>
        <div className="flex items-center gap-2">
          <span className="text-[14px] font-bold">默认用餐人数</span>
          {[1, 2, 3, 4].map((n) => (
            <SelectableCapsuleChip
              key={n}
              title={`${n}人`}
              selected={data.profile.defaultServings === n}
              onClick={() => updateProfile({ defaultServings: n })}
            />
          ))}
        </div>
      </section>

      {/* Cookware Sheet */}
      <ModalSheet open={sheet === "cookware"} onClose={() => setSheet(null)} title="厨房厨具配置">
        <div className="space-y-4">
          <div className="grid grid-cols-2 gap-2">
            {data.cookware.map((cw) => (
              <div
                key={cw.id}
                onClick={() => toggleCookwareOwned(cw.id)}
                className="flex items-center justify-between gap-2 rounded-[14px] px-3 py-2.5 cursor-pointer"
                style={
                  cw.isOwned
                    ? { backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }
                    : { backgroundColor: "var(--app-surface)" }
                }
              >
                <div className="flex min-w-0 items-center gap-2">
                  <SFSymbol name={cw.iconName} size={16} />
                  <span className="truncate text-[13px] font-semibold">{cw.name}</span>
                </div>
                <div className="flex items-center gap-1">
                  {cw.isOwned && <Check size={14} strokeWidth={2.5} />}
                  {!cw.isBuiltIn && (
                    <button
                      type="button"
                      onClick={(e) => {
                        e.stopPropagation();
                        deleteCustomCookware(cw.id);
                      }}
                      className="text-[var(--status-urgent)] p-0.5 cursor-pointer"
                    >
                      <Trash2 size={13} />
                    </button>
                  )}
                </div>
              </div>
            ))}
          </div>

          <div className="fg-secondary-card flex flex-wrap items-center gap-2">
            <input
              type="text"
              placeholder="新增自定义厨具，如：砂锅、三明治机"
              value={newCwName}
              onChange={(e) => setNewCwName(e.target.value)}
              className="min-w-[160px] flex-1 rounded-[10px] px-3 py-2 text-[13px] outline-none"
              style={{ backgroundColor: "var(--app-surface-secondary)" }}
            />
            <select
              value={newCwCat}
              onChange={(e) => setNewCwCat(e.target.value as CookwareCategory)}
              className="rounded-[10px] px-2.5 py-2 text-[12px] outline-none"
              style={{ backgroundColor: "var(--app-surface-secondary)" }}
            >
              {(Object.keys(COOKWARE_CATEGORY_TITLES) as CookwareCategory[]).map((k) => (
                <option key={k} value={k}>{COOKWARE_CATEGORY_TITLES[k]}</option>
              ))}
            </select>
            <button
              type="button"
              onClick={() => {
                if (newCwName.trim()) {
                  addCustomCookware(newCwName.trim(), newCwCat);
                  setNewCwName("");
                }
              }}
              className="fg-btn-accent inline-flex items-center gap-1 px-3.5 py-2 text-[12px] font-semibold cursor-pointer"
            >
              <Plus size={13} />
              <span>添加</span>
            </button>
          </div>
        </div>
      </ModalSheet>

      {/* Consumables Sheet */}
      <ModalSheet open={sheet === "consumables"} onClose={() => setSheet(null)} title="生活耗材更换倒计时" maxWidth="max-w-2xl">
        <div className="space-y-4">
          {data.consumables.length > 0 && (
            <div className="space-y-2.5">
              {data.consumables.map((c) => {
                const left = consumableDaysRemaining(c);
                const pct = Math.min(100, Math.max(0, Math.round((left / Math.max(1, c.cycleDays)) * 100)));
                return (
                  <div key={c.id} className="fg-compact-card space-y-2">
                    <div className="flex items-center justify-between gap-2">
                      <div className="flex items-center gap-2.5 min-w-0">
                        <SFSymbol name={c.iconName} size={17} />
                        <div className="min-w-0">
                          <div className="truncate text-[14px] font-bold">{c.name}</div>
                          <div className="text-[11px]" style={{ color: "var(--app-text-secondary)" }}>
                            周期 {c.cycleDays} 天 · 已更换 {c.replacedCount} 次
                          </div>
                        </div>
                      </div>
                      <ExpiryPillBadge text={consumableBadgeText(c)} urgency={consumableUrgency(c)} />
                    </div>
                    <div className="h-1.5 w-full overflow-hidden rounded-full" style={{ backgroundColor: "var(--app-surface-secondary)" }}>
                      <div className="h-full rounded-full" style={{ width: `${pct}%`, backgroundColor: "var(--app-accent)" }} />
                    </div>
                    <div className="flex items-center justify-end gap-1.5">
                      {c.historyDatesMs.length > 0 && (
                        <button
                          type="button"
                          onClick={() => undoConsumableReplace(c.id)}
                          className="fg-btn-surface inline-flex items-center gap-1 px-2.5 py-1 text-[11px] cursor-pointer"
                        >
                          <RotateCcw size={11} />
                          <span>撤销</span>
                        </button>
                      )}
                      <button
                        type="button"
                        onClick={() => markConsumableReplaced(c.id)}
                        className="fg-btn-soft px-3 py-1 text-[11px] font-semibold cursor-pointer"
                      >
                        已更换，重计周期
                      </button>
                      <button
                        type="button"
                        onClick={() => deleteConsumable(c.id)}
                        className="p-1 text-[var(--status-urgent)] cursor-pointer"
                      >
                        <Trash2 size={13} />
                      </button>
                    </div>
                  </div>
                );
              })}
            </div>
          )}

          {/* Presets */}
          <section className="fg-secondary-card space-y-2">
            <div className="text-[12px] font-bold" style={{ color: "var(--app-text-secondary)" }}>常用预设一键添加</div>
            <div className="flex flex-wrap gap-1.5">
              {CONSUMABLE_PRESETS.map((p) => (
                <button
                  key={p.name}
                  type="button"
                  onClick={() => {
                    const now = Date.now();
                    upsertConsumable({
                      id: makeId(),
                      name: p.name,
                      category: p.category,
                      iconName: p.iconName,
                      cycleDays: p.cycleDays,
                      lastReplacedAtMs: now,
                      remindLeadDays: p.remindLeadDays,
                      reminderEnabled: true,
                      replacedCount: 0,
                      historyDatesMs: [],
                      notes: p.noteHint,
                      updatedAtMs: now,
                    });
                  }}
                  className="fg-btn-surface px-3 py-1.5 text-[12px] font-medium cursor-pointer"
                >
                  + {p.name} ({p.cycleDays}天)
                </button>
              ))}
            </div>
          </section>

          {/* Custom Add */}
          <section className="fg-secondary-card space-y-2.5">
            <div className="text-[12px] font-bold" style={{ color: "var(--app-text-secondary)" }}>自定义耗材</div>
            <div className="grid grid-cols-12 gap-2">
              <input
                type="text"
                placeholder="耗材名称"
                value={cName}
                onChange={(e) => setCName(e.target.value)}
                className="col-span-6 rounded-[10px] px-3 py-2 text-[13px] outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)" }}
              />
              <input
                type="number"
                placeholder="周期天"
                value={cCycle}
                onChange={(e) => setCCycle(e.target.value)}
                className="col-span-3 rounded-[10px] px-2.5 py-2 text-[13px] tabular-nums outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)" }}
              />
              <input
                type="number"
                placeholder="提前天"
                value={cLead}
                onChange={(e) => setCLead(e.target.value)}
                className="col-span-3 rounded-[10px] px-2.5 py-2 text-[13px] tabular-nums outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)" }}
              />
            </div>
            <div className="flex items-center justify-between gap-2">
              <select
                value={cCat}
                onChange={(e) => setCCat(e.target.value as ConsumableCategory)}
                className="rounded-[10px] px-3 py-1.5 text-[12px] outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)" }}
              >
                {(Object.keys(CONSUMABLE_CATEGORY_META) as ConsumableCategory[]).map((k) => (
                  <option key={k} value={k}>{CONSUMABLE_CATEGORY_META[k].title}</option>
                ))}
              </select>
              <button type="button" onClick={addConsumable} className="fg-btn-accent px-4 py-1.5 text-[12px] font-semibold cursor-pointer">
                添加倒计时
              </button>
            </div>
          </section>
        </div>
      </ModalSheet>

      {/* Cloud AI Service Config */}
      <ModalSheet
        open={sheet === "ai"}
        onClose={() => setSheet(null)}
        title="云端 AI 服务配置"
        subtitle="与手机端 AI 模型配置一致，密钥使用 AES-256-GCM 加密保存在你的 Cloudflare D1 中"
        footer={
          <div className="flex flex-wrap items-center justify-between gap-2">
            <div className="flex items-center gap-2">
              {aiConfig?.hasApiKey && (
                <button
                  type="button"
                  disabled={aiSaving || aiTesting}
                  onClick={() => void clearAIKey()}
                  className="rounded-full px-3 py-2 text-[12px] font-semibold cursor-pointer"
                  style={{ backgroundColor: "var(--status-urgent-soft)", color: "var(--status-urgent)" }}
                >
                  清除密钥
                </button>
              )}
            </div>
            <div className="flex items-center gap-2">
              <button
                type="button"
                disabled={aiSaving || aiTesting}
                onClick={() => void saveAIConfig(false)}
                className="fg-btn-surface inline-flex items-center gap-1.5 px-4 py-2 text-[13px] font-semibold cursor-pointer"
              >
                {aiSaving && <Loader2 size={14} className="animate-spin" />}
                <span>仅保存</span>
              </button>
              <button
                type="button"
                disabled={aiSaving || aiTesting || (!aiApiKey.trim() && !aiConfig?.hasApiKey)}
                onClick={() => void testAI()}
                className="fg-btn-accent inline-flex items-center gap-1.5 px-4 py-2 text-[13px] font-semibold cursor-pointer"
              >
                {aiTesting ? <Loader2 size={14} className="animate-spin" /> : <Sparkles size={14} />}
                <span>保存并测试连接</span>
              </button>
            </div>
          </div>
        }
      >
        <div className="space-y-3">
          {aiStatus && (
            <div
              className="rounded-[12px] px-3.5 py-2 text-[12px] font-medium"
              style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}
            >
              {aiStatus}
            </div>
          )}
          <div className="flex flex-wrap gap-1.5">
            {[
              { title: "OpenAI", url: "https://api.openai.com/v1", model: "gpt-4o-mini" },
              { title: "DeepSeek", url: "https://api.deepseek.com/v1", model: "deepseek-chat" },
              { title: "通义兼容", url: "https://dashscope.aliyuncs.com/compatible-mode/v1", model: "qwen-vl-max" },
              { title: "硅基流动", url: "https://api.siliconflow.cn/v1", model: "Qwen/Qwen2.5-VL-72B-Instruct" },
            ].map((p) => (
              <button
                key={p.title}
                type="button"
                onClick={() => {
                  setAiBaseURL(p.url);
                  setAiTextModel(p.model);
                  if (aiReuseModel) setAiVisionModel(p.model);
                }}
                className="fg-btn-surface px-3 py-1 text-[12px] font-medium cursor-pointer"
              >
                {p.title}
              </button>
            ))}
          </div>
          <div>
            <label className="mb-1 block text-[11px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>OpenAI 兼容接口地址 (Base URL)</label>
            <input
              type="url"
              value={aiBaseURL}
              onChange={(e) => setAiBaseURL(e.target.value)}
              placeholder="https://api.openai.com/v1"
              className="w-full rounded-[12px] px-3 py-2 text-[13px] outline-none"
              style={{ backgroundColor: "var(--app-surface)" }}
            />
          </div>
          <div>
            <label className="mb-1 block text-[11px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>
              API Key {aiConfig?.hasApiKey ? `（当前已存 ${aiConfig.apiKeyMask}，留空则保持不变）` : ""}
            </label>
            <input
              type="password"
              value={aiApiKey}
              onChange={(e) => setAiApiKey(e.target.value)}
              placeholder={aiConfig?.hasApiKey ? "输入新密钥覆盖，或留空保持现有密钥" : "sk-..."}
              className="w-full rounded-[12px] px-3 py-2 text-[13px] outline-none"
              style={{ backgroundColor: "var(--app-surface)" }}
            />
          </div>
          <div className="grid grid-cols-2 gap-2.5">
            <div>
              <label className="mb-1 block text-[11px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>文本模型</label>
              <input
                type="text"
                value={aiTextModel}
                onChange={(e) => setAiTextModel(e.target.value)}
                className="w-full rounded-[12px] px-3 py-2 text-[13px] outline-none"
                style={{ backgroundColor: "var(--app-surface)" }}
              />
            </div>
            <div>
              <label className="mb-1 block text-[11px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>多模态视觉模型</label>
              <input
                type="text"
                disabled={aiReuseModel}
                value={aiReuseModel ? aiTextModel : aiVisionModel}
                onChange={(e) => setAiVisionModel(e.target.value)}
                className="w-full rounded-[12px] px-3 py-2 text-[13px] outline-none disabled:opacity-50"
                style={{ backgroundColor: "var(--app-surface)" }}
              />
            </div>
          </div>
          <label className="inline-flex items-center gap-2 text-[13px] cursor-pointer">
            <input
              type="checkbox"
              checked={aiReuseModel}
              onChange={(e) => setAiReuseModel(e.target.checked)}
              className="h-4 w-4 accent-[var(--app-accent)]"
            />
            <span>视觉识图复用文本模型</span>
          </label>
        </div>
      </ModalSheet>

      {/* Barcode Sources Config */}
      <ModalSheet
        open={sheet === "barcode"}
        onClose={() => setSheet(null)}
        title="云端条码商品库配置"
        footer={
          <div className="flex justify-end">
            <button type="button" onClick={() => void saveBarcodeConfig()} className="fg-btn-accent px-5 py-2 text-[13px] font-semibold cursor-pointer">
              保存配置
            </button>
          </div>
        }
      >
        <div className="space-y-3">
          {barcodeMsg && (
            <div className="rounded-[12px] px-3.5 py-2 text-[12px] font-medium" style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}>
              {barcodeMsg}
            </div>
          )}
          <div className="fg-secondary-card space-y-2.5">
            <div className="text-[13px] font-bold">RollTools / MXNZP 国内商品库（可选）</div>
            <input
              type="text"
              placeholder="App ID"
              value={mxAppId}
              onChange={(e) => setMxAppId(e.target.value)}
              className="w-full rounded-[10px] px-3 py-2 text-[13px] outline-none"
              style={{ backgroundColor: "var(--app-surface-secondary)" }}
            />
            <input
              type="password"
              placeholder={barcodeConfig?.hasMxnzpSecret ? "已配置 Secret（留空保持不变）" : "App Secret"}
              value={mxSecret}
              onChange={(e) => setMxSecret(e.target.value)}
              className="w-full rounded-[10px] px-3 py-2 text-[13px] outline-none"
              style={{ backgroundColor: "var(--app-surface-secondary)" }}
            />
          </div>
          <div className="fg-secondary-card space-y-2.5">
            <div className="text-[13px] font-bold">自定义条码接口（使用 &#123;barcode&#125; 占位）</div>
            <input
              type="url"
              placeholder="https://example.com/barcode/{barcode}"
              value={customUrl}
              onChange={(e) => setCustomUrl(e.target.value)}
              className="w-full rounded-[10px] px-3 py-2 text-[13px] outline-none"
              style={{ backgroundColor: "var(--app-surface-secondary)" }}
            />
            <input
              type="password"
              placeholder={barcodeConfig?.hasCustomAuthHeader ? "已配置 Authorization（留空保持不变）" : "Authorization Header（可选）"}
              value={customAuth}
              onChange={(e) => setCustomAuth(e.target.value)}
              className="w-full rounded-[10px] px-3 py-2 text-[13px] outline-none"
              style={{ backgroundColor: "var(--app-surface-secondary)" }}
            />
          </div>
          <div className="fg-secondary-card space-y-2">
            <label className="flex items-center justify-between text-[13px] cursor-pointer">
              <span>Open Food Facts 中国站</span>
              <input type="checkbox" checked={offCN} onChange={(e) => setOffCN(e.target.checked)} className="h-4 w-4 accent-[var(--app-accent)]" />
            </label>
            <label className="flex items-center justify-between text-[13px] cursor-pointer">
              <span>Open Food Facts 全球站</span>
              <input type="checkbox" checked={offGlobal} onChange={(e) => setOffGlobal(e.target.checked)} className="h-4 w-4 accent-[var(--app-accent)]" />
            </label>
            <label className="flex items-center justify-between text-[13px] cursor-pointer">
              <span>UPCitemdb 兜底库</span>
              <input type="checkbox" checked={upcDB} onChange={(e) => setUpcDB(e.target.checked)} className="h-4 w-4 accent-[var(--app-accent)]" />
            </label>
          </div>
        </div>
      </ModalSheet>

      {/* Ingredient Alias Sheet */}
      <ModalSheet open={sheet === "aliases"} onClose={() => setSheet(null)} title="食材同义词映射">
        <div className="space-y-4">
          <div className="fg-secondary-card flex flex-wrap gap-2">
            <input
              type="text"
              placeholder="菜谱写法，如：五花肉"
              value={aliasRecipeTerm}
              onChange={(e) => setAliasRecipeTerm(e.target.value)}
              className="min-w-[120px] flex-1 rounded-[10px] px-3 py-2 text-[13px] outline-none"
              style={{ backgroundColor: "var(--app-surface-secondary)" }}
            />
            <input
              type="text"
              placeholder="库存名称，如：黑猪肋条"
              value={aliasInvTerm}
              onChange={(e) => setAliasInvTerm(e.target.value)}
              className="min-w-[120px] flex-1 rounded-[10px] px-3 py-2 text-[13px] outline-none"
              style={{ backgroundColor: "var(--app-surface-secondary)" }}
            />
            <button
              type="button"
              onClick={() => {
                if (addIngredientAlias(aliasRecipeTerm, aliasInvTerm)) {
                  setAliasRecipeTerm("");
                  setAliasInvTerm("");
                }
              }}
              className="fg-btn-accent px-4 py-2 text-[12px] font-semibold cursor-pointer"
            >
              绑定
            </button>
          </div>

          {data.aliases.length === 0 ? (
            <div className="py-6 text-center text-[13px]" style={{ color: "var(--app-text-secondary)" }}>
              尚未添加自定义同义词，也可在「选菜查缺」中点击「其实冰箱里有」一键绑定。
            </div>
          ) : (
            <div className="space-y-2">
              {data.aliases.map((a) => (
                <div key={a.id} className="fg-compact-card flex items-center justify-between">
                  <div className="text-[13px] font-semibold">
                    {a.recipeTerm} <span className="mx-1 opacity-50">↔</span> {a.inventoryTerm}
                  </div>
                  <button
                    type="button"
                    onClick={() => deleteIngredientAlias(a.id)}
                    className="text-[var(--status-urgent)] p-1 cursor-pointer"
                  >
                    <Trash2 size={14} />
                  </button>
                </div>
              ))}
            </div>
          )}
        </div>
      </ModalSheet>

      <NutritionGoalSheet open={sheet === "goals"} onClose={() => setSheet(null)} />
    </div>
  );
}
