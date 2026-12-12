import React, { useEffect, useState } from "react";
import { Cloud, CloudOff, Loader2, RefreshCw, Wifi, X } from "lucide-react";
import { mediaUrlForFileName } from "../data/mediaUpload";
import type { SyncConnectionState } from "../data/store";
import {
  BowlTemplate,
  CoverStyle,
  ExpiryUrgency,
  FUZZY_META,
  FuzzyRemainingLevel,
  InventoryItem,
} from "../domain/types";
import { iconForInventoryItem, SFSymbol } from "./Icons";

export function urgencyColors(u: ExpiryUrgency): { fg: string; bg: string } {
  switch (u) {
    case "expired":
    case "urgent":
      return { fg: "var(--status-urgent)", bg: "var(--status-urgent-soft)" };
    case "soon":
      return { fg: "var(--status-soon)", bg: "var(--status-soon-soft)" };
    case "fresh":
      return { fg: "var(--status-fresh)", bg: "var(--status-fresh-soft)" };
    default:
      return { fg: "var(--app-text-secondary)", bg: "var(--app-surface-secondary)" };
  }
}

export function ExpiryPillBadge({
  text,
  urgency,
  compact = false,
}: {
  text: string;
  urgency: ExpiryUrgency;
  compact?: boolean;
}) {
  const { fg, bg } = urgencyColors(urgency);
  return (
    <span
      className={`inline-flex items-center whitespace-nowrap rounded-full font-semibold tabular-nums ${
        compact ? "px-1.5 py-0.5 text-[10px] leading-tight" : "px-2 py-0.5 text-[11px] leading-tight"
      }`}
      style={{ color: fg, backgroundColor: bg }}
    >
      {text}
    </span>
  );
}

export function FuzzyLevelBar({ level }: { level: FuzzyRemainingLevel }) {
  const segments = FUZZY_META[level]?.segments ?? 0;
  const color =
    level === "full"
      ? "var(--status-fresh)"
      : level === "half"
        ? "var(--status-soon)"
        : "var(--status-urgent)";
  return (
    <span className="inline-flex items-center gap-[3px]" aria-label={FUZZY_META[level]?.title}>
      {[0, 1, 2, 3].map((idx) => (
        <span
          key={idx}
          className="h-[4px] w-[10px] rounded-full"
          style={{
            backgroundColor: idx < segments ? color : "var(--app-border-subtle)",
          }}
        />
      ))}
    </span>
  );
}

export function MacroMetricChip({
  label,
  value,
  unit,
  color,
}: {
  label: string;
  value: number;
  unit: string;
  color: string;
}) {
  return (
    <div
      className="flex flex-col items-start rounded-[12px] px-2.5 py-2"
      style={{ backgroundColor: "var(--app-surface-secondary)" }}
    >
      <span className="text-[11px] font-medium" style={{ color: "var(--app-text-secondary)" }}>
        {label}
      </span>
      <span className="mt-0.5 text-[15px] font-bold tabular-nums" style={{ color }}>
        {Math.round(value)}
        <span className="ml-0.5 text-[11px] font-medium opacity-80">{unit}</span>
      </span>
    </div>
  );
}

export function SelectableCapsuleChip({
  title,
  selected,
  onClick,
  badge,
  accentColor,
}: {
  title: string;
  selected: boolean;
  onClick: () => void;
  badge?: string | number | null;
  accentColor?: string;
}) {
  const activeBg = accentColor ?? "var(--app-accent)";
  return (
    <button
      type="button"
      onClick={onClick}
      className="inline-flex shrink-0 items-center gap-1.5 rounded-full px-3 py-1.5 text-[13px] font-medium transition-all active:scale-95 cursor-pointer"
      style={
        selected
          ? { backgroundColor: activeBg, color: "#ffffff" }
          : {
              backgroundColor: "var(--app-surface)",
              color: "var(--app-text-secondary)",
              border: "1px solid var(--app-border-subtle)",
            }
      }
    >
      <span>{title}</span>
      {badge !== undefined && badge !== null && (
        <span
          className="rounded-full px-1.5 py-[1px] text-[11px] font-semibold tabular-nums"
          style={
            selected
              ? { backgroundColor: "rgba(255,255,255,0.22)", color: "#ffffff" }
              : { backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-primary)" }
          }
        >
          {badge}
        </span>
      )}
    </button>
  );
}

