import React, { useState } from "react";
import { Check, ClipboardPaste, ImagePlus, Loader2, Receipt, Sparkles } from "lucide-react";
import { ModalSheet, SelectableCapsuleChip } from "../../components/CommonUI";
import { RecognizedItemDraft, webAIService } from "../../data/aiClient";
import { fileToCompressedDataUrl } from "../../data/mediaUpload";
import { SHELF_LIFE_RULES } from "../../data/seedBootstrap";
import { useFreshGrid } from "../../data/store";
import { suggestedExpiryMs, suggestedShelfDays } from "../../domain/shelfLifeCalculator";
import {
  FoodCategoryGroup,
  InventoryItem,
  makeId,
  UNIT_META,
  ZONE_TYPE_META,
} from "../../domain/types";

export function AIVisionImportSheet({
  open,
  onClose,
  initialMode = "items",
}: {
  open: boolean;
  onClose: () => void;
  initialMode?: "items" | "receipt";
}) {
  const { data, saveItem, aiConfig, openCloudAISettings } = useFreshGrid();
  const [mode, setMode] = useState<"items" | "receipt">(initialMode);
  const [images, setImages] = useState<string[]>([]);
  const [drafts, setDrafts] = useState<RecognizedItemDraft[]>([]);
  const [analyzing, setAnalyzing] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const activeZones = data.zones.filter((z) => !z.isArchived);

  const addFiles = async (files: FileList | File[]) => {
    setError(null);
    const list = Array.from(files).filter((f) => f.type.startsWith("image/")).slice(0, 4);
    if (list.length === 0) return;
    try {
      const urls = await Promise.all(list.map((f) => fileToCompressedDataUrl(f)));
      setImages((prev) => [...prev, ...urls].slice(0, 4));
    } catch (err) {
      setError(err instanceof Error ? err.message : "图片处理失败");
    }
  };

  const handleAnalyze = async () => {
    if (images.length === 0) return;
    setAnalyzing(true);
    setError(null);
    try {
      const found = await webAIService.recognizeImages(images, mode);
      setDrafts(found);
      if (found.length === 0) setError("未识别到食品条目，请尝试更清晰的照片或小票截图。");
    } catch (err) {
      setError(err instanceof Error ? err.message : "视觉识别失败");
    } finally {
      setAnalyzing(false);
    }
  };

  const handleImportSelected = () => {
    const selected = drafts.filter((d) => d.isSelected);
    const now = Date.now();
    for (const d of selected) {
      const zone =
        activeZones.find((z) => z.zoneTypeRaw === d.suggestedZoneType) ?? activeZones[0] ?? null;
      const { days } = d.suggestedShelfLifeDays
        ? { days: d.suggestedShelfLifeDays }
        : suggestedShelfDays(
            d.name,
            d.itemKind,
            zone?.zoneTypeRaw ?? "chilled",
            false,
            SHELF_LIFE_RULES,
            d.categoryTag,
          );
      const item: InventoryItem = {
        id: makeId(),
        name: d.name,
        brand: d.brand,
        itemKindRaw: d.itemKind,
        foodGroupRaw: (d.itemKind === "condiment"
          ? "condiment"
          : d.itemKind === "instantMeal"
            ? "instantMeal"
            : "other") as FoodCategoryGroup,
        categoryTag: d.categoryTag || "other",
        zoneId: zone?.id ?? null,
        measureModeRaw: "exact",
        quantity: d.quantity,
        unitRaw: d.unit,
        fuzzyLevelRaw: "full",
        remainingPercent: 100,
        isOpened: false,
        openedAtMs: null,
        addedAtMs: now,
        suggestedExpiryAtMs: suggestedExpiryMs(days, now),
        expiryAtMs: suggestedExpiryMs(days, now),
        expirySourceRaw: "aiEstimate",
        nutritionBasisRaw: d.nutritionBasis,
        gramsPerUnit: null,
        kcal: d.kcal,
        proteinG: d.proteinG,
        carbsG: d.carbsG,
        fatG: d.fatG,
        unitPrice: null,
        totalPrice: d.totalPrice,
        currencyCode: "CNY",
        barcode: null,
        coverFileName: null,
        coverStyleRaw: "symbol",
        bowlTemplateId: null,
        statusRaw: "active",
        notes: mode === "receipt" ? "购物小票 AI 识别入库" : "AI 识图入库",
        updatedAtMs: now,
      };
      saveItem(item, true);
    }
    setImages([]);
    setDrafts([]);
    onClose();
  };

  const selectedCount = drafts.filter((d) => d.isSelected).length;

  return (
    <ModalSheet
      open={open}
      onClose={onClose}
      title={mode === "receipt" ? "购物小票 / 订单截图入库" : "AI 识图批量入库"}
      subtitle="支持上传照片或直接按 Ctrl+V 粘贴截图"
      footer={
        drafts.length > 0 ? (
          <div className="flex items-center justify-between">
            <span className="text-[13px]" style={{ color: "var(--app-text-secondary)" }}>
              已勾选 {selectedCount} / {drafts.length} 项
            </span>
            <button
              type="button"
              disabled={selectedCount === 0}
              onClick={handleImportSelected}
              className="fg-btn-accent px-5 py-2 text-[14px] font-semibold cursor-pointer"
            >
              批量存入冰箱
            </button>
          </div>
        ) : undefined
      }
    >
      <div
        className="space-y-4"
        onPaste={(e) => {
          const files = Array.from(e.clipboardData.files);
          if (files.length > 0) {
            e.preventDefault();
            void addFiles(files);
          }
        }}
      >
        <div className="flex gap-2">
          <SelectableCapsuleChip title="拍食材 / 营养表" selected={mode === "items"} onClick={() => setMode("items")} />
          <SelectableCapsuleChip title="购物小票 / 外卖订单" selected={mode === "receipt"} onClick={() => setMode("receipt")} />
        </div>

        {!aiConfig?.isConfigured && (
          <div
            className="flex flex-wrap items-center justify-between gap-2 rounded-[14px] px-3.5 py-2.5 text-[12px]"
            style={{ backgroundColor: "var(--status-soon-soft)", color: "var(--status-soon)" }}
          >
            <span>手机端 API Key 仅存本机钥匙串，请先在云端配置一次 AI 接口密钥。</span>
            <button
              type="button"
              onClick={() => {
                onClose();
                openCloudAISettings();
              }}
              className="fg-btn-accent px-3 py-1 text-[11px] font-semibold cursor-pointer"
            >
              立即配置 AI
            </button>
          </div>
        )}

        <div
          className="flex flex-col items-center justify-center rounded-[20px] border border-dashed p-5 text-center"
          style={{ borderColor: "var(--app-border-subtle)", backgroundColor: "var(--app-surface)" }}
        >
          <div className="mb-3 flex flex-wrap justify-center gap-2">
            <label className="fg-btn-accent inline-flex items-center gap-1.5 px-4 py-2 text-[13px] font-semibold cursor-pointer">
              {mode === "receipt" ? <Receipt size={15} /> : <ImagePlus size={15} />}
              <span>选择图片（最多 4 张）</span>
              <input
                type="file"
                accept="image/*"
                multiple
                className="hidden"
                onChange={(e) => {
                  if (e.target.files) void addFiles(e.target.files);
                }}
              />
            </label>
            <span className="fg-btn-surface inline-flex items-center gap-1.5 px-3.5 py-2 text-[12px]">
              <ClipboardPaste size={14} />
              支持 Ctrl+V 粘贴截图
            </span>
          </div>

          {images.length > 0 && (
            <div className="mt-2 grid w-full grid-cols-4 gap-2">
              {images.map((src, idx) => (
                <div key={idx} className="relative overflow-hidden rounded-[12px] aspect-square bg-black/5">
                  <img src={src} alt="" className="h-full w-full object-cover" />
                  <button
                    type="button"
                    onClick={() => setImages((prev) => prev.filter((_, i) => i !== idx))}
                    className="absolute top-1 right-1 rounded-full bg-black/60 px-1.5 py-0.5 text-[10px] text-white cursor-pointer"
                  >
                    移除
                  </button>
                </div>
              ))}
            </div>
          )}

          {images.length > 0 && (
            <button
              type="button"
              disabled={analyzing || !aiConfig?.isConfigured}
              onClick={() => void handleAnalyze()}
              className="fg-btn-accent mt-4 inline-flex items-center gap-2 px-5 py-2.5 text-[14px] font-semibold cursor-pointer"
            >
              {analyzing ? <Loader2 size={16} className="animate-spin" /> : <Sparkles size={16} />}
              <span>{analyzing ? "正在调用多模态视觉识别…" : "开始 AI 识别"}</span>
            </button>
          )}
        </div>

        {error && (
          <div
            className="rounded-[12px] px-3.5 py-2.5 text-[13px]"
            style={{ backgroundColor: "var(--status-urgent-soft)", color: "var(--status-urgent)" }}
          >
            {error}
          </div>
        )}

        {drafts.length > 0 && (
          <div className="space-y-2">
            {drafts.map((d) => (
              <div
                key={d.id}
                onClick={() =>
                  setDrafts((prev) =>
                    prev.map((x) => (x.id === d.id ? { ...x, isSelected: !x.isSelected } : x)),
                  )
                }
                className="fg-compact-card flex items-center justify-between gap-3 cursor-pointer"
              >
                <div className="flex items-center gap-3">
                  <div
                    className="flex h-5 w-5 items-center justify-center rounded-full"
                    style={
                      d.isSelected
                        ? { backgroundColor: "var(--app-accent)", color: "#ffffff" }
                        : { border: "1.5px solid var(--app-text-tertiary)" }
                    }
                  >
                    {d.isSelected && <Check size={12} strokeWidth={3} />}
                  </div>
                  <div>
                    <div className="text-[14px] font-semibold">{d.name}</div>
                    <div className="text-[11px]" style={{ color: "var(--app-text-secondary)" }}>
                      {d.quantity}
                      {UNIT_META[d.unit]?.symbol ?? d.unit} · {ZONE_TYPE_META[d.suggestedZoneType].title}
                      {d.totalPrice ? ` · ¥${d.totalPrice.toFixed(1)}` : ""}
                    </div>
                  </div>
                </div>
                {d.kcal > 0 && (
                  <span className="text-[11px] font-semibold tabular-nums" style={{ color: "var(--app-accent)" }}>
                    {Math.round(d.kcal)} kcal
                  </span>
                )}
              </div>
            ))}
          </div>
        )}
      </div>
    </ModalSheet>
  );
}
