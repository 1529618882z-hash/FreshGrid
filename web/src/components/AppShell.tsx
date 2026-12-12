import React from "react";
import {
  BookOpen,
  CalendarDays,
  ChefHat,
  Moon,
  Refrigerator,
  Search,
  Sun,
  SunMoon,
} from "lucide-react";
import { useFreshGrid } from "../data/store";
import type { AppTab } from "../domain/types";
import { SyncStatusBadge } from "./CommonUI";

interface NavItem {
  id: AppTab;
  label: string;
  icon: React.FC<{ size?: number; strokeWidth?: number }>;
}

const PRIMARY_NAV: NavItem[] = [
  { id: "fridge", label: "冰箱", icon: Refrigerator },
  { id: "recommend", label: "菜谱", icon: BookOpen },
  { id: "plan", label: "计划", icon: CalendarDays },
  { id: "kitchen", label: "厨房", icon: ChefHat },
];

export function AppShell({ children }: { children: React.ReactNode }) {
  const {
    selectedTab,
    setSelectedTab,
    syncState,
    pendingOutboxCount,
    syncNow,
    colorScheme,
    setColorScheme,
  } = useFreshGrid();

  const cycleScheme = () => {
    setColorScheme(colorScheme === "system" ? "light" : colorScheme === "light" ? "dark" : "system");
  };

  return (
    <div className="flex min-h-[100dvh] w-full" style={{ backgroundColor: "var(--app-canvas)" }}>
      {/* Desktop Left Navigation Rail (>= 768px) */}
      <aside
        className="hidden md:flex md:w-[232px] lg:w-[248px] md:shrink-0 md:flex-col md:sticky md:top-0 md:h-[100dvh] md:px-4 md:py-5"
        style={{
          backgroundColor: "var(--app-surface)",
          borderRight: "1px solid var(--app-border-subtle)",
        }}
      >
        <div className="mb-6 flex items-center gap-3 px-2">
          <div
            className="flex h-10 w-10 items-center justify-center rounded-[14px]"
            style={{ backgroundColor: "var(--app-accent)", color: "#ffffff" }}
          >
            <Refrigerator size={20} strokeWidth={2} />
          </div>
          <div className="min-w-0">
            <div className="truncate text-[16px] font-bold tracking-tight" style={{ color: "var(--app-text-primary)" }}>
              鸡面家的饭
            </div>
            <div className="text-[11px]" style={{ color: "var(--app-text-secondary)" }}>
              FreshGrid Cloud
            </div>
          </div>
        </div>

        <nav className="flex-1 space-y-1">
          {[...PRIMARY_NAV, { id: "search" as AppTab, label: "全局搜索", icon: Search }].map((item) => {
            const Icon = item.icon;
            const active = selectedTab === item.id;
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => setSelectedTab(item.id)}
                className="flex w-full items-center gap-3 rounded-[14px] px-3.5 py-2.5 text-[14px] font-semibold transition-all cursor-pointer"
                style={
                  active
                    ? { backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }
                    : { color: "var(--app-text-secondary)" }
                }
              >
                <Icon size={19} strokeWidth={active ? 2.3 : 1.9} />
                <span>{item.label}</span>
              </button>
            );
          })}
        </nav>

        <div
          className="mt-4 space-y-2.5 border-t pt-4"
          style={{ borderColor: "var(--app-border-subtle)" }}
        >
          <div className="flex items-center justify-between px-1">
            <SyncStatusBadge
              state={syncState}
              pendingCount={pendingOutboxCount}
              onSyncNow={() => void syncNow()}
            />
            <button
              type="button"
              onClick={cycleScheme}
              title={`外观模式：${colorScheme === "system" ? "跟随系统" : colorScheme === "dark" ? "深色" : "浅色"}`}
              className="flex h-8 w-8 items-center justify-center rounded-full cursor-pointer"
              style={{ backgroundColor: "var(--app-surface-secondary)", color: "var(--app-text-secondary)" }}
            >
              {colorScheme === "dark" ? (
                <Moon size={15} />
              ) : colorScheme === "light" ? (
                <Sun size={15} />
              ) : (
                <SunMoon size={15} />
              )}
            </button>
          </div>
        </div>
      </aside>

      {/* Main Content Workspace */}
      <main className="min-w-0 flex-1 pb-[96px] md:pb-8">
        <div className="mx-auto w-full max-w-[1200px] px-3.5 pt-3.5 md:px-7 md:pt-6">
          {children}
        </div>
      </main>

      {/* Mobile Floating Liquid-Glass 5-Tab Bottom Bar (< 768px, exact iOS 26 layout) */}
      <div className="pointer-events-none fixed right-0 bottom-0 left-0 z-40 flex items-center justify-center gap-2.5 px-4 pb-[max(14px,env(safe-area-inset-bottom))] md:hidden">
        <nav className="fg-glass pointer-events-auto flex flex-1 max-w-[330px] items-center justify-around rounded-full px-2 py-1.5">
          {PRIMARY_NAV.map((item) => {
            const Icon = item.icon;
            const active = selectedTab === item.id;
            return (
              <button
                key={item.id}
                type="button"
                onClick={() => setSelectedTab(item.id)}
                className="flex min-w-[60px] flex-col items-center gap-0.5 rounded-full px-3 py-1.5 transition-all cursor-pointer"
                style={
                  active
                    ? { backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }
                    : { color: "var(--app-text-secondary)" }
                }
              >
                <Icon size={20} strokeWidth={active ? 2.3 : 1.9} />
                <span className="text-[10px] font-semibold leading-none">{item.label}</span>
              </button>
            );
          })}
        </nav>

        <button
          type="button"
          aria-label="全局搜索"
          onClick={() => setSelectedTab("search")}
          className="fg-glass pointer-events-auto flex h-[54px] w-[54px] shrink-0 items-center justify-center rounded-full transition-transform active:scale-95 cursor-pointer"
          style={
            selectedTab === "search"
              ? { backgroundColor: "var(--app-accent)", color: "#ffffff" }
              : { color: "var(--app-text-primary)" }
          }
        >
          <Search size={21} strokeWidth={2.2} />
        </button>
      </div>
    </div>
  );
}
