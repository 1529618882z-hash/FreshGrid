import React, { useMemo, useState } from "react";
import {
  Barcode,
  Camera,
  ChevronRight,
  Hourglass,
  LayoutGrid,
  List,
  Plus,
  Receipt,
  SlidersHorizontal,
  Sparkles,
} from "lucide-react";
import {
  AppEmptyPlaceholder,
  ExpiryPillBadge,
  FuzzyLevelBar,
  IngredientCoverView,
  SelectableCapsuleChip,
  SyncStatusBadge,
} from "../../components/CommonUI";
import { SFSymbol } from "../../components/Icons";
import { useFreshGrid } from "../../data/store";
import {
  consumableBadgeText,
  consumableUrgency,
  daysRemaining,
  expiryBadgeText,
  isConsumableAttentionNeeded,
  urgencyForExpiry,
  urgencyRank,
} from "../../domain/shelfLifeCalculator";
import { formatInventoryAmount, InventoryItem, StorageZone, ZONE_TYPE_META } from "../../domain/types";
import { AIVisionImportSheet } from "./AIVisionImportSheet";
import { BarcodeImportSheet } from "./BarcodeImportSheet";
import { ItemDetailSheet } from "./ItemDetailSheet";
import { ItemEditorPrefill, ItemEditorSheet } from "./ItemEditorSheet";
import { ZoneEditorSheet } from "./ZoneEditorSheet";

type FridgeFilter = "all" | "expired" | "soon";
type DisplayMode = "grid" | "list";

function buildZoneRows(zones: StorageZone[]): StorageZone[][] {
  const rows: StorageZone[][] = [];
  let row: StorageZone[] = [];
  let span = 0;
  for (const z of zones) {
    const s = z.columnSpan >= 2 ? 2 : 1;
    if (span + s > 2 && row.length > 0) {
      rows.push(row);
      row = [];
      span = 0;
    }
    row.push(z);
    span += s;
    if (span >= 2) {
      rows.push(row);
      row = [];
      span = 0;
    }
  }
  if (row.length > 0) rows.push(row);
  return rows;
}