export function AppEmptyPlaceholder({
  icon,
  title,
  subtitle,
  action,
}: {
  icon: string;
  title: string;
  subtitle?: string;
  action?: React.ReactNode;
}) {
  return (
    <div className="flex flex-col items-center justify-center rounded-[22px] border border-dashed px-6 py-10 text-center" style={{ borderColor: "var(--app-border-subtle)", backgroundColor: "var(--app-surface)" }}>
      <div
        className="mb-3 flex h-12 w-12 items-center justify-center rounded-full"
        style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}
      >
        <SFSymbol name={icon} size={22} />
      </div>
      <div className="text-[15px] font-semibold" style={{ color: "var(--app-text-primary)" }}>
        {title}
      </div>
      {subtitle && (
        <p className="mt-1 max-w-xs text-[13px] leading-relaxed" style={{ color: "var(--app-text-secondary)" }}>
          {subtitle}
        </p>
      )}
      {action && <div className="mt-4">{action}</div>}
    </div>
  );
}

const BOWL_STYLE_MAP: Record<BowlTemplate, { outer: string; inner: string; ring: string }> = {
  ceramic_white: {
    outer: "radial-gradient(circle at 35% 30%, #ffffff 0%, #eef1ee 72%, #d8ddd8 100%)",
    inner: "#f8faf8",
    ring: "rgba(0,0,0,0.08)",
  },
  matte_stone: {
    outer: "radial-gradient(circle at 35% 30%, #525754 0%, #3a3e3c 72%, #292c2a 100%)",
    inner: "#454a47",
    ring: "rgba(255,255,255,0.14)",
  },
  warm_wood: {
    outer: "radial-gradient(circle at 35% 30%, #d3ab7e 0%, #b48454 70%, #8f643a 100%)",
    inner: "#c69969",
    ring: "rgba(92,58,28,0.22)",
  },
  clear_glass: {
    outer: "radial-gradient(circle at 32% 28%, rgba(255,255,255,0.92) 0%, rgba(215,232,240,0.55) 75%, rgba(180,206,220,0.5) 100%)",
    inner: "rgba(245,250,252,0.7)",
    ring: "rgba(120,165,185,0.32)",
  },
};

export function IngredientCoverView({
  item,
  size = 44,
}: {
  item: Pick<InventoryItem, "name" | "foodGroupRaw" | "coverFileName" | "coverStyleRaw" | "bowlTemplateId">;
  size?: number;
}) {
  const [imgError, setImgError] = useState(false);
  const url = mediaUrlForFileName(item.coverFileName);
  const style: CoverStyle = item.coverStyleRaw || "symbol";
  const bowl: BowlTemplate = item.bowlTemplateId || "ceramic_white";
  const glyph = iconForInventoryItem(item);

  useEffect(() => {
    setImgError(false);
  }, [item.coverFileName]);

  if (!url || imgError || style === "symbol") {
    return (
      <div
        className="flex shrink-0 items-center justify-center rounded-full"
        style={{
          width: size,
          height: size,
          backgroundColor: glyph.bg,
          color: glyph.fg,
        }}
      >
        <SFSymbol name={glyph.symbol} size={Math.round(size * 0.48)} />
      </div>
    );
  }

  if (style === "cutoutBowl") {
    const spec = BOWL_STYLE_MAP[bowl] ?? BOWL_STYLE_MAP.ceramic_white;
    const pad = Math.max(4, Math.round(size * 0.13));
    return (
      <div
        className="relative flex shrink-0 items-center justify-center rounded-full shadow-xs"
        style={{
          width: size,
          height: size,
          background: spec.outer,
          boxShadow: `inset 0 0 0 1px ${spec.ring}, 0 2px 6px rgba(0,0,0,0.08)`,
          padding: pad,
        }}
      >
        <div
          className="h-full w-full overflow-hidden rounded-full"
          style={{ backgroundColor: spec.inner }}
        >
          <img
            src={url}
            alt={item.name}
            onError={() => setImgError(true)}
            className="h-full w-full object-cover"
          />
        </div>
      </div>
    );
  }

  if (style === "cutoutCircle") {
    return (
      <div
        className="flex shrink-0 items-center justify-center overflow-hidden rounded-full p-1"
        style={{
          width: size,
          height: size,
          background: "radial-gradient(circle, var(--app-surface) 35%, var(--app-surface-secondary) 100%)",
          border: "1px solid var(--app-border-subtle)",
        }}
      >
        <img
          src={url}
          alt={item.name}
          onError={() => setImgError(true)}
          className="h-full w-full rounded-full object-contain drop-shadow-xs"
        />
      </div>
    );
  }

  return (
    <div
      className="shrink-0 overflow-hidden rounded-full"
      style={{
        width: size,
        height: size,
        border: "1px solid var(--app-border-subtle)",
      }}
    >
      <img
        src={url}
        alt={item.name}
        onError={() => setImgError(true)}
        className="h-full w-full object-cover"
      />
    </div>
  );
}

