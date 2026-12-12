import React, { useState } from "react";
import { ArrowDown, ArrowUp, Plus, Trash2 } from "lucide-react";
import { ModalSheet, SelectableCapsuleChip } from "../../components/CommonUI";
import { SFSymbol } from "../../components/Icons";
import { useFreshGrid } from "../../data/store";
import { makeId, StorageZone, StorageZoneType, ZONE_TYPE_META } from "../../domain/types";

export function ZoneEditorSheet({
  open,
  onClose,
}: {
  open: boolean;
  onClose: () => void;
}) {
  const { data, saveZone, reorderZones, archiveZone } = useFreshGrid();
  const activeZones = data.zones
    .filter((z) => !z.isArchived)
    .sort((a, b) => a.sortOrder - b.sortOrder);

  const [newName, setNewName] = useState("");
  const [newType, setNewType] = useState<StorageZoneType>("chilled");
  const [newSpan, setNewSpan] = useState<1 | 2>(1);

  const handleAdd = () => {
    const trimmed = newName.trim();
    if (!trimmed) return;
    const meta = ZONE_TYPE_META[newType];
    const zone: StorageZone = {
      id: makeId(),
      name: trimmed,
      zoneTypeRaw: newType,
      temperatureLabel: meta.defaultTemp,
      sortOrder: activeZones.length,
      columnSpan: newSpan,
      heightWeight: 1.0,
      iconName: meta.icon,
      isArchived: false,
      updatedAtMs: Date.now(),
    };
    saveZone(zone);
    setNewName("");
  };

  const move = (idx: number, dir: -1 | 1) => {
    const next = idx + dir;
    if (next < 0 || next >= activeZones.length) return;
    const copy = [...activeZones];
    const [picked] = copy.splice(idx, 1);
    copy.splice(next, 0, picked);
    reorderZones(copy);
  };

  return (
    <ModalSheet open={open} onClose={onClose} title="管理冰箱温区与布局" subtitle="调整网格宽度与显示顺序">
      <div className="space-y-4">
        <section className="fg-secondary-card space-y-2.5">
          {activeZones.map((zone, idx) => {
            const meta = ZONE_TYPE_META[zone.zoneTypeRaw];
            const itemCount = data.items.filter((i) => i.statusRaw === "active" && i.zoneId === zone.id).length;
            return (
              <div
                key={zone.id}
                className="flex items-center justify-between gap-2 rounded-[14px] px-3 py-2.5"
                style={{ backgroundColor: "var(--app-surface-secondary)" }}
              >
                <div className="flex min-w-0 items-center gap-2.5">
                  <span style={{ color: meta.cssVar }}>
                    <SFSymbol name={zone.iconName} size={18} />
                  </span>
                  <div className="min-w-0">
                    <div className="truncate text-[14px] font-semibold">{zone.name}</div>
                    <div className="text-[11px]" style={{ color: "var(--app-text-secondary)" }}>
                      {zone.temperatureLabel} · {itemCount} 件食材 · {zone.columnSpan === 2 ? "通栏宽卡" : "半宽并排"}
                    </div>
                  </div>
                </div>
                <div className="flex shrink-0 items-center gap-1">
                  <button
                    type="button"
                    onClick={() => saveZone({ ...zone, columnSpan: zone.columnSpan === 2 ? 1 : 2 })}
                    className="rounded-full px-2.5 py-1 text-[11px] font-semibold cursor-pointer"
                    style={{ backgroundColor: "var(--app-surface)", color: "var(--app-text-primary)" }}
                  >
                    {zone.columnSpan === 2 ? "改半宽" : "改通栏"}
                  </button>
                  <button
                    type="button"
                    disabled={idx === 0}
                    onClick={() => move(idx, -1)}
                    className="flex h-7 w-7 items-center justify-center rounded-full disabled:opacity-30 cursor-pointer"
                    style={{ backgroundColor: "var(--app-surface)" }}
                  >
                    <ArrowUp size={13} />
                  </button>
                  <button
                    type="button"
                    disabled={idx === activeZones.length - 1}
                    onClick={() => move(idx, 1)}
                    className="flex h-7 w-7 items-center justify-center rounded-full disabled:opacity-30 cursor-pointer"
                    style={{ backgroundColor: "var(--app-surface)" }}
                  >
                    <ArrowDown size={13} />
                  </button>
                  {activeZones.length > 1 && (
                    <button
                      type="button"
                      onClick={() => {
                        const fallback = activeZones.find((z) => z.id !== zone.id)?.id ?? null;
                        archiveZone(zone.id, fallback);
                      }}
                      className="flex h-7 w-7 items-center justify-center rounded-full cursor-pointer"
                      style={{ color: "var(--status-urgent)", backgroundColor: "var(--status-urgent-soft)" }}
                    >
                      <Trash2 size={13} />
                    </button>
                  )}
                </div>
              </div>
            );
          })}
        </section>

        <section className="fg-secondary-card space-y-3">
          <div className="text-[13px] font-bold">新增自定义温区</div>
          <input
            type="text"
            placeholder="例如：酒水饮料层、母婴鲜储抽屉"
            value={newName}
            onChange={(e) => setNewName(e.target.value)}
            className="w-full rounded-[12px] px-3 py-2 text-[14px] outline-none"
            style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }}
          />
          <div className="flex flex-wrap gap-1.5">
            {(Object.keys(ZONE_TYPE_META) as StorageZoneType[]).map((t) => (
              <SelectableCapsuleChip
                key={t}
                title={ZONE_TYPE_META[t].title}
                selected={newType === t}
                onClick={() => setNewType(t)}
              />
            ))}
          </div>
          <div className="flex items-center justify-between">
            <div className="flex gap-1.5">
              <SelectableCapsuleChip title="半宽卡片" selected={newSpan === 1} onClick={() => setNewSpan(1)} />
              <SelectableCapsuleChip title="整行通栏" selected={newSpan === 2} onClick={() => setNewSpan(2)} />
            </div>
            <button
              type="button"
              disabled={!newName.trim()}
              onClick={handleAdd}
              className="fg-btn-accent inline-flex items-center gap-1.5 px-4 py-2 text-[13px] font-semibold cursor-pointer"
            >
              <Plus size={14} />
              <span>添加温区</span>
            </button>
          </div>
        </section>
      </div>
    </ModalSheet>
  );
}
