import React, { useEffect, useMemo, useState } from "react";
import { Camera, ClipboardPaste, Loader2, Sparkles, Trash2 } from "lucide-react";
import {
  dateInputValueFromMs,
  IngredientCoverView,
  ModalSheet,
  msFromDateInputValue,
  SelectableCapsuleChip,
} from "../../components/CommonUI";
import { webAIService } from "../../data/aiClient";
import { uploadCompressedCover } from "../../data/mediaUpload";
import { SHELF_LIFE_RULES } from "../../data/seedBootstrap";
import { useFreshGrid } from "../../data/store";
import {
  searchShelfLifeSuggestions,
  suggestedExpiryMs,
  suggestedShelfDays,
} from "../../domain/shelfLifeCalculator";
import {
  BowlTemplate,
  CoverStyle,
  FOOD_GROUP_META,
  FoodCategoryGroup,
  FUZZY_META,
  FuzzyRemainingLevel,
  InventoryItem,
  makeId,
  MeasureMode,
  MeasurementUnit,
  NutritionBasis,
  parseFlexibleUnit,
  ShelfLifeRule,
  UNIT_META,
  ZONE_TYPE_META,
} from "../../domain/types";

const COVER_STYLES: Array<{ id: CoverStyle; label: string }> = [
  { id: "symbol", label: "图标" },
  { id: "circlePhoto", label: "圆形实拍" },
  { id: "cutoutCircle", label: "白底抠图" },
  { id: "cutoutBowl", label: "装碗展示" },
];

const BOWL_TEMPLATES: Array<{ id: BowlTemplate; label: string }> = [
  { id: "ceramic_white", label: "白瓷碗" },
  { id: "matte_stone", label: "哑光石碗" },
  { id: "warm_wood", label: "原木碗" },
  { id: "clear_glass", label: "玻璃碗" },
];

export interface ItemEditorPrefill {
  name?: string;
  brand?: string | null;
  categoryTag?: string;
  foodGroup?: FoodCategoryGroup;
  zoneId?: string | null;
  quantity?: number;
  unit?: MeasurementUnit;
  kcal?: number;
  proteinG?: number;
  carbsG?: number;
  fatG?: number;
  nutritionBasis?: NutritionBasis;
  shelfLifeDays?: number | null;
  barcode?: string | null;
  totalPrice?: number | null;
}