export function ModalSheet({
  open,
  onClose,
  title,
  subtitle,
  maxWidth = "max-w-xl",
  headerRight,
  footer,
  children,
}: {
  open: boolean;
  onClose: () => void;
  title: string;
  subtitle?: string;
  maxWidth?: string;
  headerRight?: React.ReactNode;
  footer?: React.ReactNode;
  children: React.ReactNode;
}) {
  useEffect(() => {
    if (!open) return;
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") onClose();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [open, onClose]);

  if (!open) return null;

  return (
    <div
      className="fixed inset-0 z-50 flex items-end justify-center bg-black/45 p-0 backdrop-blur-[3px] md:items-center md:p-4"
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div
        className={`flex max-h-[92dvh] w-full ${maxWidth} flex-col overflow-hidden rounded-t-[28px] md:rounded-[28px] shadow-2xl`}
        style={{
          backgroundColor: "var(--app-canvas)",
          border: "1px solid var(--app-border-subtle)",
        }}
      >
        <div
          className="flex shrink-0 items-center justify-between gap-3 px-5 py-4"
          style={{
            backgroundColor: "var(--app-surface)",
            borderBottom: "1px solid var(--app-border-subtle)",
          }}
        >
          <div className="min-w-0">
            <h2 className="truncate text-[17px] font-bold" style={{ color: "var(--app-text-primary)" }}>
              {title}
            </h2>
            {subtitle && (
              <p className="truncate text-[12px]" style={{ color: "var(--app-text-secondary)" }}>
                {subtitle}
              </p>
            )}
          </div>
          <div className="flex shrink-0 items-center gap-2">
            {headerRight}
            <button
              type="button"
              onClick={onClose}
              aria-label="关闭"
              className="flex h-8 w-8 items-center justify-center rounded-full transition-colors cursor-pointer"
              style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-secondary)" }}
            >
              <X size={16} />
            </button>
          </div>
        </div>

        <div className="flex-1 overflow-y-auto px-4 py-4 md:px-5">{children}</div>

        {footer && (
          <div
            className="shrink-0 px-5 py-3.5"
            style={{
              backgroundColor: "var(--app-surface)",
              borderTop: "1px solid var(--app-border-subtle)",
            }}
          >
            {footer}
          </div>
        )}
      </div>
    </div>
  );
}

export function SyncStatusBadge({
  state,
  pendingCount,
  onSyncNow,
  compact = false,
}: {
  state: SyncConnectionState;
  pendingCount: number;
  onSyncNow: () => void;
  compact?: boolean;
}) {
  const meta: Record<SyncConnectionState, { label: string; color: string; bg: string }> = {
    live: { label: pendingCount > 0 ? `待同步 ${pendingCount}` : "实时已连", color: "var(--status-fresh)", bg: "var(--status-fresh-soft)" },
    syncing: { label: "同步中", color: "var(--app-accent)", bg: "var(--app-accent-soft)" },
    idle: { label: pendingCount > 0 ? `待同步 ${pendingCount}` : "已同步", color: "var(--app-text-secondary)", bg: "var(--app-surface-secondary)" },
    offline: { label: pendingCount > 0 ? `离线·${pendingCount}` : "离线缓存", color: "var(--status-soon)", bg: "var(--status-soon-soft)" },
    error: { label: "同步重试", color: "var(--status-urgent)", bg: "var(--status-urgent-soft)" },
  };
  const info = meta[state];
  return (
    <button
      type="button"
      onClick={onSyncNow}
      title="点击立即同步云端数据"
      className={`inline-flex items-center gap-1.5 rounded-full font-medium transition-opacity hover:opacity-85 cursor-pointer ${
        compact ? "px-2 py-1 text-[11px]" : "px-2.5 py-1 text-[12px]"
      }`}
      style={{ color: info.color, backgroundColor: info.bg }}
    >
      {state === "syncing" ? (
        <Loader2 size={13} className="animate-spin" />
      ) : state === "live" ? (
        <Wifi size={13} />
      ) : state === "offline" ? (
        <CloudOff size={13} />
      ) : state === "error" ? (
        <RefreshCw size={13} />
      ) : (
        <Cloud size={13} />
      )}
      <span>{info.label}</span>
    </button>
  );
}

export function formatShortDate(ms: number | null): string {
  if (!ms) return "未设置";
  const d = new Date(ms);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

export function dateInputValueFromMs(ms: number | null): string {
  if (!ms) return "";
  const d = new Date(ms);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

export function msFromDateInputValue(val: string): number | null {
  if (!val) return null;
  const [y, m, d] = val.split("-").map(Number);
  if (!y || !m || !d) return null;
  return new Date(y, m - 1, d).getTime();
}