export function FridgeView() {
  const { data, setSelectedTab, syncState, pendingOutboxCount, syncNow } = useFreshGrid();
  const [displayMode, setDisplayMode] = useState<DisplayMode>("grid");
  const [filter, setFilter] = useState<FridgeFilter>("all");
  const [selectedItemId, setSelectedItemId] = useState<string | null>(null);
  const [editorOpen, setEditorOpen] = useState(false);
  const [editingItem, setEditingItem] = useState<InventoryItem | null>(null);
  const [editorPrefill, setEditorPrefill] = useState<ItemEditorPrefill | null>(null);
  const [editorZoneId, setEditorZoneId] = useState<string | null>(null);
  const [zoneSheetOpen, setZoneSheetOpen] = useState(false);
  const [barcodeOpen, setBarcodeOpen] = useState(false);
  const [visionMode, setVisionMode] = useState<"items" | "receipt" | null>(null);
  const [addMenuOpen, setAddMenuOpen] = useState(false);

  const activeZones = useMemo(
    () => data.zones.filter((z) => !z.isArchived).sort((a, b) => a.sortOrder - b.sortOrder),
    [data.zones],
  );

  const activeItems = useMemo(
    () => data.items.filter((i) => i.statusRaw === "active"),
    [data.items],
  );

  const counts = useMemo(() => {
    let expired = 0;
    let soon = 0;
    for (const item of activeItems) {
      const u = urgencyForExpiry(item.expiryAtMs);
      if (u === "expired") expired += 1;
      else if (u === "urgent" || u === "soon") soon += 1;
    }
    const consumablesDue = data.consumables.filter((c) => isConsumableAttentionNeeded(c));
    return { all: activeItems.length, expired, soon, consumablesDue };
  }, [activeItems, data.consumables]);

  const filteredItems = useMemo(() => {
    const list = activeItems.filter((item) => {
      if (filter === "all") return true;
      const u = urgencyForExpiry(item.expiryAtMs);
      if (filter === "expired") return u === "expired";
      return u === "urgent" || u === "soon";
    });
    return [...list].sort((a, b) => {
      const ra = urgencyRank(urgencyForExpiry(a.expiryAtMs));
      const rb = urgencyRank(urgencyForExpiry(b.expiryAtMs));
      if (ra !== rb) return ra - rb;
      const da = daysRemaining(a.expiryAtMs) ?? 9999;
      const db = daysRemaining(b.expiryAtMs) ?? 9999;
      if (da !== db) return da - db;
      return b.updatedAtMs - a.updatedAtMs;
    });
  }, [activeItems, filter]);

  const selectedItem = useMemo(
    () => data.items.find((i) => i.id === selectedItemId) ?? null,
    [data.items, selectedItemId],
  );

  const zoneRows = useMemo(() => buildZoneRows(activeZones), [activeZones]);

  const openNewItem = (zoneId: string | null = null, prefill: ItemEditorPrefill | null = null) => {
    setEditingItem(null);
    setEditorZoneId(zoneId);
    setEditorPrefill(prefill);
    setEditorOpen(true);
    setAddMenuOpen(false);
  };

  return (
    <div className="space-y-4">
      {/* Top Bar */}
      <header className="flex items-center justify-between gap-3">
        <div className="min-w-0">
          <div className="flex items-center gap-2.5">
            <h1 className="text-[26px] font-bold tracking-tight md:text-[28px]">冰箱</h1>
            <span className="md:hidden">
              <SyncStatusBadge
                compact
                state={syncState}
                pendingCount={pendingOutboxCount}
                onSyncNow={() => void syncNow()}
              />
            </span>
          </div>
          <p className="text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
            共 {counts.all} 件在库食材
            {counts.expired > 0 ? ` · ${counts.expired} 件已过期` : ""}
            {counts.soon > 0 ? ` · ${counts.soon} 件临期` : ""}
          </p>
        </div>

        <div className="flex items-center gap-2">
          <div
            className="flex items-center rounded-full p-1"
            style={{ backgroundColor: "var(--app-surface)", border: "1px solid var(--app-border-subtle)" }}
          >
            <button
              type="button"
              aria-label="网格视图"
              onClick={() => setDisplayMode("grid")}
              className="flex h-7 w-8 items-center justify-center rounded-full transition-colors cursor-pointer"
              style={
                displayMode === "grid"
                  ? { backgroundColor: "var(--app-accent)", color: "#ffffff" }
                  : { color: "var(--app-text-secondary)" }
              }
            >
              <LayoutGrid size={15} />
            </button>
            <button
              type="button"
              aria-label="清单视图"
              onClick={() => setDisplayMode("list")}
              className="flex h-7 w-8 items-center justify-center rounded-full transition-colors cursor-pointer"
              style={
                displayMode === "list"
                  ? { backgroundColor: "var(--app-accent)", color: "#ffffff" }
                  : { color: "var(--app-text-secondary)" }
              }
            >
              <List size={15} />
            </button>
          </div>

          <button
            type="button"
            onClick={() => setZoneSheetOpen(true)}
            title="管理温区"
            className="flex h-9 w-9 items-center justify-center rounded-full cursor-pointer"
            style={{ backgroundColor: "var(--app-surface)", border: "1px solid var(--app-border-subtle)", color: "var(--app-text-primary)" }}
          >
            <SlidersHorizontal size={16} />
          </button>

          <button
            type="button"
            onClick={() => setBarcodeOpen(true)}
            className="hidden sm:inline-flex items-center gap-1.5 rounded-full px-3.5 py-2 text-[13px] font-semibold cursor-pointer"
            style={{ backgroundColor: "var(--app-surface)", border: "1px solid var(--app-border-subtle)" }}
          >
            <Barcode size={15} />
            <span>扫码入库</span>
          </button>

          <div className="relative">
            <button
              type="button"
              onClick={() => setAddMenuOpen((v) => !v)}
              className="fg-btn-accent inline-flex items-center gap-1.5 px-3.5 py-2 text-[13px] font-semibold cursor-pointer"
            >
              <Plus size={16} strokeWidth={2.4} />
              <span>入库</span>
            </button>
            {addMenuOpen && (
              <>
                <div className="fixed inset-0 z-30" onClick={() => setAddMenuOpen(false)} />
                <div
                  className="absolute right-0 z-40 mt-2 w-48 overflow-hidden rounded-[18px] p-1.5 shadow-xl"
                  style={{ backgroundColor: "var(--app-surface)", border: "1px solid var(--app-border-subtle)" }}
                >
                  {[
                    { label: "手动录入食材", icon: Plus, action: () => openNewItem(null, null) },
                    { label: "条码扫码查询", icon: Barcode, action: () => { setAddMenuOpen(false); setBarcodeOpen(true); } },
                    { label: "AI 拍图 / 营养表识别", icon: Camera, action: () => { setAddMenuOpen(false); setVisionMode("items"); } },
                    { label: "购物小票 / 订单导入", icon: Receipt, action: () => { setAddMenuOpen(false); setVisionMode("receipt"); } },
                  ].map((opt) => {
                    const Icon = opt.icon;
                    return (
                      <button
                        key={opt.label}
                        type="button"
                        onClick={opt.action}
                        className="flex w-full items-center gap-2.5 rounded-[12px] px-3 py-2.5 text-left text-[13px] font-medium transition-colors hover:bg-black/5 cursor-pointer"
                      >
                        <Icon size={15} style={{ color: "var(--app-accent)" }} />
                        <span>{opt.label}</span>
                      </button>
                    );
                  })}
                </div>
              </>
            )}
          </div>
        </div>
      </header>

      {/* Top Alert Capsule Strip */}
      <div className="no-scrollbar flex items-center gap-2 overflow-x-auto pb-0.5">
        <SelectableCapsuleChip
          title="全部"
          badge={counts.all}
          selected={filter === "all"}
          onClick={() => setFilter("all")}
        />
        <SelectableCapsuleChip
          title="已过期"
          badge={counts.expired}
          selected={filter === "expired"}
          accentColor="var(--status-urgent)"
          onClick={() => setFilter("expired")}
        />
        <SelectableCapsuleChip
          title="3 天内临期"
          badge={counts.soon}
          selected={filter === "soon"}
          accentColor="var(--status-soon)"
          onClick={() => setFilter("soon")}
        />
        {counts.consumablesDue.length > 0 && (
          <button
            type="button"
            onClick={() => setSelectedTab("kitchen")}
            className="inline-flex shrink-0 items-center gap-1.5 rounded-full px-3 py-1.5 text-[12px] font-semibold cursor-pointer"
            style={{ backgroundColor: "var(--status-soon-soft)", color: "var(--status-soon)" }}
          >
            <Hourglass size={13} />
            <span>
              耗材待换 {counts.consumablesDue.length} 项（{counts.consumablesDue[0].name}·
              {consumableBadgeText(counts.consumablesDue[0])}）
            </span>
            <ChevronRight size={13} />
          </button>
        )}
      </div>

      {/* Main Grid or List View */}
      {displayMode === "grid" ? (
        <div className="space-y-3.5">
          {zoneRows.map((row, rowIdx) => (
            <div
              key={rowIdx}
              className={`grid gap-3.5 ${row.length === 2 ? "grid-cols-1 md:grid-cols-2" : "grid-cols-1"}`}
            >
              {row.map((zone) => {
                const zItems = filteredItems.filter((i) => i.zoneId === zone.id);
                const meta = ZONE_TYPE_META[zone.zoneTypeRaw];
                const isWide = zone.columnSpan >= 2 || row.length === 1;
                return (
                  <section key={zone.id} className="fg-zone-card flex flex-col">
                    {/* Zone Header */}
                    <div className="mb-3 flex items-center justify-between gap-2">
                      <div className="flex min-w-0 items-center gap-2">
                        <div
                          className="flex h-8 w-8 shrink-0 items-center justify-center rounded-full"
                          style={{ backgroundColor: "var(--app-surface-secondary)", color: meta.cssVar }}
                        >
                          <SFSymbol name={zone.iconName} size={16} />
                        </div>
                        <div className="min-w-0">
                          <div className="flex items-center gap-1.5">
                            <h2 className="truncate text-[16px] font-bold">{zone.name}</h2>
                            <span
                              className="rounded-full px-1.5 py-[1px] text-[10px] font-semibold"
                              style={{ backgroundColor: "var(--app-surface-secondary)", color: meta.cssVar }}
                            >
                              {zone.temperatureLabel}
                            </span>
                          </div>
                        </div>
                      </div>
                      <div className="flex items-center gap-1.5">
                        <span className="text-[12px] font-semibold tabular-nums" style={{ color: "var(--app-text-secondary)" }}>
                          {zItems.length} 件
                        </span>
                        <button
                          type="button"
                          onClick={() => openNewItem(zone.id, null)}
                          aria-label={`向${zone.name}添加食材`}
                          className="flex h-7 w-7 items-center justify-center rounded-full transition-transform active:scale-90 cursor-pointer"
                          style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}
                        >
                          <Plus size={15} strokeWidth={2.5} />
                        </button>
                      </div>
                    </div>

                    {/* Zone Items Grid */}
                    {zItems.length === 0 ? (
                      <button
                        type="button"
                        onClick={() => openNewItem(zone.id, null)}
                        className="flex min-h-[96px] flex-1 flex-col items-center justify-center rounded-[16px] border border-dashed py-5 text-[12px] transition-colors hover:opacity-80 cursor-pointer"
                        style={{ borderColor: "var(--app-border-subtle)", color: "var(--app-text-tertiary)" }}
                      >
                        <span>{filter === "all" ? `点击向「${zone.name}」录入食材` : "该温区暂无符合筛选的食材"}</span>
                      </button>
                    ) : (
                      <div
                        className={`grid gap-2 ${
                          isWide
                            ? "grid-cols-2 sm:grid-cols-3 lg:grid-cols-4"
                            : "grid-cols-2 sm:grid-cols-2 lg:grid-cols-3"
                        }`}
                      >
                        {zItems.map((item) => {
                          const urgency = urgencyForExpiry(item.expiryAtMs);
                          return (
                            <button
                              key={item.id}
                              type="button"
                              onClick={() => setSelectedItemId(item.id)}
                              className="fg-tile flex flex-col items-start gap-2 p-2.5 text-left transition-transform active:scale-[0.98] hover:opacity-95 cursor-pointer"
                            >
                              <div className="flex w-full items-start justify-between gap-1.5">
                                <IngredientCoverView item={item} size={40} />
                                <ExpiryPillBadge
                                  compact
                                  text={expiryBadgeText(item.expiryAtMs)}
                                  urgency={urgency}
                                />
                              </div>
                              <div className="w-full min-w-0">
                                <div className="truncate text-[13px] font-bold leading-snug" style={{ color: "var(--app-text-primary)" }}>
                                  {item.name}
                                </div>
                                <div className="mt-0.5 flex items-center justify-between gap-1">
                                  <span className="truncate text-[11px] font-medium tabular-nums" style={{ color: "var(--app-text-secondary)" }}>
                                    {formatInventoryAmount(item)}
                                  </span>
                                  {item.measureModeRaw === "fuzzyLevel" && (
                                    <FuzzyLevelBar level={item.fuzzyLevelRaw} />
                                  )}
                                </div>
                              </div>
                            </button>
                          );
                        })}
                      </div>
                    )}
                  </section>
                );
              })}
            </div>
          ))}
        </div>
      ) : (
        /* Expiry List Mode */
        <div className="space-y-2.5">
          {filteredItems.length === 0 ? (
            <AppEmptyPlaceholder
              icon="refrigerator"
              title="暂无符合条件的在库食材"
              subtitle="点击右上角入库，支持扫码、小票截图或手动录入。"
              action={
                <button
                  type="button"
                  onClick={() => openNewItem(null, null)}
                  className="fg-btn-accent px-5 py-2 text-[14px] font-semibold cursor-pointer"
                >
                  录入第一件食材
                </button>
              }
            />
          ) : (
            <div className="grid grid-cols-1 gap-2.5 md:grid-cols-2">
              {filteredItems.map((item) => {
                const zone = activeZones.find((z) => z.id === item.zoneId);
                const urgency = urgencyForExpiry(item.expiryAtMs);
                return (
                  <button
                    key={item.id}
                    type="button"
                    onClick={() => setSelectedItemId(item.id)}
                    className="fg-compact-card flex items-center gap-3 text-left transition-transform active:scale-[0.99] cursor-pointer"
                  >
                    <IngredientCoverView item={item} size={46} />
                    <div className="min-w-0 flex-1">
                      <div className="flex items-center gap-2">
                        <span className="truncate text-[15px] font-bold">{item.name}</span>
                        {item.isOpened && (
                          <span
                            className="rounded-full px-1.5 py-[1px] text-[10px] font-semibold"
                            style={{ backgroundColor: "var(--status-soon-soft)", color: "var(--status-soon)" }}
                          >
                            已开封
                          </span>
                        )}
                      </div>
                      <div className="mt-0.5 flex items-center gap-2 text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
                        <span>{zone?.name ?? "未分区"}</span>
                        <span>·</span>
                        <span className="font-semibold tabular-nums">{formatInventoryAmount(item)}</span>
                        {item.measureModeRaw === "fuzzyLevel" && <FuzzyLevelBar level={item.fuzzyLevelRaw} />}
                      </div>
                    </div>
                    <ExpiryPillBadge text={expiryBadgeText(item.expiryAtMs)} urgency={urgency} />
                  </button>
                );
              })}
            </div>
          )}
        </div>
      )}

      {/* Quick Consumable Reminder Strip when items are urgent */}
      {counts.consumablesDue.length > 0 && displayMode === "list" && (
        <section className="fg-secondary-card space-y-2">
          <div className="flex items-center justify-between">
            <div className="flex items-center gap-2 text-[13px] font-bold">
              <Sparkles size={15} style={{ color: "var(--status-soon)" }} />
              <span>即将到期耗材提醒</span>
            </div>
            <button
              type="button"
              onClick={() => setSelectedTab("kitchen")}
              className="text-[12px] font-semibold cursor-pointer"
              style={{ color: "var(--app-accent)" }}
            >
              前往管理
            </button>
          </div>
          <div className="flex flex-wrap gap-2">
            {counts.consumablesDue.map((c) => (
              <div
                key={c.id}
                className="inline-flex items-center gap-2 rounded-full px-3 py-1 text-[12px]"
                style={{ backgroundColor: "var(--app-surface-secondary)" }}
              >
                <span className="font-medium">{c.name}</span>
                <ExpiryPillBadge compact text={consumableBadgeText(c)} urgency={consumableUrgency(c)} />
              </div>
            ))}
          </div>
        </section>
      )}

      {/* Sheets */}
      <ItemDetailSheet
        item={selectedItem}
        onClose={() => setSelectedItemId(null)}
        onEdit={(it) => {
          setSelectedItemId(null);
          setEditingItem(it);
          setEditorPrefill(null);
          setEditorZoneId(it.zoneId);
          setEditorOpen(true);
        }}
      />

      <ItemEditorSheet
        open={editorOpen}
        onClose={() => setEditorOpen(false)}
        editingItem={editingItem}
        prefill={editorPrefill}
        defaultZoneId={editorZoneId}
      />

      <ZoneEditorSheet open={zoneSheetOpen} onClose={() => setZoneSheetOpen(false)} />

      <BarcodeImportSheet
        open={barcodeOpen}
        onClose={() => setBarcodeOpen(false)}
        onResolved={(prefill) => openNewItem(null, prefill)}
      />

      <AIVisionImportSheet
        open={visionMode !== null}
        onClose={() => setVisionMode(null)}
        initialMode={visionMode ?? "items"}
      />
    </div>
  );
}
