import React from "react";
import { Loader2 } from "lucide-react";
import { AppShell } from "./components/AppShell";
import { LoginGate } from "./components/LoginGate";
import { useFreshGrid } from "./data/store";
import { FridgeView } from "./features/fridge/FridgeView";
import { KitchenView } from "./features/kitchen/KitchenView";
import { PlanView } from "./features/plan/PlanView";
import { RecommendView } from "./features/recommend/RecommendView";
import { GlobalSearchView } from "./features/search/GlobalSearchView";

export function App() {
  const { authChecked, authenticated, selectedTab } = useFreshGrid();

  if (!authChecked) {
    return (
      <div
        className="flex min-h-[100dvh] items-center justify-center gap-2.5"
        style={{ backgroundColor: "var(--app-canvas)", color: "var(--app-text-secondary)" }}
      >
        <Loader2 size={20} className="animate-spin" style={{ color: "var(--app-accent)" }} />
        <span className="text-[14px] font-medium">正在连接鸡面家的饭云端…</span>
      </div>
    );
  }

  if (!authenticated) {
    return <LoginGate />;
  }

  return (
    <AppShell>
      {selectedTab === "fridge" && <FridgeView />}
      {selectedTab === "recommend" && <RecommendView />}
      {selectedTab === "plan" && <PlanView />}
      {selectedTab === "kitchen" && <KitchenView />}
      {selectedTab === "search" && <GlobalSearchView />}
    </AppShell>
  );
}