export function ItemEditorSheet({
  open,
  onClose,
  editingItem,
  prefill,
  defaultZoneId,
}: {
  open: boolean;
  onClose: () => void;
  editingItem?: InventoryItem | null;
  prefill?: ItemEditorPrefill | null;
  defaultZoneId?: string | null;
}) {
  const { data, saveItem, deleteItem, aiConfig, openCloudAISettings } = useFreshGrid();
  const activeZones = useMemo(
    () => data.zones.filter((z) => !z.isArchived).sort((a, b) => a.sortOrder - b.sortOrder),
    [data.zones],
  );

  const [name, setName] = useState("");
  const [brand, setBrand] = useState("");
  const [foodGroup, setFoodGroup] = useState<FoodCategoryGroup>("vegetable");
  const [categoryTag, setCategoryTag] = useState("other");
  const [zoneId, setZoneId] = useState<string>("");
  const [measureMode, setMeasureMode] = useState<MeasureMode>("exact");
  const [quantity, setQuantity] = useState<string>("1");
  const [unit, setUnit] = useState<MeasurementUnit>("g");
  const [fuzzyLevel, setFuzzyLevel] = useState<FuzzyRemainingLevel>("full");
  const [remainingPercent, setRemainingPercent] = useState<number>(100);
  const [isOpened, setIsOpened] = useState(false);
  const [expiryDateStr, setExpiryDateStr] = useState("");
  const [expiryManual, setExpiryManual] = useState(false);
  const [nutritionBasis, setNutritionBasis] = useState<NutritionBasis>("per100g");
  const [kcal, setKcal] = useState("0");
  const [proteinG, setProteinG] = useState("0");
  const [carbsG, setCarbsG] = useState("0");
  const [fatG, setFatG] = useState("0");
  const [totalPrice, setTotalPrice] = useState("");
  const [barcode, setBarcode] = useState("");
  const [notes, setNotes] = useState("");
  const [coverFileName, setCoverFileName] = useState<string | null>(null);
  const [coverStyle, setCoverStyle] = useState<CoverStyle>("symbol");
  const [bowlTemplate, setBowlTemplate] = useState<BowlTemplate>("ceramic_white");
  const [showSuggestions, setShowSuggestions] = useState(false);
  const [uploadingCover, setUploadingCover] = useState(false);
  const [estimatingAI, setEstimatingAI] = useState(false);
  const [statusMsg, setStatusMsg] = useState<string | null>(null);

  useEffect(() => {
    if (!open) return;
    setStatusMsg(null);
    const fallbackZone = defaultZoneId || activeZones[0]?.id || "";
    if (editingItem) {
      setName(editingItem.name);
      setBrand(editingItem.brand ?? "");
      setFoodGroup(editingItem.foodGroupRaw);
      setCategoryTag(editingItem.categoryTag);
      setZoneId(editingItem.zoneId ?? fallbackZone);
      setMeasureMode(editingItem.measureModeRaw);
      setQuantity(String(editingItem.quantity));
      setUnit(editingItem.unitRaw);
      setFuzzyLevel(editingItem.fuzzyLevelRaw);
      setRemainingPercent(editingItem.remainingPercent);
      setIsOpened(editingItem.isOpened);
      setExpiryDateStr(dateInputValueFromMs(editingItem.expiryAtMs));
      setExpiryManual(true);
      setNutritionBasis(editingItem.nutritionBasisRaw);
      setKcal(String(Math.round(editingItem.kcal)));
      setProteinG(String(Math.round(editingItem.proteinG * 10) / 10));
      setCarbsG(String(Math.round(editingItem.carbsG * 10) / 10));
      setFatG(String(Math.round(editingItem.fatG * 10) / 10));
      setTotalPrice(editingItem.totalPrice != null ? String(editingItem.totalPrice) : "");
      setBarcode(editingItem.barcode ?? "");
      setNotes(editingItem.notes);
      setCoverFileName(editingItem.coverFileName);
      setCoverStyle(editingItem.coverStyleRaw);
      setBowlTemplate(editingItem.bowlTemplateId ?? "ceramic_white");
    } else {
      const p = prefill ?? {};
      const fg = p.foodGroup ?? "vegetable";
      setName(p.name ?? "");
      setBrand(p.brand ?? "");
      setFoodGroup(fg);
      setCategoryTag(p.categoryTag ?? "other");
      const suggestedZoneType = FOOD_GROUP_META[fg].suggestedZone;
      const matchedZone = activeZones.find((z) => z.zoneTypeRaw === suggestedZoneType)?.id ?? fallbackZone;
      setZoneId(p.zoneId ?? defaultZoneId ?? matchedZone);
      setMeasureMode("exact");
      setQuantity(String(p.quantity ?? 200));
      setUnit(p.unit ?? "g");
      setFuzzyLevel("full");
      setRemainingPercent(100);
      setIsOpened(false);
      setExpiryManual(Boolean(p.shelfLifeDays));
      setExpiryDateStr(
        dateInputValueFromMs(suggestedExpiryMs(p.shelfLifeDays ?? 5)),
      );
      setNutritionBasis(p.nutritionBasis ?? "per100g");
      setKcal(String(Math.round(p.kcal ?? 0)));
      setProteinG(String(p.proteinG ?? 0));
      setCarbsG(String(p.carbsG ?? 0));
      setFatG(String(p.fatG ?? 0));
      setTotalPrice(p.totalPrice != null ? String(p.totalPrice) : "");
      setBarcode(p.barcode ?? "");
      setNotes("");
      setCoverFileName(null);
      setCoverStyle("symbol");
      setBowlTemplate("ceramic_white");
    }
  }, [open, editingItem, prefill, defaultZoneId, activeZones]);

  const selectedZone = useMemo(
    () => activeZones.find((z) => z.id === zoneId) ?? activeZones[0] ?? null,
    [activeZones, zoneId],
  );

  // Recalculate auto expiry when name/zone/opened changes and user hasn't manually overridden date
  useEffect(() => {
    if (!open || expiryManual || !name.trim() || !selectedZone) return;
    const itemKind = FOOD_GROUP_META[foodGroup].itemKind;
    const { days } = suggestedShelfDays(
      name,
      itemKind,
      selectedZone.zoneTypeRaw,
      isOpened,
      SHELF_LIFE_RULES,
      categoryTag,
    );
    setExpiryDateStr(dateInputValueFromMs(suggestedExpiryMs(days)));
  }, [open, name, foodGroup, categoryTag, selectedZone, isOpened, expiryManual]);

  const suggestions = useMemo(
    () => (showSuggestions && name.trim().length > 0 ? searchShelfLifeSuggestions(name, SHELF_LIFE_RULES, 6) : []),
    [showSuggestions, name],
  );

  const applyRuleSuggestion = (rule: ShelfLifeRule) => {
    setName(rule.displayName);
    setCategoryTag(rule.categoryTag);
    if (rule.foodGroup && rule.foodGroup in FOOD_GROUP_META) {
      const fg = rule.foodGroup as FoodCategoryGroup;
      setFoodGroup(fg);
      if (!editingItem && !defaultZoneId) {
        const z = activeZones.find((item) => item.zoneTypeRaw === FOOD_GROUP_META[fg].suggestedZone);
        if (z) setZoneId(z.id);
      }
    }
    if (rule.defaultUnitHint) {
      setUnit(parseFlexibleUnit(rule.defaultUnitHint));
    }
    if (rule.defaultKcalPer100g != null) {
      setKcal(String(Math.round(rule.defaultKcalPer100g)));
      setProteinG(String(rule.defaultProteinPer100g ?? 0));
      setCarbsG(String(rule.defaultCarbsPer100g ?? 0));
      setFatG(String(rule.defaultFatPer100g ?? 0));
      setNutritionBasis("per100g");
    }
    setExpiryManual(false);
    setShowSuggestions(false);
  };

  const handleCoverBlob = async (blob: Blob) => {
    setUploadingCover(true);
    setStatusMsg(null);
    try {
      const fileName = await uploadCompressedCover(blob);
      setCoverFileName(fileName);
      if (coverStyle === "symbol") setCoverStyle("circlePhoto");
    } catch (err) {
      setStatusMsg(err instanceof Error ? err.message : "封面上传失败");
    } finally {
      setUploadingCover(false);
    }
  };

  const handlePasteCover = async () => {
    try {
      const items = await navigator.clipboard.read();
      for (const item of items) {
        const imgType = item.types.find((t) => t.startsWith("image/"));
        if (imgType) {
          const blob = await item.getType(imgType);
          await handleCoverBlob(blob);
          return;
        }
      }
      setStatusMsg("剪贴板里没有图片");
    } catch {
      setStatusMsg("浏览器未授权读取剪贴板，请直接选择本地图片或按 Ctrl+V");
    }
  };

  const handleAIEstimate = async () => {
    if (!name.trim()) return;
    setEstimatingAI(true);
    setStatusMsg(null);
    try {
      const res = await webAIService.estimateFoodNutrition(
        name.trim(),
        foodGroup,
        selectedZone?.zoneTypeRaw ?? "chilled",
        isOpened,
      );
      setKcal(String(res.kcal));
      setProteinG(String(res.proteinG));
      setCarbsG(String(res.carbsG));
      setFatG(String(res.fatG));
      setNutritionBasis(res.basis);
      if (res.suggestedShelfLifeDays) {
        setExpiryDateStr(dateInputValueFromMs(suggestedExpiryMs(res.suggestedShelfLifeDays)));
      }
      setStatusMsg("已通过云端 AI 补全营养与建议保质期");
    } catch (err) {
      setStatusMsg(err instanceof Error ? err.message : "AI 估算失败");
    } finally {
      setEstimatingAI(false);
    }
  };

  const handleSave = () => {
    const trimmed = name.trim();
    if (!trimmed) {
      setStatusMsg("请填写食材名称");
      return;
    }
    const now = Date.now();
    const expiryMs = msFromDateInputValue(expiryDateStr);
    const itemKind = FOOD_GROUP_META[foodGroup].itemKind;
    const priceNum = totalPrice.trim() ? Number(totalPrice) : null;

    const record: InventoryItem = {
      id: editingItem?.id ?? makeId(),
      name: trimmed,
      brand: brand.trim() || null,
      itemKindRaw: itemKind,
      foodGroupRaw: foodGroup,
      categoryTag,
      zoneId: zoneId || activeZones[0]?.id || null,
      measureModeRaw: measureMode,
      quantity: Math.max(0, Number(quantity) || 0),
      unitRaw: unit,
      fuzzyLevelRaw: fuzzyLevel,
      remainingPercent,
      isOpened,
      openedAtMs: isOpened ? editingItem?.openedAtMs ?? now : null,
      addedAtMs: editingItem?.addedAtMs ?? now,
      suggestedExpiryAtMs: editingItem?.suggestedExpiryAtMs ?? expiryMs,
      expiryAtMs: expiryMs,
      expirySourceRaw: expiryManual ? "manual" : "ruleTable",
      nutritionBasisRaw: nutritionBasis,
      gramsPerUnit: editingItem?.gramsPerUnit ?? null,
      kcal: Math.max(0, Number(kcal) || 0),
      proteinG: Math.max(0, Number(proteinG) || 0),
      carbsG: Math.max(0, Number(carbsG) || 0),
      fatG: Math.max(0, Number(fatG) || 0),
      unitPrice: editingItem?.unitPrice ?? null,
      totalPrice: priceNum != null && Number.isFinite(priceNum) ? priceNum : null,
      currencyCode: "CNY",
      barcode: barcode.trim() || null,
      coverFileName,
      coverStyleRaw: coverStyle,
      bowlTemplateId: bowlTemplate,
      statusRaw: editingItem?.statusRaw ?? "active",
      notes: notes.trim(),
      updatedAtMs: now,
    };

    saveItem(record, !editingItem);
    onClose();
  };

  const previewItem = {
    name: name || "示例食材",
    foodGroupRaw: foodGroup,
    coverFileName,
    coverStyleRaw: coverStyle,
    bowlTemplateId: bowlTemplate,
  };

  return (
    <ModalSheet
      open={open}
      onClose={onClose}
      title={editingItem ? "编辑食材" : "新增入库食材"}
      subtitle={selectedZone ? `存入 ${selectedZone.name} · ${selectedZone.temperatureLabel}` : undefined}
      footer={
        <div className="flex items-center justify-between gap-3">
          {editingItem ? (
            <button
              type="button"
              onClick={() => {
                deleteItem(editingItem.id);
                onClose();
              }}
              className="inline-flex items-center gap-1.5 rounded-full px-3.5 py-2 text-[13px] font-semibold cursor-pointer"
              style={{ backgroundColor: "var(--status-urgent-soft)", color: "var(--status-urgent)" }}
            >
              <Trash2 size={14} />
              <span>删除</span>
            </button>
          ) : (
            <span className="text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
              保存后自动云端同步
            </span>
          )}
          <div className="flex items-center gap-2">
            <button type="button" onClick={onClose} className="fg-btn-surface px-4 py-2 text-[14px] font-medium cursor-pointer">
              取消
            </button>
            <button type="button" onClick={handleSave} className="fg-btn-accent px-5 py-2 text-[14px] font-semibold cursor-pointer">
              保存入库
            </button>
          </div>
        </div>
      }
    >
      <div
        className="space-y-4"
        onPaste={(e) => {
          const file = Array.from(e.clipboardData.files).find((f) => f.type.startsWith("image/"));
          if (file) {
            e.preventDefault();
            void handleCoverBlob(file);
          }
        }}
      >
        {statusMsg && (
          <div
            className="rounded-[12px] px-3.5 py-2 text-[12px] font-medium"
            style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}
          >
            {statusMsg}
          </div>
        )}

        {/* Basic Info + Autocomplete */}
        <section className="fg-secondary-card space-y-3">
          <div className="flex items-center gap-3.5">
            <IngredientCoverView item={previewItem} size={56} />
            <div className="relative flex-1">
              <label className="mb-1 block text-[11px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>
                食材名称
              </label>
              <input
                type="text"
                value={name}
                onFocus={() => setShowSuggestions(true)}
                onBlur={() => setTimeout(() => setShowSuggestions(false), 180)}
                onChange={(e) => {
                  setName(e.target.value);
                  setShowSuggestions(true);
                }}
                placeholder="例如：鸡胸肉、鲜牛奶、生菜、番茄…"
                className="w-full rounded-[12px] px-3 py-2 text-[15px] font-medium outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }}
              />
              {suggestions.length > 0 && (
                <div
                  className="absolute right-0 left-0 z-20 mt-1 overflow-hidden rounded-[14px] shadow-xl"
                  style={{ backgroundColor: "var(--app-surface)", border: "1px solid var(--app-border-subtle)" }}
                >
                  {suggestions.map((rule) => (
                    <button
                      key={rule.categoryTag}
                      type="button"
                      onMouseDown={() => applyRuleSuggestion(rule)}
                      className="flex w-full items-center justify-between px-3.5 py-2 text-left text-[13px] hover:opacity-80 cursor-pointer"
                      style={{ borderBottom: "1px solid var(--app-border-subtle)", color: "var(--app-text-primary)" }}
                    >
                      <span className="font-medium">{rule.displayName}</span>
                      <span className="text-[11px]" style={{ color: "var(--app-text-secondary)" }}>
                        {rule.defaultKcalPer100g ? `${Math.round(rule.defaultKcalPer100g)} kcal/100g` : "自动套用保质期"}
                      </span>
                    </button>
                  ))}
                </div>
              )}
            </div>
          </div>

          <div className="grid grid-cols-2 gap-2.5">
            <div>
              <label className="mb-1 block text-[11px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>
                食品大类
              </label>
              <select
                value={foodGroup}
                onChange={(e) => setFoodGroup(e.target.value as FoodCategoryGroup)}
                className="w-full rounded-[12px] px-3 py-2 text-[13px] outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }}
              >
                {(Object.keys(FOOD_GROUP_META) as FoodCategoryGroup[]).map((g) => (
                  <option key={g} value={g}>
                    {FOOD_GROUP_META[g].title}
                  </option>
                ))}
              </select>
            </div>
            <div>
              <label className="mb-1 block text-[11px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>
                存放温区
              </label>
              <select
                value={zoneId}
                onChange={(e) => {
                  setZoneId(e.target.value);
                  setExpiryManual(false);
                }}
                className="w-full rounded-[12px] px-3 py-2 text-[13px] outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }}
              >
                {activeZones.map((z) => (
                  <option key={z.id} value={z.id}>
                    {z.name} · {ZONE_TYPE_META[z.zoneTypeRaw].defaultTemp}
                  </option>
                ))}
              </select>
            </div>
          </div>
        </section>

        {/* Quantity & Measure Mode */}
        <section className="fg-secondary-card space-y-3">
          <div className="flex items-center justify-between">
            <span className="text-[13px] font-bold">计量与余量</span>
            <div className="flex gap-1.5">
              {(
                [
                  ["exact", "精确数值"],
                  ["fuzzyLevel", "三档余量"],
                  ["percentage", "百分比"],
                ] as Array<[MeasureMode, string]>
              ).map(([m, label]) => (
                <SelectableCapsuleChip key={m} title={label} selected={measureMode === m} onClick={() => setMeasureMode(m)} />
              ))}
            </div>
          </div>

          {measureMode === "exact" && (
            <div className="grid grid-cols-2 gap-2.5">
              <div>
                <label className="mb-1 block text-[11px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>
                  数量
                </label>
                <input
                  type="number"
                  step="any"
                  value={quantity}
                  onChange={(e) => setQuantity(e.target.value)}
                  className="w-full rounded-[12px] px-3 py-2 text-[15px] font-semibold tabular-nums outline-none"
                  style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }}
                />
              </div>
              <div>
                <label className="mb-1 block text-[11px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>
                  单位
                </label>
                <select
                  value={unit}
                  onChange={(e) => setUnit(e.target.value as MeasurementUnit)}
                  className="w-full rounded-[12px] px-3 py-2 text-[14px] outline-none"
                  style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }}
                >
                  {(Object.keys(UNIT_META) as MeasurementUnit[]).map((u) => (
                    <option key={u} value={u}>
                      {UNIT_META[u].symbol}
                    </option>
                  ))}
                </select>
              </div>
            </div>
          )}

          {measureMode === "fuzzyLevel" && (
            <div className="flex flex-wrap gap-2">
              {(["full", "half", "low"] as FuzzyRemainingLevel[]).map((lvl) => (
                <SelectableCapsuleChip
                  key={lvl}
                  title={FUZZY_META[lvl].title}
                  selected={fuzzyLevel === lvl}
                  onClick={() => setFuzzyLevel(lvl)}
                />
              ))}
            </div>
          )}

          {measureMode === "percentage" && (
            <div className="space-y-1.5">
              <div className="flex justify-between text-[13px] font-semibold tabular-nums">
                <span>剩余比例</span>
                <span style={{ color: "var(--app-accent)" }}>{remainingPercent}%</span>
              </div>
              <input
                type="range"
                min={0}
                max={100}
                step={5}
                value={remainingPercent}
                onChange={(e) => setRemainingPercent(Number(e.target.value))}
                className="w-full accent-[var(--app-accent)]"
              />
            </div>
          )}
        </section>

        {/* Shelf life & Opened state */}
        <section className="fg-secondary-card space-y-3">
          <div className="flex items-center justify-between">
            <span className="text-[13px] font-bold">保质期与开封状态</span>
            <label className="inline-flex items-center gap-2 text-[13px] font-medium cursor-pointer">
              <input
                type="checkbox"
                checked={isOpened}
                onChange={(e) => {
                  setIsOpened(e.target.checked);
                  setExpiryManual(false);
                }}
                className="h-4 w-4 accent-[var(--app-accent)]"
              />
              <span>已开封</span>
            </label>
          </div>
          <div className="grid grid-cols-2 gap-2.5">
            <div>
              <label className="mb-1 block text-[11px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>
                到期日期
              </label>
              <input
                type="date"
                value={expiryDateStr}
                onChange={(e) => {
                  setExpiryDateStr(e.target.value);
                  setExpiryManual(true);
                }}
                className="w-full rounded-[12px] px-3 py-2 text-[13px] outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }}
              />
            </div>
            <div>
              <label className="mb-1 block text-[11px] font-semibold" style={{ color: "var(--app-text-secondary)" }}>
                总价（可选，元）
              </label>
              <input
                type="number"
                step="0.1"
                placeholder="例如 18.5"
                value={totalPrice}
                onChange={(e) => setTotalPrice(e.target.value)}
                className="w-full rounded-[12px] px-3 py-2 text-[13px] tabular-nums outline-none"
                style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }}
              />
            </div>
          </div>
        </section>

        {/* Cover photo upload + 4 styles + 4 bowl templates */}
        <section className="fg-secondary-card space-y-3">
          <div className="flex items-center justify-between">
            <span className="text-[13px] font-bold">封面样式与实拍图</span>
            <div className="flex items-center gap-2">
              <label className="fg-btn-soft inline-flex items-center gap-1.5 px-3 py-1.5 text-[12px] font-semibold cursor-pointer">
                {uploadingCover ? <Loader2 size={13} className="animate-spin" /> : <Camera size={13} />}
                <span>上传图片</span>
                <input
                  type="file"
                  accept="image/*"
                  className="hidden"
                  onChange={(e) => {
                    const f = e.target.files?.[0];
                    if (f) void handleCoverBlob(f);
                  }}
                />
              </label>
              <button
                type="button"
                onClick={() => void handlePasteCover()}
                className="fg-btn-surface inline-flex items-center gap-1 px-2.5 py-1.5 text-[12px] font-medium cursor-pointer"
              >
                <ClipboardPaste size={13} />
                <span>粘贴</span>
              </button>
            </div>
          </div>
          <div className="flex flex-wrap gap-1.5">
            {COVER_STYLES.map((cs) => (
              <SelectableCapsuleChip
                key={cs.id}
                title={cs.label}
                selected={coverStyle === cs.id}
                onClick={() => setCoverStyle(cs.id)}
              />
            ))}
          </div>
          {coverStyle === "cutoutBowl" && (
            <div className="flex flex-wrap gap-1.5 pt-1">
              {BOWL_TEMPLATES.map((b) => (
                <SelectableCapsuleChip
                  key={b.id}
                  title={b.label}
                  selected={bowlTemplate === b.id}
                  onClick={() => setBowlTemplate(b.id)}
                />
              ))}
            </div>
          )}
        </section>

        {/* Nutrition + AI Estimate */}
        <section className="fg-secondary-card space-y-3">
          <div className="flex items-center justify-between">
            <span className="text-[13px] font-bold">营养参数（每 100g/ml）</span>
            {aiConfig?.isConfigured ? (
              <button
                type="button"
                disabled={estimatingAI || !name.trim()}
                onClick={() => void handleAIEstimate()}
                className="fg-btn-soft inline-flex items-center gap-1 px-3 py-1 text-[12px] font-semibold disabled:opacity-45 cursor-pointer"
              >
                {estimatingAI ? <Loader2 size={13} className="animate-spin" /> : <Sparkles size={13} />}
                <span>AI 估算</span>
              </button>
            ) : (
              <button
                type="button"
                onClick={() => {
                  onClose();
                  openCloudAISettings();
                }}
                className="fg-btn-surface inline-flex items-center gap-1 px-3 py-1 text-[11px] font-semibold cursor-pointer"
              >
                <Sparkles size={12} />
                <span>配置云端 AI</span>
              </button>
            )}
          </div>
          <div className="grid grid-cols-4 gap-2">
            {[
              { label: "热量 kcal", val: kcal, set: setKcal },
              { label: "蛋白 g", val: proteinG, set: setProteinG },
              { label: "碳水 g", val: carbsG, set: setCarbsG },
              { label: "脂肪 g", val: fatG, set: setFatG },
            ].map((field) => (
              <div key={field.label}>
                <label className="mb-1 block text-[10px] font-medium" style={{ color: "var(--app-text-secondary)" }}>
                  {field.label}
                </label>
                <input
                  type="number"
                  step="any"
                  value={field.val}
                  onChange={(e) => field.set(e.target.value)}
                  className="w-full rounded-[10px] px-2.5 py-1.5 text-[13px] font-semibold tabular-nums outline-none"
                  style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }}
                />
              </div>
            ))}
          </div>
          <div className="grid grid-cols-2 gap-2.5">
            <input
              type="text"
              placeholder="品牌（可选）"
              value={brand}
              onChange={(e) => setBrand(e.target.value)}
              className="rounded-[10px] px-3 py-2 text-[13px] outline-none"
              style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }}
            />
            <input
              type="text"
              placeholder="条形码（可选）"
              value={barcode}
              onChange={(e) => setBarcode(e.target.value)}
              className="rounded-[10px] px-3 py-2 text-[13px] tabular-nums outline-none"
              style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }}
            />
          </div>
          <textarea
            rows={2}
            placeholder="备注信息（如购买渠道、拆分份数等）"
            value={notes}
            onChange={(e) => setNotes(e.target.value)}
            className="w-full resize-none rounded-[10px] px-3 py-2 text-[13px] outline-none"
            style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }}
          />
        </section>
      </div>
    </ModalSheet>
  );
}
