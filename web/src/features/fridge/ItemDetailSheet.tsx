import React from "react";
import { CheckCircle2, Edit3, Minus, Plus, Trash2 } from "lucide-react";
import {
  ExpiryPillBadge,
  formatShortDate,
  FuzzyLevelBar,
  IngredientCoverView,
  MacroMetricChip,
  ModalSheet,
  SelectableCapsuleChip,
} from "../../components/CommonUI";
import { useFreshGrid } from "../../data/store";
import { expiryBadgeText, urgencyForExpiry } from "../../domain/shelfLifeCalculator";
import {
  FOOD_GROUP_META,
  formatInventoryAmount,
  FUZZY_META,
  FuzzyRemainingLevel,
  InventoryItem,
  UNIT_META,
} from "../../domain/types";

export function ItemDetailSheet({
  item,
  onClose,
  onEdit,
}: {
  item: InventoryItem | null;
  onClose: () => void;
  onEdit: (item: InventoryItem) => void;
}) {
  const { data, saveItem, markItemConsumed, markItemDiscarded } = useFreshGrid();
  if (!item) return null;

  const zone = data.zones.find((z) => z.id === item.zoneId);
  const urgency = urgencyForExpiry(item.expiryAtMs);
  const step = UNIT_META[item.unitRaw]?.step ?? 1;

  const adjustExact = (delta: number) => {
    const nextQty = Math.max(0, Math.round((item.quantity + delta) * 10) / 10);
    if (nextQty <= 0) {
      markItemConsumed(item.id);
      onClose();
      return;
    }
    saveItem({ ...item, quantity: nextQty });
  };

  const setFuzzy = (lvl: FuzzyRemainingLevel) => {
    if (lvl === "empty") {
      markItemConsumed(item.id);
      onClose();
      return;
    }
    saveItem({ ...item, fuzzyLevelRaw: lvl });
  };

  return (
    <ModalSheet
      open={Boolean(item)}
      onClose={onClose}
      title={item.name}
      subtitle={`${zone ? zone.name : "未分配温区"} · ${FOOD_GROUP_META[item.foodGroupRaw]?.title ?? "食材"}`}
      headerRight={
        <button
          type="button"
          onClick={() => onEdit(item)}
          className="fg-btn-soft inline-flex items-center gap-1 px-3 py-1.5 text-[12px] font-semibold cursor-pointer"
        >
          <Edit3 size={13} />
          <span>编辑</span>
        </button>
      }
      footer={
        <div className="grid grid-cols-2 gap-2.5">
          <button
            type="button"
            onClick={() => {
              markItemDiscarded(item.id);
              onClose();
            }}
            className="inline-flex items-center justify-center gap-1.5 rounded-full py-2.5 text-[14px] font-semibold cursor-pointer"
            style={{ backgroundColor: "var(--status-urgent-soft)", color: "var(--status-urgent)" }}
          >
            <Trash2 size={15} />
            <span>标记丢弃</span>
          </button>
          <button
            type="button"
            onClick={() => {
              markItemConsumed(item.id);
              onClose();
            }}
            className="fg-btn-accent inline-flex items-center justify-center gap-1.5 py-2.5 text-[14px] font-semibold cursor-pointer"
          >
            <CheckCircle2 size={15} />
            <span>已用完</span>
          </button>
        </div>
      }
    >
      <div className="space-y-4">
        <div className="fg-secondary-card flex items-center gap-4">
          <IngredientCoverView item={item} size={64} />
          <div className="min-w-0 flex-1 space-y-1">
            <div className="flex flex-wrap items-center gap-2">
              <span className="text-[18px] font-bold" style={{ color: "var(--app-text-primary)" }}>
                {formatInventoryAmount(item)}
              </span>
              <ExpiryPillBadge text={expiryBadgeText(item.expiryAtMs)} urgency={urgency} />
              {item.isOpened && (
                <span
                  className="rounded-full px-2 py-0.5 text-[11px] font-semibold"
                  style={{ backgroundColor: "var(--status-soon-soft)", color: "var(--status-soon)" }}
                >
                  已开封
                </span>
              )}
            </div>
            <div className="text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
              入库 {formatShortDate(item.addedAtMs)} · 到期 {formatShortDate(item.expiryAtMs)}
            </div>
            {item.brand && (
              <div className="text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
                品牌：{item.brand}
              </div>
            )}
          </div>
        </div>

        {/* Quick Quantity Adjustment */}
        <section className="fg-secondary-card space-y-3">
          <div className="text-[13px] font-bold">快速调整余量</div>
          {item.measureModeRaw === "exact" && (
            <div className="flex items-center justify-between gap-3">
              <button
                type="button"
                onClick={() => adjustExact(-step)}
                className="fg-btn-surface flex h-10 w-10 items-center justify-center cursor-pointer"
              >
                <Minus size={18} />
              </button>
              <div className="text-center">
                <div className="text-[22px] font-bold tabular-nums">{formatInventoryAmount(item)}</div>
                <div className="text-[11px]" style={{ color: "var(--app-text-secondary)" }}>
                  每次步进 {step}
                  {UNIT_META[item.unitRaw].symbol}
                </div>
              </div>
              <button
                type="button"
                onClick={() => adjustExact(step)}
                className="fg-btn-surface flex h-10 w-10 items-center justify-center cursor-pointer"
              >
                <Plus size={18} />
              </button>
            </div>
          )}

          {item.measureModeRaw === "fuzzyLevel" && (
            <div className="flex items-center justify-between gap-2">
              <FuzzyLevelBar level={item.fuzzyLevelRaw} />
              <div className="flex gap-1.5">
                {(["full", "half", "low"] as FuzzyRemainingLevel[]).map((lvl) => (
                  <SelectableCapsuleChip
                    key={lvl}
                    title={FUZZY_META[lvl].title}
                    selected={item.fuzzyLevelRaw === lvl}
                    onClick={() => setFuzzy(lvl)}
                  />
                ))}
              </div>
            </div>
          )}

          {item.measureModeRaw === "percentage" && (
            <div className="space-y-2">
              <input
                type="range"
                min={0}
                max={100}
                step={5}
                value={item.remainingPercent}
                onChange={(e) => saveItem({ ...item, remainingPercent: Number(e.target.value) })}
                className="w-full accent-[var(--app-accent)]"
              />
              <div className="flex justify-between text-[12px] tabular-nums" style={{ color: "var(--app-text-secondary)" }}>
                <span>0%</span>
                <span className="font-bold" style={{ color: "var(--app-accent)" }}>
                  当前 {item.remainingPercent}%
                </span>
                <span>100%</span>
              </div>
            </div>
          )}
        </section>

        {/* Nutrition & Notes */}
        {(item.kcal > 0 || item.proteinG > 0 || item.carbsG > 0 || item.fatG > 0) && (
          <section className="fg-secondary-card space-y-2.5">
            <div className="text-[13px] font-bold">营养参考（每 100g/份）</div>
            <div className="grid grid-cols-4 gap-2">
              <MacroMetricChip label="热量" value={item.kcal} unit="kcal" color="var(--app-accent)" />
              <MacroMetricChip label="蛋白" value={item.proteinG} unit="g" color="var(--zone-chilled)" />
              <MacroMetricChip label="碳水" value={item.carbsG} unit="g" color="var(--status-soon)" />
              <MacroMetricChip label="脂肪" value={item.fatG} unit="g" color="var(--status-urgent)" />
            </div>
          </section>
        )}

        {(item.notes || item.totalPrice || item.barcode) && (
          <section className="fg-secondary-card space-y-1.5 text-[13px]">
            {item.totalPrice != null && (
              <div className="flex justify-between">
                <span style={{ color: "var(--app-text-secondary)" }}>购入价格</span>
                <span className="font-semibold tabular-nums">¥{item.totalPrice.toFixed(1)}</span>
              </div>
            )}
            {item.barcode && (
              <div className="flex justify-between">
                <span style={{ color: "var(--app-text-secondary)" }}>商品条码</span>
                <span className="font-mono text-[12px]">{item.barcode}</span>
              </div>
            )}
            {item.notes && (
              <div className="pt-1" style={{ color: "var(--app-text-secondary)" }}>
                {item.notes}
              </div>
            )}
          </section>
        )}
      </div>
    </ModalSheet>
  );
}
