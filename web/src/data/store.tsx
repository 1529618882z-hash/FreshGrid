import React, { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState } from "react";
import {
  buildDeductionCandidates,
  buildSilentDeductionPlan,
  convertAmountIfCompatible,
  DeductionCandidate,
} from "../domain/recipeMatcher";
import {
  AIConfigPublicSummary,
  AppliedInventoryDeduction,
  AppPreferences,
  AppTab,
  AppThemeColor,
  BarcodeCatalogEntry,
  BarcodeConfigPublicSummary,
  ConsumableCountdown,
  CookwareItem,
  dateKeyForDate,
  IngredientAliasRule,
  InventoryActivityLog,
  InventoryItem,
  makeId,
  MEAL_SLOT_META,
  MEAL_SLOTS_ORDER,
  MealPlanEntry,
  MealSlot,
  NutritionSnapshot,
  RecipeRecord,
  scaleNutrition,
  StorageZone,
  UserProfileSettings,
} from "../domain/types";
import { isSeed, rollbackCounts, withoutClearedSeeds } from "../domain/recipeLibrary";
import { apiClient, SyncChangePayload, SyncChangeRecord, SyncEntityType } from "./apiClient";
import {
  createDefaultCookware,
  createDefaultPreferences,
  createDefaultProfile,
  createDefaultSeedRecipes,
  createDefaultZones,
} from "./seedBootstrap";

export interface LocalHouseholdData {
  zones: StorageZone[];
  items: InventoryItem[];
  recipes: RecipeRecord[];
  mealPlans: MealPlanEntry[];
  cookware: CookwareItem[];
  barcodes: BarcodeCatalogEntry[];
  profile: UserProfileSettings;
  activityLogs: InventoryActivityLog[];
  consumables: ConsumableCountdown[];
  aliases: IngredientAliasRule[];
  preferences: AppPreferences;
}

export interface MealSyncOutcome {
  entryId: string | null;
  recipeId: string | null;
  dateKey: string;
  slot: MealSlot;
  servings: number;
  deductedItemsCount: number;
  restoredItemsCount: number;
  skippedManualCount: number;
  summaryText: string;
  canAdjust: boolean;
  canUndoComplete: boolean;
}

export type SyncConnectionState = "idle" | "syncing" | "live" | "offline" | "error";

const CACHE_KEY = "freshgrid.web.state.v1";
const OUTBOX_KEY = "freshgrid.web.outbox.v1";
const SEQ_KEY = "freshgrid.web.lastSeq.v1";
const DEVICE_KEY = "freshgrid.web.deviceId.v1";
const SCHEME_KEY = "freshgrid.web.colorScheme.v1";

function getOrCreateDeviceId(): string {
  try {
    let base = localStorage.getItem(DEVICE_KEY);
    if (!base) {
      base = `web-${makeId().slice(0, 8).toLowerCase()}`;
      localStorage.setItem(DEVICE_KEY, base);
    }
    let tab = sessionStorage.getItem("freshgrid.web.tabId.v1");
    if (!tab) {
      tab = makeId().slice(0, 6).toLowerCase();
      sessionStorage.setItem("freshgrid.web.tabId.v1", tab);
    }
    return `${base}-${tab}`;
  } catch {
    return `web-${makeId().slice(0, 10).toLowerCase()}`;
  }
}

function makeEmptySeededData(): LocalHouseholdData {
  const now = Date.now();
  return {
    zones: createDefaultZones(now),
    items: [],
    recipes: [],
    mealPlans: [],
    cookware: createDefaultCookware(now),
    barcodes: [],
    profile: createDefaultProfile(now),
    activityLogs: [],
    consumables: [],
    aliases: [],
    preferences: createDefaultPreferences(now),
  };
}

function loadCachedData(): LocalHouseholdData {
  try {
    const raw = localStorage.getItem(CACHE_KEY);
    if (!raw) return makeEmptySeededData();
    const parsed = JSON.parse(raw) as Partial<LocalHouseholdData>;
    const fallback = makeEmptySeededData();
    return {
      zones: parsed.zones?.length ? parsed.zones : fallback.zones,
      items: parsed.items ?? [],
      recipes: parsed.recipes ?? [],
      mealPlans: parsed.mealPlans ?? [],
      cookware: parsed.cookware?.length ? parsed.cookware : fallback.cookware,
      barcodes: parsed.barcodes ?? [],
      profile: parsed.profile ?? fallback.profile,
      activityLogs: parsed.activityLogs ?? [],
      consumables: parsed.consumables ?? [],
      aliases: parsed.aliases ?? [],
      preferences: parsed.preferences ?? fallback.preferences,
    };
  } catch {
    return makeEmptySeededData();
  }
}

function loadOutbox(): SyncChangePayload[] {
  try {
    const raw = localStorage.getItem(OUTBOX_KEY);
    return raw ? (JSON.parse(raw) as SyncChangePayload[]) : [];
  } catch {
    return [];
  }
}

function upsertById<T extends { id: string }>(list: T[], next: T): T[] {
  const idx = list.findIndex((x) => x.id === next.id);
  if (idx >= 0) {
    const copy = [...list];
    copy[idx] = next;
    return copy;
  }
  return [...list, next];
}

function removeById<T extends { id: string }>(list: T[], id: string): T[] {
  return list.filter((x) => x.id !== id);
}

function applyRemoteChangesToData(
  base: LocalHouseholdData,
  changes: SyncChangeRecord[],
): LocalHouseholdData {
  let next = { ...base };
  for (const ch of changes) {
    const p = ch.payload as Record<string, unknown> | null;
    if (ch.op === "delete") {
      switch (ch.entityType) {
        case "storage_zone": next = { ...next, zones: removeById(next.zones, ch.entityId) }; break;
        case "inventory_item": next = { ...next, items: removeById(next.items, ch.entityId) }; break;
        case "recipe": next = { ...next, recipes: removeById(next.recipes, ch.entityId) }; break;
        case "meal_plan_entry": next = { ...next, mealPlans: removeById(next.mealPlans, ch.entityId) }; break;
        case "cookware_item": next = { ...next, cookware: removeById(next.cookware, ch.entityId) }; break;
        case "barcode_catalog": next = { ...next, barcodes: removeById(next.barcodes, ch.entityId) }; break;
        case "activity_log": next = { ...next, activityLogs: removeById(next.activityLogs, ch.entityId) }; break;
        case "consumable": next = { ...next, consumables: removeById(next.consumables, ch.entityId) }; break;
        case "ingredient_alias": next = { ...next, aliases: removeById(next.aliases, ch.entityId) }; break;
      }
      continue;
    }
    if (!p) continue;
    switch (ch.entityType) {
      case "storage_zone":
        next = { ...next, zones: upsertById(next.zones, p as unknown as StorageZone).sort((a, b) => a.sortOrder - b.sortOrder) };
        break;
      case "inventory_item":
        next = { ...next, items: upsertById(next.items, p as unknown as InventoryItem) };
        break;
      case "recipe":
        next = { ...next, recipes: upsertById(next.recipes, p as unknown as RecipeRecord) };
        break;
      case "meal_plan_entry":
        next = { ...next, mealPlans: upsertById(next.mealPlans, p as unknown as MealPlanEntry) };
        break;
      case "cookware_item":
        next = { ...next, cookware: upsertById(next.cookware, p as unknown as CookwareItem).sort((a, b) => a.sortOrder - b.sortOrder) };
        break;
      case "barcode_catalog":
        next = { ...next, barcodes: upsertById(next.barcodes, p as unknown as BarcodeCatalogEntry) };
        break;
      case "user_profile":
        next = { ...next, profile: p as unknown as UserProfileSettings };
        break;
      case "activity_log":
        next = { ...next, activityLogs: upsertById(next.activityLogs, p as unknown as InventoryActivityLog).slice(-300) };
        break;
      case "consumable":
        next = { ...next, consumables: upsertById(next.consumables, p as unknown as ConsumableCountdown) };
        break;
      case "ingredient_alias":
        next = { ...next, aliases: upsertById(next.aliases, p as unknown as IngredientAliasRule) };
        break;
      case "app_preferences":
        next = { ...next, preferences: {
          ...p as unknown as AppPreferences,
          seedRecipesClearedAtMs: Math.max(next.preferences.seedRecipesClearedAtMs ?? 0, Number(p.seedRecipesClearedAtMs) || 0) || undefined,
        } };
        break;
    }
  }
  next.recipes = withoutClearedSeeds(next.recipes, next.preferences.seedRecipesClearedAtMs);
  return next;
}

function undoRecipeDeductions(recipes: RecipeRecord[], entries: MealPlanEntry[], now: number, changes: SyncChangePayload[]) {
  const updates = rollbackCounts(recipes, entries, now);
  for (const r of updates) {
    changes.push({ entityType: "recipe", entityId: r.id, op: "upsert", payload: { ...r }, updatedAtMs: now });
  }
  return updates.reduce((list, r) => upsertById(list, r), recipes);
}

function dataToFullUpsertChanges(d: LocalHouseholdData): SyncChangePayload[] {
  const out: SyncChangePayload[] = [];
  const push = (entityType: SyncEntityType, id: string, obj: unknown, updatedAtMs: number) => {
    out.push({ entityType, entityId: id, op: "upsert", payload: obj as Record<string, unknown>, updatedAtMs });
  };
  d.zones.forEach((z) => push("storage_zone", z.id, z, z.updatedAtMs));
  d.cookware.forEach((c) => push("cookware_item", c.id, c, c.updatedAtMs));
  d.recipes.forEach((r) => push("recipe", r.id, r, r.updatedAtMs));
  push("user_profile", d.profile.id, d.profile, d.profile.updatedAtMs);
  push("app_preferences", d.preferences.id, d.preferences, d.preferences.updatedAtMs);
  d.barcodes.forEach((b) => push("barcode_catalog", b.id, b, b.updatedAtMs));
  d.items.forEach((i) => push("inventory_item", i.id, i, i.updatedAtMs));
  d.mealPlans.forEach((m) => push("meal_plan_entry", m.id, m, m.updatedAtMs));
  d.consumables.forEach((c) => push("consumable", c.id, c, c.updatedAtMs));
  d.aliases.forEach((a) => push("ingredient_alias", a.id, a, a.createdAtMs));
  d.activityLogs.slice(-150).forEach((l) => push("activity_log", l.id, l, l.createdAtMs));
  return out;
}

export interface FreshGridContextValue {
  authenticated: boolean;
  authChecked: boolean;
  passphraseConfigured: boolean;
  deviceId: string;
  data: LocalHouseholdData;
  selectedTab: AppTab;
  setSelectedTab: (tab: AppTab) => void;
  colorScheme: "system" | "light" | "dark";
  setColorScheme: (s: "system" | "light" | "dark") => void;
  syncState: SyncConnectionState;
  lastSyncedAtMs: number | null;
  pendingOutboxCount: number;
  lastServerSeq: number;
  syncError: string | null;
  aiConfig: AIConfigPublicSummary | null;
  barcodeConfig: BarcodeConfigPublicSummary | null;
  login: (passphrase: string) => Promise<void>;
  logout: () => Promise<void>;
  syncNow: () => Promise<void>;
  forceRefreshFromCloud: () => Promise<void>;
  refreshServiceConfigs: () => Promise<void>;
  aiSettingsRequestNonce: number;
  openCloudAISettings: () => void;
  cleanupWebSeedRecipes: () => number;
  loadBuiltInSeedRecipes: () => number;

  // Inventory & zones
  saveItem: (item: InventoryItem, isNew?: boolean) => void;
  markItemConsumed: (itemId: string) => void;
  markItemDiscarded: (itemId: string) => void;
  deleteItem: (itemId: string) => void;
  saveZone: (zone: StorageZone) => void;
  reorderZones: (ordered: StorageZone[]) => void;
  archiveZone: (zoneId: string, migrateToZoneId: string | null) => void;
  upsertBarcodeCatalog: (entry: BarcodeCatalogEntry) => void;

  // Recipes & folders
  upsertRecipe: (recipe: RecipeRecord) => void;
  deleteRecipe: (recipeId: string) => void;
  toggleRecipeFavorite: (recipeId: string) => void;
  updateRecipeFolder: (recipeId: string, folderName: string) => void;
  updateRecipeLibraryTitle: (title: string) => void;
  addRecipeFolder: (name: string) => string | null;
  renameRecipeFolder: (oldName: string, newName: string) => void;
  deleteRecipeFolder: (name: string) => void;

  // Meal plan + inventory coordinator
  ensureDateSlots: (dateKey: string) => MealPlanEntry[];
  assignRecipeToPlan: (opts: {
    dateKey: string;
    slot: MealSlot;
    targetEntryId?: string | null;
    recipe: RecipeRecord;
    servings: number;
    markCompleted: boolean;
    deductInventory: boolean;
  }) => MealSyncOutcome;
  assignCustomMealToPlan: (opts: {
    dateKey: string;
    slot: MealSlot;
    targetEntryId?: string | null;
    title: string;
    nutrition: NutritionSnapshot;
    markCompleted: boolean;
  }) => MealSyncOutcome;
  completePlanEntrySilently: (entryId: string, deductInventory?: boolean) => MealSyncOutcome | null;
  uncompletePlanEntry: (entryId: string) => MealSyncOutcome | null;
  removePlanEntryWithRollback: (entryId: string) => MealSyncOutcome | null;
  setPlanSlotSkippedWithRollback: (dateKey: string, slot: MealSlot, isSkipped: boolean) => MealSyncOutcome | null;
  buildAdjustmentCandidatesForEntry: (recipe: RecipeRecord, servings: number, existingSnapshot: AppliedInventoryDeduction[]) => DeductionCandidate[];
  completeRecipeWithSheet: (opts: {
    recipe: RecipeRecord;
    dateKey: string;
    slot: MealSlot;
    targetEntryId?: string | null;
    loggedServings: number;
    logToPlan: boolean;
    candidates: DeductionCandidate[];
  }) => MealSyncOutcome;

  // Kitchen settings
  toggleCookwareOwned: (id: string) => void;
  addCustomCookware: (name: string, category: CookwareItem["categoryRaw"]) => void;
  deleteCustomCookware: (id: string) => void;
  upsertConsumable: (item: ConsumableCountdown) => void;
  deleteConsumable: (id: string) => void;
  markConsumableReplaced: (id: string) => void;
  undoConsumableReplace: (id: string) => void;
  addIngredientAlias: (recipeTerm: string, inventoryTerm: string) => boolean;
  deleteIngredientAlias: (id: string) => void;
  updateProfile: (patch: Partial<UserProfileSettings>) => void;
  updateThemeColor: (color: AppThemeColor) => void;
  todayRemainingNutritionBudget: () => NutritionSnapshot;
}

const FreshGridContext = createContext<FreshGridContextValue | null>(null);

export function FreshGridProvider({ children }: { children: React.ReactNode }) {
  const deviceId = useMemo(() => getOrCreateDeviceId(), []);
  const [authenticated, setAuthenticated] = useState(false);
  const [authChecked, setAuthChecked] = useState(false);
  const [passphraseConfigured, setPassphraseConfigured] = useState(true);

  const [data, setData] = useState<LocalHouseholdData>(() => loadCachedData());
  const dataRef = useRef<LocalHouseholdData>(data);
  dataRef.current = data;

  const [selectedTab, setSelectedTab] = useState<AppTab>(() => {
    const initial = loadCachedData().profile.defaultLaunchTabRaw;
    return initial === "recommend" ? "recommend" : "fridge";
  });

  const [colorScheme, setColorSchemeState] = useState<"system" | "light" | "dark">(() => {
    const saved = localStorage.getItem(SCHEME_KEY);
    return saved === "light" || saved === "dark" ? saved : "system";
  });

  const [syncState, setSyncState] = useState<SyncConnectionState>("idle");
  const [lastSyncedAtMs, setLastSyncedAtMs] = useState<number | null>(null);
  const [syncError, setSyncError] = useState<string | null>(null);
  const [lastServerSeq, setLastServerSeq] = useState<number>(() => {
    const s = Number(localStorage.getItem(SEQ_KEY) ?? 0);
    return Number.isFinite(s) ? s : 0;
  });
  const lastSeqRef = useRef(lastServerSeq);
  lastSeqRef.current = lastServerSeq;

  const outboxRef = useRef<SyncChangePayload[]>(loadOutbox());
  const [pendingOutboxCount, setPendingOutboxCount] = useState(outboxRef.current.length);

  const [aiConfig, setAiConfig] = useState<AIConfigPublicSummary | null>(null);
  const [barcodeConfig, setBarcodeConfig] = useState<BarcodeConfigPublicSummary | null>(null);
  const [aiSettingsRequestNonce, setAiSettingsRequestNonce] = useState(0);

  const openCloudAISettings = useCallback(() => {
    setSelectedTab("kitchen");
    setAiSettingsRequestNonce((n) => n + 1);
  }, []);

  const pushTimerRef = useRef<number | null>(null);
  const wsRef = useRef<WebSocket | null>(null);
  const syncingRef = useRef(false);
  const syncAgainRef = useRef(false);

  // Sync theme color and dark/light attribute onto <html>
  useEffect(() => {
    const root = document.documentElement;
    root.setAttribute("data-theme", data.preferences.themeColor || "sage");
    const mq = window.matchMedia("(prefers-color-scheme: dark)");
    const apply = () => {
      const dark = colorScheme === "dark" || (colorScheme === "system" && mq.matches);
      root.setAttribute("data-color-scheme", dark ? "dark" : "light");
    };
    apply();
    mq.addEventListener("change", apply);
    return () => mq.removeEventListener("change", apply);
  }, [data.preferences.themeColor, colorScheme]);

  const setColorScheme = useCallback((s: "system" | "light" | "dark") => {
    setColorSchemeState(s);
    localStorage.setItem(SCHEME_KEY, s);
  }, []);

  // Persist local cache
  useEffect(() => {
    try {
      localStorage.setItem(CACHE_KEY, JSON.stringify(data));
    } catch {
      // ignore quota errors
    }
  }, [data]);

  const persistOutbox = useCallback(() => {
    setPendingOutboxCount(outboxRef.current.length);
    try {
      localStorage.setItem(OUTBOX_KEY, JSON.stringify(outboxRef.current));
    } catch {
      // ignore
    }
  }, []);

  const refreshServiceConfigs = useCallback(async () => {
    try {
      const cfg = await apiClient.getServiceConfigs();
      setAiConfig(cfg.ai);
      setBarcodeConfig(cfg.barcode);
    } catch {
      // ignore offline
    }
  }, []);

  const flushOutboxAndPull = useCallback(async () => {
    if (syncingRef.current) {
      syncAgainRef.current = true;
      return;
    }
    syncingRef.current = true;
    setSyncState("syncing");
    setSyncError(null);
    try {
      // 1. Push pending outbox
      if (outboxRef.current.length > 0) {
        const batch = [...outboxRef.current];
        const res = await apiClient.push(deviceId, batch);
        // A cleanup may replace an in-flight upsert with a tombstone for the same ID.
        const sent = new Set(batch);
        outboxRef.current = outboxRef.current.filter((change) => !sent.has(change));
        persistOutbox();
        if (Object.keys(res.remappedIds).length > 0) {
          // Force full snapshot pull if built-in IDs remapped
          const boot = await apiClient.bootstrap(deviceId, "replace_local", []);
          const fresh = applyRemoteChangesToData(
            {
              zones: [],
              items: [],
              recipes: [],
              mealPlans: [],
              cookware: [],
              barcodes: [],
              profile: dataRef.current.profile,
              activityLogs: [],
              consumables: [],
              aliases: [],
              preferences: dataRef.current.preferences,
            },
            boot.entities,
          );
          setData(fresh);
          setLastServerSeq(boot.latestSeq);
          localStorage.setItem(SEQ_KEY, String(boot.latestSeq));
          setLastSyncedAtMs(Date.now());
          setSyncState(wsRef.current?.readyState === WebSocket.OPEN ? "live" : "idle");
          return;
        }
      }

      // 2. Pull incremental deltas
      let hasMore = true;
      let cursor = lastSeqRef.current;
      const incoming: SyncChangeRecord[] = [];

      while (hasMore) {
        const pulled = await apiClient.pull(cursor, 500);
        incoming.push(...pulled.changes);
        cursor = Math.max(cursor, pulled.latestSeq);
        hasMore = pulled.hasMore;
      }

      if (incoming.length) {
        // Do not overwrite an edit or cleanup made while the request was in flight.
        const pending = new Set(outboxRef.current.map((c) => c.entityType + ":" + c.entityId));
        const remote = incoming.filter((c) => !pending.has(c.entityType + ":" + c.entityId));
        setData((prev) => applyRemoteChangesToData(prev, remote));
      }
      if (cursor !== lastSeqRef.current) {
        setLastServerSeq(cursor);
        localStorage.setItem(SEQ_KEY, String(cursor));
      }
      setLastSyncedAtMs(Date.now());
      setSyncState(wsRef.current?.readyState === WebSocket.OPEN ? "live" : "idle");
    } catch (err) {
      const msg = err instanceof Error ? err.message : "同步失败";
      if ((err as { status?: number })?.status === 401) {
        setAuthenticated(false);
      }
      setSyncError(msg);
      setSyncState(navigator.onLine ? "error" : "offline");
    } finally {
      syncingRef.current = false;
      if (syncAgainRef.current) {
        syncAgainRef.current = false;
        void flushOutboxAndPull();
      }
    }
  }, [deviceId, persistOutbox]);

  const queueChanges = useCallback(
    (incoming: SyncChangePayload[]) => {
      if (incoming.length === 0) return;
      // Coalesce latest mutation per entity in outbox
      const map = new Map<string, SyncChangePayload>();
      for (const c of outboxRef.current) map.set(`${c.entityType}:${c.entityId}`, c);
      for (const c of incoming) map.set(`${c.entityType}:${c.entityId}`, c);
      outboxRef.current = Array.from(map.values());
      persistOutbox();

      if (authenticated) {
        if (pushTimerRef.current) window.clearTimeout(pushTimerRef.current);
        pushTimerRef.current = window.setTimeout(() => {
          void flushOutboxAndPull();
        }, 320);
      }
    },
    [authenticated, flushOutboxAndPull, persistOutbox],
  );

  // Initial session check
  useEffect(() => {
    let active = true;
    apiClient
      .getSession()
      .then((s) => {
        if (!active) return;
        setPassphraseConfigured(s.passphraseConfigured);
        setAuthenticated(s.authenticated);
        setAuthChecked(true);
      })
      .catch(() => {
        if (!active) return;
        setAuthChecked(true);
      });
    return () => {
      active = false;
    };
  }, []);

  // Bootstrap cloud sync + WebSocket live channel once authenticated
  useEffect(() => {
    if (!authenticated) {
      if (wsRef.current) {
        wsRef.current.close();
        wsRef.current = null;
      }
      return;
    }

    let cancelled = false;
    let reconnectTimer: number | null = null;
    let attempt = 0;

    const initialHydrate = async () => {
      setSyncState("syncing");
      try {
        await refreshServiceConfigs();
        const status = await apiClient.getSyncStatus();
        if (cancelled) return;

        if (status.latestSeq === 0 && status.activeEntityCount === 0) {
          // Brand new empty cloud: initialize base zones/cookware/profile/prefs without auto-injecting 24 seed recipes
          const baseOnly: LocalHouseholdData = { ...dataRef.current, recipes: [] };
          const allChanges = dataToFullUpsertChanges(baseOnly);
          const boot = await apiClient.bootstrap(deviceId, "merge", allChanges);
          if (!cancelled) {
            setLastServerSeq(boot.latestSeq);
            localStorage.setItem(SEQ_KEY, String(boot.latestSeq));
            setLastSyncedAtMs(Date.now());
          }
        } else if (lastSeqRef.current === 0) {
          // Existing cloud data + fresh browser: pull authoritative cloud snapshot verbatim
          const boot = await apiClient.bootstrap(deviceId, "replace_local", []);
          if (!cancelled && boot.entities.length > 0) {
            const hydrated = applyRemoteChangesToData(
              {
                zones: [],
                items: [],
                recipes: [],
                mealPlans: [],
                cookware: [],
                barcodes: [],
                profile: createDefaultProfile(),
                activityLogs: [],
                consumables: [],
                aliases: [],
                preferences: createDefaultPreferences(),
              },
              boot.entities,
            );
            setData({
              ...hydrated,
              zones: hydrated.zones.length ? hydrated.zones : createDefaultZones(),
              cookware: hydrated.cookware.length ? hydrated.cookware : createDefaultCookware(),
              recipes: hydrated.recipes,
            });
            setLastServerSeq(boot.latestSeq);
            localStorage.setItem(SEQ_KEY, String(boot.latestSeq));
            setLastSyncedAtMs(Date.now());
          }
        } else {
          await flushOutboxAndPull();
        }
      } catch (err) {
        if (!cancelled) {
          setSyncError(err instanceof Error ? err.message : "初始化同步失败");
          setSyncState("error");
        }
      }
    };

    const connectWs = () => {
      if (cancelled) return;
      const proto = window.location.protocol === "https:" ? "wss:" : "ws:";
      const wsUrl = `${proto}//${window.location.host}/ws?deviceId=${encodeURIComponent(deviceId)}`;
      const ws = new WebSocket(wsUrl);
      wsRef.current = ws;

      ws.onopen = () => {
        attempt = 0;
        setSyncState("live");
      };
      ws.onmessage = (evt) => {
        try {
          const msg = JSON.parse(String(evt.data)) as { type?: string; latestSeq?: number };
          if (msg.type === "sync_available") {
            void flushOutboxAndPull();
          } else if (msg.type === "config_updated") {
            void refreshServiceConfigs();
          }
        } catch {
          // ignore
        }
      };
      ws.onclose = () => {
        if (cancelled) return;
        setSyncState(navigator.onLine ? "idle" : "offline");
        const delay = Math.min(15_000, 1000 * Math.pow(2, attempt++));
        reconnectTimer = window.setTimeout(connectWs, delay);
      };
    };

    void initialHydrate().then(() => {
      if (!cancelled) connectWs();
    });

    const onFocus = () => {
      if (document.visibilityState === "visible") void flushOutboxAndPull();
    };
    const onOnline = () => void flushOutboxAndPull();
    document.addEventListener("visibilitychange", onFocus);
    window.addEventListener("online", onOnline);

    return () => {
      cancelled = true;
      if (reconnectTimer) window.clearTimeout(reconnectTimer);
      document.removeEventListener("visibilitychange", onFocus);
      window.removeEventListener("online", onOnline);
      wsRef.current?.close();
      wsRef.current = null;
    };
  }, [authenticated, deviceId, flushOutboxAndPull, refreshServiceConfigs]);

  const login = useCallback(
    async (passphrase: string) => {
      await apiClient.login(passphrase, deviceId);
      setAuthenticated(true);
    },
    [deviceId],
  );

  const logout = useCallback(async () => {
    await apiClient.logout();
    setAuthenticated(false);
    wsRef.current?.close();
    wsRef.current = null;
  }, []);

  // MARK: - Domain Mutations

  const saveItem = useCallback(
    (item: InventoryItem, isNew = false) => {
      const now = Date.now();
      const stamped: InventoryItem = { ...item, updatedAtMs: now };
      const changes: SyncChangePayload[] = [
        { entityType: "inventory_item", entityId: stamped.id, op: "upsert", payload: stamped as unknown as Record<string, unknown>, updatedAtMs: now },
      ];
      let nextLogs = dataRef.current.activityLogs;
      if (isNew) {
        const log: InventoryActivityLog = {
          id: makeId(),
          itemId: stamped.id,
          itemNameSnapshot: stamped.name,
          actionRaw: "added",
          deltaQuantity: stamped.measureModeRaw === "exact" ? stamped.quantity : null,
          unitRaw: stamped.measureModeRaw === "exact" ? stamped.unitRaw : null,
          priceSnapshot: stamped.totalPrice ?? stamped.unitPrice,
          createdAtMs: now,
        };
        nextLogs = [...nextLogs, log].slice(-300);
        changes.push({ entityType: "activity_log", entityId: log.id, op: "upsert", payload: log as unknown as Record<string, unknown>, updatedAtMs: now });
      }
      setData((prev) => ({ ...prev, items: upsertById(prev.items, stamped), activityLogs: nextLogs }));
      queueChanges(changes);
    },
    [queueChanges],
  );

  const markItemConsumed = useCallback(
    (itemId: string) => {
      const target = dataRef.current.items.find((i) => i.id === itemId);
      if (!target) return;
      const now = Date.now();
      const updated: InventoryItem = {
        ...target,
        statusRaw: "consumed",
        quantity: target.measureModeRaw === "exact" ? 0 : target.quantity,
        fuzzyLevelRaw: target.measureModeRaw === "exact" ? target.fuzzyLevelRaw : "empty",
        remainingPercent: target.measureModeRaw === "exact" ? target.remainingPercent : 0,
        updatedAtMs: now,
      };
      const log: InventoryActivityLog = {
        id: makeId(),
        itemId: updated.id,
        itemNameSnapshot: updated.name,
        actionRaw: "consumedAll",
        deltaQuantity: target.measureModeRaw === "exact" ? -target.quantity : null,
        unitRaw: target.measureModeRaw === "exact" ? target.unitRaw : null,
        priceSnapshot: target.totalPrice ?? target.unitPrice,
        createdAtMs: now,
      };
      setData((prev) => ({
        ...prev,
        items: upsertById(prev.items, updated),
        activityLogs: [...prev.activityLogs, log].slice(-300),
      }));
      queueChanges([
        { entityType: "inventory_item", entityId: updated.id, op: "upsert", payload: updated as unknown as Record<string, unknown>, updatedAtMs: now },
        { entityType: "activity_log", entityId: log.id, op: "upsert", payload: log as unknown as Record<string, unknown>, updatedAtMs: now },
      ]);
    },
    [queueChanges],
  );

  const markItemDiscarded = useCallback(
    (itemId: string) => {
      const target = dataRef.current.items.find((i) => i.id === itemId);
      if (!target) return;
      const now = Date.now();
      const updated: InventoryItem = { ...target, statusRaw: "discarded", updatedAtMs: now };
      const log: InventoryActivityLog = {
        id: makeId(),
        itemId: updated.id,
        itemNameSnapshot: updated.name,
        actionRaw: "discardedExpired",
        deltaQuantity: target.measureModeRaw === "exact" ? -target.quantity : null,
        unitRaw: target.measureModeRaw === "exact" ? target.unitRaw : null,
        priceSnapshot: target.totalPrice ?? target.unitPrice,
        createdAtMs: now,
      };
      setData((prev) => ({
        ...prev,
        items: upsertById(prev.items, updated),
        activityLogs: [...prev.activityLogs, log].slice(-300),
      }));
      queueChanges([
        { entityType: "inventory_item", entityId: updated.id, op: "upsert", payload: updated as unknown as Record<string, unknown>, updatedAtMs: now },
        { entityType: "activity_log", entityId: log.id, op: "upsert", payload: log as unknown as Record<string, unknown>, updatedAtMs: now },
      ]);
    },
    [queueChanges],
  );

  const deleteItem = useCallback(
    (itemId: string) => {
      const now = Date.now();
      setData((prev) => ({ ...prev, items: removeById(prev.items, itemId) }));
      queueChanges([{ entityType: "inventory_item", entityId: itemId, op: "delete", updatedAtMs: now, deletedAtMs: now }]);
    },
    [queueChanges],
  );

  const saveZone = useCallback(
    (zone: StorageZone) => {
      const now = Date.now();
      const stamped = { ...zone, updatedAtMs: now };
      setData((prev) => ({
        ...prev,
        zones: upsertById(prev.zones, stamped).sort((a, b) => a.sortOrder - b.sortOrder),
      }));
      queueChanges([{ entityType: "storage_zone", entityId: stamped.id, op: "upsert", payload: stamped as unknown as Record<string, unknown>, updatedAtMs: now }]);
    },
    [queueChanges],
  );

  const reorderZones = useCallback(
    (ordered: StorageZone[]) => {
      const now = Date.now();
      const stamped = ordered.map((z, idx) => ({ ...z, sortOrder: idx, updatedAtMs: now }));
      setData((prev) => ({ ...prev, zones: stamped }));
      queueChanges(
        stamped.map((z) => ({
          entityType: "storage_zone",
          entityId: z.id,
          op: "upsert",
          payload: z as unknown as Record<string, unknown>,
          updatedAtMs: now,
        })),
      );
    },
    [queueChanges],
  );

  const archiveZone = useCallback(
    (zoneId: string, migrateToZoneId: string | null) => {
      const now = Date.now();
      const target = dataRef.current.zones.find((z) => z.id === zoneId);
      if (!target) return;
      const archived = { ...target, isArchived: true, updatedAtMs: now };
      const movedItems: InventoryItem[] = [];
      const nextItems = dataRef.current.items.map((item) => {
        if (item.zoneId === zoneId && item.statusRaw === "active") {
          const moved = { ...item, zoneId: migrateToZoneId, updatedAtMs: now };
          movedItems.push(moved);
          return moved;
        }
        return item;
      });
      setData((prev) => ({
        ...prev,
        zones: upsertById(prev.zones, archived),
        items: nextItems,
      }));
      queueChanges([
        { entityType: "storage_zone", entityId: archived.id, op: "upsert", payload: archived as unknown as Record<string, unknown>, updatedAtMs: now },
        ...movedItems.map((i) => ({
          entityType: "inventory_item" as const,
          entityId: i.id,
          op: "upsert" as const,
          payload: i as unknown as Record<string, unknown>,
          updatedAtMs: now,
        })),
      ]);
    },
    [queueChanges],
  );

  const upsertBarcodeCatalog = useCallback(
    (entry: BarcodeCatalogEntry) => {
      const now = Date.now();
      const stamped = { ...entry, updatedAtMs: now };
      setData((prev) => ({ ...prev, barcodes: upsertById(prev.barcodes, stamped) }));
      queueChanges([{ entityType: "barcode_catalog", entityId: stamped.id, op: "upsert", payload: stamped as unknown as Record<string, unknown>, updatedAtMs: now }]);
    },
    [queueChanges],
  );

  // MARK: - Recipes & Folders

  const upsertRecipe = useCallback(
    (recipe: RecipeRecord) => {
      const now = Date.now();
      const stamped = { ...recipe, folderName: recipe.folderName.trim(), updatedAtMs: now };
      const changes: SyncChangePayload[] = [
        { entityType: "recipe", entityId: stamped.id, op: "upsert", payload: stamped as unknown as Record<string, unknown>, updatedAtMs: now },
      ];
      let nextPrefs = dataRef.current.preferences;
      if (stamped.folderName && !nextPrefs.recipeFolders.includes(stamped.folderName)) {
        nextPrefs = {
          ...nextPrefs,
          recipeFolders: [...nextPrefs.recipeFolders, stamped.folderName],
          updatedAtMs: now,
        };
        changes.push({ entityType: "app_preferences", entityId: nextPrefs.id, op: "upsert", payload: nextPrefs as unknown as Record<string, unknown>, updatedAtMs: now });
      }
      setData((prev) => ({ ...prev, recipes: upsertById(prev.recipes, stamped), preferences: nextPrefs }));
      queueChanges(changes);
    },
    [queueChanges],
  );

  const deleteRecipe = useCallback(
    (recipeId: string) => {
      const now = Date.now();
      setData((prev) => ({ ...prev, recipes: removeById(prev.recipes, recipeId) }));
      queueChanges([{ entityType: "recipe", entityId: recipeId, op: "delete", updatedAtMs: now, deletedAtMs: now }]);
    },
    [queueChanges],
  );

  const toggleRecipeFavorite = useCallback(
    (recipeId: string) => {
      const target = dataRef.current.recipes.find((r) => r.id === recipeId);
      if (!target) return;
      const now = Date.now();
      const updated = { ...target, isFavorite: !target.isFavorite, updatedAtMs: now };
      setData((prev) => ({ ...prev, recipes: upsertById(prev.recipes, updated) }));
      queueChanges([{ entityType: "recipe", entityId: updated.id, op: "upsert", payload: updated as unknown as Record<string, unknown>, updatedAtMs: now }]);
    },
    [queueChanges],
  );

  const updateRecipeFolder = useCallback(
    (recipeId: string, folderName: string) => {
      const target = dataRef.current.recipes.find((r) => r.id === recipeId);
      if (!target) return;
      const now = Date.now();
      const cleaned = folderName.trim();
      const updated = { ...target, folderName: cleaned, updatedAtMs: now };
      setData((prev) => ({ ...prev, recipes: upsertById(prev.recipes, updated) }));
      queueChanges([{ entityType: "recipe", entityId: updated.id, op: "upsert", payload: updated as unknown as Record<string, unknown>, updatedAtMs: now }]);
    },
    [queueChanges],
  );

  const updatePreferences = useCallback(
    (patch: Partial<AppPreferences>) => {
      const now = Date.now();
      const next: AppPreferences = { ...dataRef.current.preferences, ...patch, updatedAtMs: now };
      setData((prev) => ({ ...prev, preferences: next }));
      queueChanges([{ entityType: "app_preferences", entityId: next.id, op: "upsert", payload: next as unknown as Record<string, unknown>, updatedAtMs: now }]);
    },
    [queueChanges],
  );

  const updateRecipeLibraryTitle = useCallback(
    (raw: string) => {
      const title = raw.trim().slice(0, 24) || "我的统一菜谱库";
      updatePreferences({ recipeLibraryTitle: title });
    },
    [updatePreferences],
  );

  const addRecipeFolder = useCallback(
    (raw: string): string | null => {
      const cleaned = raw.trim().slice(0, 20);
      if (!cleaned) return null;
      const folders = dataRef.current.preferences.recipeFolders;
      if (!folders.includes(cleaned)) {
        updatePreferences({ recipeFolders: [...folders, cleaned] });
      }
      return cleaned;
    },
    [updatePreferences],
  );

  const renameRecipeFolder = useCallback(
    (oldName: string, newRaw: string) => {
      const cleaned = newRaw.trim().slice(0, 20);
      if (!cleaned || cleaned === oldName) return;
      const now = Date.now();
      const nextFolders = Array.from(
        new Set(dataRef.current.preferences.recipeFolders.map((f) => (f === oldName ? cleaned : f))),
      );
      const nextPrefs: AppPreferences = { ...dataRef.current.preferences, recipeFolders: nextFolders, updatedAtMs: now };
      const touchedRecipes: RecipeRecord[] = [];
      const nextRecipes = dataRef.current.recipes.map((r) => {
        if (r.folderName === oldName) {
          const u = { ...r, folderName: cleaned, updatedAtMs: now };
          touchedRecipes.push(u);
          return u;
        }
        return r;
      });
      setData((prev) => ({ ...prev, preferences: nextPrefs, recipes: nextRecipes }));
      queueChanges([
        { entityType: "app_preferences", entityId: nextPrefs.id, op: "upsert", payload: nextPrefs as unknown as Record<string, unknown>, updatedAtMs: now },
        ...touchedRecipes.map((r) => ({
          entityType: "recipe" as const,
          entityId: r.id,
          op: "upsert" as const,
          payload: r as unknown as Record<string, unknown>,
          updatedAtMs: now,
        })),
      ]);
    },
    [queueChanges],
  );

  const deleteRecipeFolder = useCallback(
    (name: string) => {
      const now = Date.now();
      const nextFolders = dataRef.current.preferences.recipeFolders.filter((f) => f !== name);
      const nextPrefs: AppPreferences = { ...dataRef.current.preferences, recipeFolders: nextFolders, updatedAtMs: now };
      const touchedRecipes: RecipeRecord[] = [];
      const nextRecipes = dataRef.current.recipes.map((r) => {
        if (r.folderName === name) {
          const u = { ...r, folderName: "", updatedAtMs: now };
          touchedRecipes.push(u);
          return u;
        }
        return r;
      });
      setData((prev) => ({ ...prev, preferences: nextPrefs, recipes: nextRecipes }));
      queueChanges([
        { entityType: "app_preferences", entityId: nextPrefs.id, op: "upsert", payload: nextPrefs as unknown as Record<string, unknown>, updatedAtMs: now },
        ...touchedRecipes.map((r) => ({
          entityType: "recipe" as const,
          entityId: r.id,
          op: "upsert" as const,
          payload: r as unknown as Record<string, unknown>,
          updatedAtMs: now,
        })),
      ]);
    },
    [queueChanges],
  );

  // MARK: - Meal Plan + Inventory Coordinator

  const applyDeductionsInMemory = (
    items: InventoryItem[],
    candidates: DeductionCandidate[],
    now: number,
  ): {
    nextItems: InventoryItem[];
    applied: AppliedInventoryDeduction[];
    touchedItems: InventoryItem[];
    logs: InventoryActivityLog[];
  } => {
    const map = new Map(items.map((i) => [i.id, { ...i }]));
    const applied: AppliedInventoryDeduction[] = [];
    const touchedIds = new Set<string>();
    const logs: InventoryActivityLog[] = [];

    for (const c of candidates) {
      if (!c.isSelected) continue;
      const item = map.get(c.itemId);
      if (!item || item.statusRaw !== "active") continue;

      if (item.measureModeRaw === "exact") {
        const req = Math.max(0, c.suggestedDeduction);
        const actual = Math.min(item.quantity, Math.round(req * 10) / 10);
        if (actual <= 0.001) continue;
        const remaining = Math.max(0, Math.round((item.quantity - actual) * 10) / 10);
        const exhausted = remaining <= 0.001;
        item.quantity = remaining;
        if (exhausted) item.statusRaw = "consumed";
        item.updatedAtMs = now;
        touchedIds.add(item.id);
        logs.push({
          id: makeId(), itemId: item.id, itemNameSnapshot: item.name,
          actionRaw: exhausted ? "consumedAll" : "deducted",
          deltaQuantity: -actual, unitRaw: item.unitRaw, priceSnapshot: null, createdAtMs: now,
        });
        applied.push({
          itemId: item.id, itemName: item.name, measureMode: "exact",
          deductedQuantity: actual, unit: item.unitRaw, wasExhausted: exhausted,
        });
      } else if (item.measureModeRaw === "fuzzyLevel") {
        if (c.targetFuzzyLevel === item.fuzzyLevelRaw) continue;
        const prev = item.fuzzyLevelRaw;
        item.fuzzyLevelRaw = c.targetFuzzyLevel;
        const exhausted = c.targetFuzzyLevel === "empty";
        if (exhausted) item.statusRaw = "consumed";
        item.updatedAtMs = now;
        touchedIds.add(item.id);
        logs.push({
          id: makeId(), itemId: item.id, itemNameSnapshot: item.name,
          actionRaw: exhausted ? "consumedAll" : "deducted",
          deltaQuantity: null, unitRaw: null, priceSnapshot: null, createdAtMs: now,
        });
        applied.push({
          itemId: item.id, itemName: item.name, measureMode: "fuzzyLevel",
          deductedQuantity: 0, unit: item.unitRaw, previousFuzzyLevel: prev, wasExhausted: exhausted,
        });
      } else {
        const clamped = Math.max(0, Math.min(100, c.targetPercent));
        if (clamped === item.remainingPercent) continue;
        const prev = item.remainingPercent;
        item.remainingPercent = clamped;
        const exhausted = clamped === 0;
        if (exhausted) item.statusRaw = "consumed";
        item.updatedAtMs = now;
        touchedIds.add(item.id);
        logs.push({
          id: makeId(), itemId: item.id, itemNameSnapshot: item.name,
          actionRaw: exhausted ? "consumedAll" : "deducted",
          deltaQuantity: null, unitRaw: null, priceSnapshot: null, createdAtMs: now,
        });
        applied.push({
          itemId: item.id, itemName: item.name, measureMode: "percentage",
          deductedQuantity: 0, unit: item.unitRaw, previousPercent: prev, wasExhausted: exhausted,
        });
      }
    }
    return {
      nextItems: Array.from(map.values()),
      applied,
      touchedItems: Array.from(touchedIds).map((id) => map.get(id)!),
      logs,
    };
  };

  const restoreDeductionsInMemory = (
    items: InventoryItem[],
    records: AppliedInventoryDeduction[],
    now: number,
  ): { nextItems: InventoryItem[]; restoredCount: number; touchedItems: InventoryItem[] } => {
    if (records.length === 0) return { nextItems: items, restoredCount: 0, touchedItems: [] };
    const map = new Map(items.map((i) => [i.id, { ...i }]));
    let restoredCount = 0;
    const touchedIds = new Set<string>();

    for (const r of records) {
      const item = map.get(r.itemId);
      if (!item || item.statusRaw === "discarded") continue;
      if (r.measureMode === "exact" && r.deductedQuantity > 0.001) {
        const delta = convertAmountIfCompatible(r.deductedQuantity, r.unit, item.unitRaw) ?? r.deductedQuantity;
        item.quantity = Math.max(0, Math.round((item.quantity + delta) * 10) / 10);
        if (item.statusRaw === "consumed" && item.quantity > 0.001) item.statusRaw = "active";
        item.updatedAtMs = now;
        touchedIds.add(item.id);
        restoredCount += 1;
      } else if (r.measureMode === "fuzzyLevel" && r.previousFuzzyLevel) {
        item.fuzzyLevelRaw = r.previousFuzzyLevel;
        if (item.statusRaw === "consumed" && r.previousFuzzyLevel !== "empty") item.statusRaw = "active";
        item.updatedAtMs = now;
        touchedIds.add(item.id);
        restoredCount += 1;
      } else if (r.measureMode === "percentage" && r.previousPercent !== undefined && r.previousPercent !== null) {
        item.remainingPercent = Math.max(0, Math.min(100, r.previousPercent));
        if (item.statusRaw === "consumed" && item.remainingPercent > 0) item.statusRaw = "active";
        item.updatedAtMs = now;
        touchedIds.add(item.id);
        restoredCount += 1;
      }
    }
    return {
      nextItems: Array.from(map.values()),
      restoredCount,
      touchedItems: Array.from(touchedIds).map((id) => map.get(id)!),
    };
  };

  const ensureDateSlots = useCallback(
    (dateKey: string): MealPlanEntry[] => {
      const existing = dataRef.current.mealPlans.filter((e) => e.dateKey === dateKey);
      const present = new Set(existing.map((e) => e.slotRaw));
      const created: MealPlanEntry[] = [];
      const now = Date.now();
      for (const slot of MEAL_SLOTS_ORDER) {
        if (!present.has(slot)) {
          created.push({
            id: makeId(),
            dateKey,
            slotRaw: slot,
            sortOrder: 0,
            isSkipped: slot === "snack",
            recipeId: null,
            customTitle: null,
            servings: 1,
            kcal: 0,
            proteinG: 0,
            carbsG: 0,
            fatG: 0,
            isCompleted: false,
            inventoryDeducted: false,
            deductionSnapshot: [],
            updatedAtMs: now,
          });
        }
      }
      if (created.length > 0) {
        setData((prev) => ({ ...prev, mealPlans: [...prev.mealPlans, ...created] }));
        queueChanges(
          created.map((e) => ({
            entityType: "meal_plan_entry",
            entityId: e.id,
            op: "upsert",
            payload: e as unknown as Record<string, unknown>,
            updatedAtMs: now,
          })),
        );
      }
      return [...existing, ...created];
    },
    [queueChanges],
  );

  const completePlanEntrySilently = useCallback(
    (entryId: string, deductInventory = true): MealSyncOutcome | null => {
      const entry = dataRef.current.mealPlans.find((e) => e.id === entryId);
      if (!entry) return null;
      const now = Date.now();
      const slotTitle = MEAL_SLOT_META[entry.slotRaw].title;

      if (entry.isCompleted) {
        return {
          entryId: entry.id, recipeId: entry.recipeId, dateKey: entry.dateKey, slot: entry.slotRaw,
          servings: entry.servings, deductedItemsCount: 0, restoredItemsCount: 0, skippedManualCount: 0,
          summaryText: "该餐次已完成打卡", canAdjust: Boolean(entry.recipeId), canUndoComplete: false,
        };
      }

      const recipe = entry.recipeId ? dataRef.current.recipes.find((r) => r.id === entry.recipeId) : null;
      if (deductInventory && !entry.inventoryDeducted && recipe) {
        const plan = buildSilentDeductionPlan(recipe, entry.servings, dataRef.current.items, dataRef.current.aliases);
        const { nextItems, applied, touchedItems, logs } = applyDeductionsInMemory(
          dataRef.current.items,
          plan.autoCandidates,
          now,
        );
        const updatedEntry: MealPlanEntry = {
          ...entry,
          isCompleted: true,
          inventoryDeducted: applied.length > 0,
          deductionSnapshot: applied,
          updatedAtMs: now,
        };
        const updatedRecipe =
          applied.length > 0 ? { ...recipe, cookedCount: recipe.cookedCount + 1, updatedAtMs: now } : null;

        setData((prev) => ({
          ...prev,
          items: nextItems,
          mealPlans: upsertById(prev.mealPlans, updatedEntry),
          recipes: updatedRecipe ? upsertById(prev.recipes, updatedRecipe) : prev.recipes,
          activityLogs: [...prev.activityLogs, ...logs].slice(-300),
        }));

        const changes: SyncChangePayload[] = [
          { entityType: "meal_plan_entry", entityId: updatedEntry.id, op: "upsert", payload: updatedEntry as unknown as Record<string, unknown>, updatedAtMs: now },
          ...touchedItems.map((i) => ({ entityType: "inventory_item" as const, entityId: i.id, op: "upsert" as const, payload: i as unknown as Record<string, unknown>, updatedAtMs: now })),
          ...logs.map((l) => ({ entityType: "activity_log" as const, entityId: l.id, op: "upsert" as const, payload: l as unknown as Record<string, unknown>, updatedAtMs: now })),
        ];
        if (updatedRecipe) {
          changes.push({ entityType: "recipe", entityId: updatedRecipe.id, op: "upsert", payload: updatedRecipe as unknown as Record<string, unknown>, updatedAtMs: now });
        }
        queueChanges(changes);

        const summaryText =
          applied.length > 0 && plan.skippedManualCount > 0
            ? `已扣 ${applied.length} 项库存，另有 ${plan.skippedManualCount} 项待核对`
            : applied.length > 0
              ? `已扣 ${applied.length} 项库存并计入${slotTitle}`
              : plan.skippedManualCount > 0
                ? `已记入${slotTitle}，${plan.skippedManualCount} 项替代或酱料待核对`
                : `已记入${slotTitle}，库内暂无可自动扣减主料`;

        return {
          entryId: updatedEntry.id, recipeId: recipe.id, dateKey: entry.dateKey, slot: entry.slotRaw,
          servings: entry.servings, deductedItemsCount: applied.length, restoredItemsCount: 0,
          skippedManualCount: plan.skippedManualCount, summaryText, canAdjust: true, canUndoComplete: true,
        };
      }

      const updatedEntry: MealPlanEntry = { ...entry, isCompleted: true, updatedAtMs: now };
      setData((prev) => ({ ...prev, mealPlans: upsertById(prev.mealPlans, updatedEntry) }));
      queueChanges([{ entityType: "meal_plan_entry", entityId: updatedEntry.id, op: "upsert", payload: updatedEntry as unknown as Record<string, unknown>, updatedAtMs: now }]);
      return {
        entryId: updatedEntry.id, recipeId: entry.recipeId, dateKey: entry.dateKey, slot: entry.slotRaw,
        servings: entry.servings, deductedItemsCount: 0, restoredItemsCount: 0, skippedManualCount: 0,
        summaryText: entry.recipeId ? "已仅记热量，未扣减库存" : `已记入${slotTitle}热量`,
        canAdjust: Boolean(entry.recipeId), canUndoComplete: true,
      };
    },
    [queueChanges],
  );

  const uncompletePlanEntry = useCallback(
    (entryId: string): MealSyncOutcome | null => {
      const entry = dataRef.current.mealPlans.find((e) => e.id === entryId);
      if (!entry || !entry.isCompleted) return null;
      const now = Date.now();
      const { nextItems, restoredCount, touchedItems } = entry.inventoryDeducted
        ? restoreDeductionsInMemory(dataRef.current.items, entry.deductionSnapshot, now)
        : { nextItems: dataRef.current.items, restoredCount: 0, touchedItems: [] };

      const recipe = entry.inventoryDeducted && entry.recipeId
        ? dataRef.current.recipes.find((r) => r.id === entry.recipeId)
        : null;
      const updatedRecipe = recipe
        ? { ...recipe, cookedCount: Math.max(0, recipe.cookedCount - 1), updatedAtMs: now }
        : null;

      const updatedEntry: MealPlanEntry = {
        ...entry,
        isCompleted: false,
        inventoryDeducted: false,
        deductionSnapshot: [],
        updatedAtMs: now,
      };
      setData((prev) => ({
        ...prev,
        items: nextItems,
        mealPlans: upsertById(prev.mealPlans, updatedEntry),
        recipes: updatedRecipe ? upsertById(prev.recipes, updatedRecipe) : prev.recipes,
      }));
      const changes: SyncChangePayload[] = [
        { entityType: "meal_plan_entry", entityId: updatedEntry.id, op: "upsert", payload: updatedEntry as unknown as Record<string, unknown>, updatedAtMs: now },
        ...touchedItems.map((i) => ({ entityType: "inventory_item" as const, entityId: i.id, op: "upsert" as const, payload: i as unknown as Record<string, unknown>, updatedAtMs: now })),
      ];
      if (updatedRecipe) {
        changes.push({ entityType: "recipe", entityId: updatedRecipe.id, op: "upsert", payload: updatedRecipe as unknown as Record<string, unknown>, updatedAtMs: now });
      }
      queueChanges(changes);
      return {
        entryId: updatedEntry.id, recipeId: entry.recipeId, dateKey: entry.dateKey, slot: entry.slotRaw,
        servings: entry.servings, deductedItemsCount: 0, restoredItemsCount: restoredCount, skippedManualCount: 0,
        summaryText: restoredCount > 0 ? `已取消勾选并退回 ${restoredCount} 项库存` : `已取消${MEAL_SLOT_META[entry.slotRaw].title}食用标记`,
        canAdjust: false, canUndoComplete: false,
      };
    },
    [queueChanges],
  );

  const removePlanEntryWithRollback = useCallback(
    (entryId: string): MealSyncOutcome | null => {
      const entry = dataRef.current.mealPlans.find((e) => e.id === entryId);
      if (!entry) return null;
      const now = Date.now();
      const { nextItems, restoredCount, touchedItems } = entry.inventoryDeducted
        ? restoreDeductionsInMemory(dataRef.current.items, entry.deductionSnapshot, now)
        : { nextItems: dataRef.current.items, restoredCount: 0, touchedItems: [] };

      const siblings = dataRef.current.mealPlans.filter(
        (e) => e.dateKey === entry.dateKey && e.slotRaw === entry.slotRaw,
      );
      const changes: SyncChangePayload[] = touchedItems.map((i) => ({
        entityType: "inventory_item", entityId: i.id, op: "upsert", payload: i as unknown as Record<string, unknown>, updatedAtMs: now,
      }));

      let nextPlans: MealPlanEntry[];
      if (siblings.length <= 1) {
        const cleared: MealPlanEntry = {
          ...entry, recipeId: null, customTitle: null, servings: 1, kcal: 0, proteinG: 0, carbsG: 0, fatG: 0,
          isCompleted: false, inventoryDeducted: false, deductionSnapshot: [], updatedAtMs: now,
        };
        nextPlans = upsertById(dataRef.current.mealPlans, cleared);
        changes.push({ entityType: "meal_plan_entry", entityId: cleared.id, op: "upsert", payload: cleared as unknown as Record<string, unknown>, updatedAtMs: now });
      } else {
        nextPlans = removeById(dataRef.current.mealPlans, entry.id);
        changes.push({ entityType: "meal_plan_entry", entityId: entry.id, op: "delete", updatedAtMs: now, deletedAtMs: now });
      }

      const recipes = undoRecipeDeductions(dataRef.current.recipes, [entry], now, changes);
      setData((prev) => ({ ...prev, items: nextItems, mealPlans: nextPlans, recipes }));
      queueChanges(changes);
      return {
        entryId: null, recipeId: null, dateKey: entry.dateKey, slot: entry.slotRaw, servings: entry.servings,
        deductedItemsCount: 0, restoredItemsCount: restoredCount, skippedManualCount: 0,
        summaryText: restoredCount > 0 ? `已移除该菜并退回 ${restoredCount} 项库存` : `已从${MEAL_SLOT_META[entry.slotRaw].title}移除该菜`,
        canAdjust: false, canUndoComplete: false,
      };
    },
    [queueChanges],
  );

  const setPlanSlotSkippedWithRollback = useCallback(
    (dateKey: string, slot: MealSlot, isSkipped: boolean): MealSyncOutcome | null => {
      const now = Date.now();
      ensureDateSlots(dateKey);
      let workingItems = dataRef.current.items;
      let restoredTotal = 0;
      const touchedItemsMap = new Map<string, InventoryItem>();
      const touchedEntries: MealPlanEntry[] = [];

      const nextPlans = dataRef.current.mealPlans.map((entry) => {
        if (entry.dateKey !== dateKey || entry.slotRaw !== slot) return entry;
        let updated = { ...entry, isSkipped, updatedAtMs: now };
        if (isSkipped) {
          if (entry.inventoryDeducted) {
            const res = restoreDeductionsInMemory(workingItems, entry.deductionSnapshot, now);
            workingItems = res.nextItems;
            restoredTotal += res.restoredCount;
            res.touchedItems.forEach((i) => touchedItemsMap.set(i.id, i));
          }
          updated = { ...updated, isCompleted: false, inventoryDeducted: false, deductionSnapshot: [] };
        }
        touchedEntries.push(updated);
        return updated;
      });

      const changes: SyncChangePayload[] = [];
      const recipes = isSkipped
        ? undoRecipeDeductions(dataRef.current.recipes, dataRef.current.mealPlans.filter((e) => e.dateKey === dateKey && e.slotRaw === slot), now, changes)
        : dataRef.current.recipes;
      setData((prev) => ({ ...prev, items: workingItems, mealPlans: nextPlans, recipes }));
      queueChanges([
        ...changes,
        ...touchedEntries.map((e) => ({ entityType: "meal_plan_entry" as const, entityId: e.id, op: "upsert" as const, payload: e as unknown as Record<string, unknown>, updatedAtMs: now })),
        ...Array.from(touchedItemsMap.values()).map((i) => ({ entityType: "inventory_item" as const, entityId: i.id, op: "upsert" as const, payload: i as unknown as Record<string, unknown>, updatedAtMs: now })),
      ]);

      if (restoredTotal <= 0) return null;
      return {
        entryId: null, recipeId: null, dateKey, slot, servings: 1,
        deductedItemsCount: 0, restoredItemsCount: restoredTotal, skippedManualCount: 0,
        summaryText: `已跳过${MEAL_SLOT_META[slot].title}并退回 ${restoredTotal} 项库存`,
        canAdjust: false, canUndoComplete: false,
      };
    },
    [ensureDateSlots, queueChanges],
  );

  const assignRecipeToPlan = useCallback(
    (opts: {
      dateKey: string;
      slot: MealSlot;
      targetEntryId?: string | null;
      recipe: RecipeRecord;
      servings: number;
      markCompleted: boolean;
      deductInventory: boolean;
    }): MealSyncOutcome => {
      const now = Date.now();
      const slotEntries = ensureDateSlots(opts.dateKey).filter((e) => e.slotRaw === opts.slot);
      const clampedServings = Math.max(0.25, opts.servings);
      const scaledNutri = scaleNutrition(
        {
          kcal: opts.recipe.perServingKcal,
          proteinG: opts.recipe.perServingProteinG,
          carbsG: opts.recipe.perServingCarbsG,
          fatG: opts.recipe.perServingFatG,
        },
        clampedServings,
      );

      let workingItems = dataRef.current.items;
      let restoredOld = 0;
      const changes: SyncChangePayload[] = [];

      let target: MealPlanEntry | undefined;
      if (opts.targetEntryId) {
        target = dataRef.current.mealPlans.find((e) => e.id === opts.targetEntryId);
        if (target?.inventoryDeducted) {
          const res = restoreDeductionsInMemory(workingItems, target.deductionSnapshot, now);
          workingItems = res.nextItems;
          restoredOld = res.restoredCount;
          res.touchedItems.forEach((i) =>
            changes.push({ entityType: "inventory_item", entityId: i.id, op: "upsert", payload: i as unknown as Record<string, unknown>, updatedAtMs: now }),
          );
        }
      } else {
        target = slotEntries.find((e) => !e.recipeId && !(e.customTitle ?? "").trim());
      }

      const nextOrder = slotEntries.reduce((m, e) => Math.max(m, e.sortOrder), -1) + 1;
      const savedEntry: MealPlanEntry = {
        id: target?.id ?? makeId(),
        dateKey: opts.dateKey,
        slotRaw: opts.slot,
        sortOrder: target ? target.sortOrder : nextOrder,
        isSkipped: false,
        recipeId: opts.recipe.id,
        customTitle: opts.recipe.title,
        servings: clampedServings,
        kcal: scaledNutri.kcal,
        proteinG: scaledNutri.proteinG,
        carbsG: scaledNutri.carbsG,
        fatG: scaledNutri.fatG,
        isCompleted: false,
        inventoryDeducted: false,
        deductionSnapshot: [],
        updatedAtMs: now,
      };

      const ensureRecipeInStore = dataRef.current.recipes.some((r) => r.id === opts.recipe.id);
      const rolledBack = undoRecipeDeductions(dataRef.current.recipes, target ? [target] : [], now, changes);
      const nextRecipes = ensureRecipeInStore ? rolledBack : [...rolledBack, opts.recipe];
      if (!ensureRecipeInStore) {
        changes.push({ entityType: "recipe", entityId: opts.recipe.id, op: "upsert", payload: opts.recipe as unknown as Record<string, unknown>, updatedAtMs: now });
      }

      const nextPlans = upsertById(
        dataRef.current.mealPlans.map((e) =>
          e.dateKey === opts.dateKey && e.slotRaw === opts.slot && e.isSkipped ? { ...e, isSkipped: false, updatedAtMs: now } : e,
        ),
        savedEntry,
      );
      changes.push({ entityType: "meal_plan_entry", entityId: savedEntry.id, op: "upsert", payload: savedEntry as unknown as Record<string, unknown>, updatedAtMs: now });

      const nextState = { ...dataRef.current, items: workingItems, mealPlans: nextPlans, recipes: nextRecipes };
      dataRef.current = nextState;
      setData(nextState);
      queueChanges(changes);

      if (opts.markCompleted) {
        const outcome = completePlanEntrySilently(savedEntry.id, opts.deductInventory);
        if (outcome) {
          return {
            ...outcome,
            restoredItemsCount: restoredOld,
            summaryText: restoredOld > 0 ? `已退回原餐 ${restoredOld} 项，${outcome.summaryText}` : outcome.summaryText,
          };
        }
      }

      return {
        entryId: savedEntry.id, recipeId: opts.recipe.id, dateKey: opts.dateKey, slot: opts.slot,
        servings: clampedServings, deductedItemsCount: 0, restoredItemsCount: restoredOld, skippedManualCount: 0,
        summaryText: restoredOld > 0 ? `已更换为${opts.recipe.title}并退回原餐 ${restoredOld} 项库存` : `已排入${MEAL_SLOT_META[opts.slot].title}：${opts.recipe.title}`,
        canAdjust: false, canUndoComplete: false,
      };
    },
    [completePlanEntrySilently, ensureDateSlots, queueChanges],
  );

  const assignCustomMealToPlan = useCallback(
    (opts: {
      dateKey: string;
      slot: MealSlot;
      targetEntryId?: string | null;
      title: string;
      nutrition: NutritionSnapshot;
      markCompleted: boolean;
    }): MealSyncOutcome => {
      const now = Date.now();
      const slotEntries = ensureDateSlots(opts.dateKey).filter((e) => e.slotRaw === opts.slot);
      let workingItems = dataRef.current.items;
      let restoredOld = 0;
      const changes: SyncChangePayload[] = [];

      let target: MealPlanEntry | undefined;
      if (opts.targetEntryId) {
        target = dataRef.current.mealPlans.find((e) => e.id === opts.targetEntryId);
        if (target?.inventoryDeducted) {
          const res = restoreDeductionsInMemory(workingItems, target.deductionSnapshot, now);
          workingItems = res.nextItems;
          restoredOld = res.restoredCount;
          res.touchedItems.forEach((i) =>
            changes.push({ entityType: "inventory_item", entityId: i.id, op: "upsert", payload: i as unknown as Record<string, unknown>, updatedAtMs: now }),
          );
        }
      } else {
        target = slotEntries.find((e) => !e.recipeId && !(e.customTitle ?? "").trim());
      }

      const nextOrder = slotEntries.reduce((m, e) => Math.max(m, e.sortOrder), -1) + 1;
      const saved: MealPlanEntry = {
        id: target?.id ?? makeId(),
        dateKey: opts.dateKey,
        slotRaw: opts.slot,
        sortOrder: target ? target.sortOrder : nextOrder,
        isSkipped: false,
        recipeId: null,
        customTitle: opts.title.trim() || "自定义餐食",
        servings: 1,
        kcal: Math.max(0, opts.nutrition.kcal),
        proteinG: Math.max(0, opts.nutrition.proteinG),
        carbsG: Math.max(0, opts.nutrition.carbsG),
        fatG: Math.max(0, opts.nutrition.fatG),
        isCompleted: opts.markCompleted,
        inventoryDeducted: false,
        deductionSnapshot: [],
        updatedAtMs: now,
      };
      changes.push({ entityType: "meal_plan_entry", entityId: saved.id, op: "upsert", payload: saved as unknown as Record<string, unknown>, updatedAtMs: now });
      const recipes = undoRecipeDeductions(dataRef.current.recipes, target ? [target] : [], now, changes);
      setData((prev) => ({ ...prev, items: workingItems, mealPlans: upsertById(prev.mealPlans, saved), recipes }));
      queueChanges(changes);
      return {
        entryId: saved.id, recipeId: null, dateKey: opts.dateKey, slot: opts.slot, servings: 1,
        deductedItemsCount: 0, restoredItemsCount: restoredOld, skippedManualCount: 0,
        summaryText: restoredOld > 0 ? `已更换为${saved.customTitle}并退回原餐 ${restoredOld} 项库存` : opts.markCompleted ? `已记入${MEAL_SLOT_META[opts.slot].title}热量` : `已排入${MEAL_SLOT_META[opts.slot].title}`,
        canAdjust: false, canUndoComplete: opts.markCompleted,
      };
    },
    [ensureDateSlots, queueChanges],
  );

  const buildAdjustmentCandidatesForEntry = useCallback(
    (recipe: RecipeRecord, servings: number, existingSnapshot: AppliedInventoryDeduction[]): DeductionCandidate[] => {
      const { nextItems } = restoreDeductionsInMemory(dataRef.current.items, existingSnapshot, Date.now());
      const candidates = buildDeductionCandidates(recipe, servings, nextItems, dataRef.current.aliases, false);
      if (existingSnapshot.length === 0) return candidates;
      const snapMap = new Map(existingSnapshot.map((s) => [s.itemId, s]));
      return candidates.map((c) => {
        const rec = snapMap.get(c.itemId);
        if (!rec) return { ...c, isSelected: false };
        return {
          ...c,
          isSelected: true,
          suggestedDeduction: rec.measureMode === "exact" ? Math.min(c.currentQuantity, rec.deductedQuantity) : c.suggestedDeduction,
        };
      });
    },
    [],
  );

  const completeRecipeWithSheet = useCallback(
    (opts: {
      recipe: RecipeRecord;
      dateKey: string;
      slot: MealSlot;
      targetEntryId?: string | null;
      loggedServings: number;
      logToPlan: boolean;
      candidates: DeductionCandidate[];
    }): MealSyncOutcome => {
      const now = Date.now();
      let workingItems = dataRef.current.items;
      const existingEntry = opts.targetEntryId
        ? dataRef.current.mealPlans.find((e) => e.id === opts.targetEntryId)
        : undefined;
      const wasDeducted = Boolean(existingEntry?.inventoryDeducted);
      const changes: SyncChangePayload[] = [];

      if (wasDeducted && existingEntry) {
        const restored = restoreDeductionsInMemory(workingItems, existingEntry.deductionSnapshot, now);
        workingItems = restored.nextItems;
        restored.touchedItems.forEach((i) =>
          changes.push({ entityType: "inventory_item", entityId: i.id, op: "upsert", payload: i as unknown as Record<string, unknown>, updatedAtMs: now }),
        );
      }

      const { nextItems, applied, touchedItems, logs } = applyDeductionsInMemory(workingItems, opts.candidates, now);
      touchedItems.forEach((i) =>
        changes.push({ entityType: "inventory_item", entityId: i.id, op: "upsert", payload: i as unknown as Record<string, unknown>, updatedAtMs: now }),
      );
      logs.forEach((l) =>
        changes.push({ entityType: "activity_log", entityId: l.id, op: "upsert", payload: l as unknown as Record<string, unknown>, updatedAtMs: now }),
      );

      let nextPlans = dataRef.current.mealPlans;
      let savedEntryId: string | null = existingEntry?.id ?? null;

      if (opts.logToPlan) {
        const slotEntries = ensureDateSlots(opts.dateKey).filter((e) => e.slotRaw === opts.slot);
        const target = existingEntry ?? slotEntries.find((e) => !e.recipeId && !(e.customTitle ?? "").trim());
        const nextOrder = slotEntries.reduce((m, e) => Math.max(m, e.sortOrder), -1) + 1;
        const scaled = scaleNutrition(
          {
            kcal: opts.recipe.perServingKcal,
            proteinG: opts.recipe.perServingProteinG,
            carbsG: opts.recipe.perServingCarbsG,
            fatG: opts.recipe.perServingFatG,
          },
          opts.loggedServings,
        );
        const saved: MealPlanEntry = {
          id: target?.id ?? makeId(),
          dateKey: opts.dateKey,
          slotRaw: opts.slot,
          sortOrder: target ? target.sortOrder : nextOrder,
          isSkipped: false,
          recipeId: opts.recipe.id,
          customTitle: opts.recipe.title,
          servings: opts.loggedServings,
          kcal: scaled.kcal,
          proteinG: scaled.proteinG,
          carbsG: scaled.carbsG,
          fatG: scaled.fatG,
          isCompleted: true,
          inventoryDeducted: applied.length > 0,
          deductionSnapshot: applied,
          updatedAtMs: now,
        };
        savedEntryId = saved.id;
        nextPlans = upsertById(nextPlans, saved);
        changes.push({ entityType: "meal_plan_entry", entityId: saved.id, op: "upsert", payload: saved as unknown as Record<string, unknown>, updatedAtMs: now });
      }

      const recipes = undoRecipeDeductions(dataRef.current.recipes, existingEntry ? [existingEntry] : [], now, changes);
      const current = recipes.find((r) => r.id === opts.recipe.id) ?? opts.recipe;
      const increment = applied.length > 0 || !opts.logToPlan ? 1 : 0;
      const updatedRecipe = { ...current, cookedCount: current.cookedCount + increment, updatedAtMs: now };
      changes.push({ entityType: "recipe", entityId: updatedRecipe.id, op: "upsert", payload: updatedRecipe as unknown as Record<string, unknown>, updatedAtMs: now });

      setData((prev) => ({
        ...prev,
        items: nextItems,
        mealPlans: nextPlans,
        recipes: upsertById(recipes, updatedRecipe),
        activityLogs: [...prev.activityLogs, ...logs].slice(-300),
      }));
      queueChanges(changes);

      const slotTitle = MEAL_SLOT_META[opts.slot].title;
      const summaryText = opts.logToPlan
        ? wasDeducted
          ? applied.length === 0
            ? `已退回扣减，保留${slotTitle}热量记录`
            : `已更新${slotTitle}扣减，共 ${applied.length} 项库存`
          : applied.length > 0
            ? `已扣 ${applied.length} 项库存，并记入${slotTitle}`
            : `已记入${slotTitle}，未扣减库存`
        : applied.length > 0
          ? `已扣 ${applied.length} 项库存`
          : "已完成烹饪记录";

      return {
        entryId: savedEntryId, recipeId: opts.recipe.id, dateKey: opts.dateKey, slot: opts.slot,
        servings: opts.loggedServings, deductedItemsCount: applied.length, restoredItemsCount: 0,
        skippedManualCount: 0, summaryText, canAdjust: Boolean(savedEntryId), canUndoComplete: Boolean(savedEntryId) && !wasDeducted,
      };
    },
    [ensureDateSlots, queueChanges],
  );

  // MARK: - Kitchen Settings Mutations

  const toggleCookwareOwned = useCallback(
    (id: string) => {
      const target = dataRef.current.cookware.find((c) => c.id === id);
      if (!target) return;
      const now = Date.now();
      const updated = { ...target, isOwned: !target.isOwned, updatedAtMs: now };
      setData((prev) => ({ ...prev, cookware: upsertById(prev.cookware, updated) }));
      queueChanges([{ entityType: "cookware_item", entityId: updated.id, op: "upsert", payload: updated as unknown as Record<string, unknown>, updatedAtMs: now }]);
    },
    [queueChanges],
  );

  const addCustomCookware = useCallback(
    (name: string, category: CookwareItem["categoryRaw"]) => {
      const cleaned = name.trim();
      if (!cleaned) return;
      const now = Date.now();
      const nextOrder = dataRef.current.cookware.reduce((m, c) => Math.max(m, c.sortOrder), 0) + 1;
      const item: CookwareItem = {
        id: makeId(), code: "", name: cleaned, categoryRaw: category, iconName: "frying.pan",
        isOwned: true, isBuiltIn: false, sortOrder: nextOrder, updatedAtMs: now,
      };
      setData((prev) => ({ ...prev, cookware: [...prev.cookware, item] }));
      queueChanges([{ entityType: "cookware_item", entityId: item.id, op: "upsert", payload: item as unknown as Record<string, unknown>, updatedAtMs: now }]);
    },
    [queueChanges],
  );

  const deleteCustomCookware = useCallback(
    (id: string) => {
      const target = dataRef.current.cookware.find((c) => c.id === id);
      if (!target || target.isBuiltIn) return;
      const now = Date.now();
      setData((prev) => ({ ...prev, cookware: removeById(prev.cookware, id) }));
      queueChanges([{ entityType: "cookware_item", entityId: id, op: "delete", updatedAtMs: now, deletedAtMs: now }]);
    },
    [queueChanges],
  );

  const upsertConsumable = useCallback(
    (item: ConsumableCountdown) => {
      const now = Date.now();
      const stamped = { ...item, updatedAtMs: now };
      setData((prev) => ({ ...prev, consumables: upsertById(prev.consumables, stamped) }));
      queueChanges([{ entityType: "consumable", entityId: stamped.id, op: "upsert", payload: stamped as unknown as Record<string, unknown>, updatedAtMs: now }]);
    },
    [queueChanges],
  );

  const deleteConsumable = useCallback(
    (id: string) => {
      const now = Date.now();
      setData((prev) => ({ ...prev, consumables: removeById(prev.consumables, id) }));
      queueChanges([{ entityType: "consumable", entityId: id, op: "delete", updatedAtMs: now, deletedAtMs: now }]);
    },
    [queueChanges],
  );

  const markConsumableReplaced = useCallback(
    (id: string) => {
      const target = dataRef.current.consumables.find((c) => c.id === id);
      if (!target) return;
      const now = Date.now();
      const updated: ConsumableCountdown = {
        ...target,
        historyDatesMs: [target.lastReplacedAtMs, ...target.historyDatesMs].slice(0, 12),
        lastReplacedAtMs: now,
        replacedCount: target.replacedCount + 1,
        updatedAtMs: now,
      };
      upsertConsumable(updated);
    },
    [upsertConsumable],
  );

  const undoConsumableReplace = useCallback(
    (id: string) => {
      const target = dataRef.current.consumables.find((c) => c.id === id);
      if (!target || target.historyDatesMs.length === 0) return;
      const [prevDate, ...rest] = target.historyDatesMs;
      upsertConsumable({
        ...target,
        lastReplacedAtMs: prevDate,
        historyDatesMs: rest,
        replacedCount: Math.max(0, target.replacedCount - 1),
      });
    },
    [upsertConsumable],
  );

  const addIngredientAlias = useCallback(
    (recipeTerm: string, inventoryTerm: string): boolean => {
      const left = recipeTerm.trim().slice(0, 32);
      const right = inventoryTerm.trim().slice(0, 32);
      if (!left || !right || left.toLowerCase() === right.toLowerCase()) return false;
      const exists = dataRef.current.aliases.some(
        (r) =>
          (r.recipeTerm.toLowerCase() === left.toLowerCase() && r.inventoryTerm.toLowerCase() === right.toLowerCase()) ||
          (r.recipeTerm.toLowerCase() === right.toLowerCase() && r.inventoryTerm.toLowerCase() === left.toLowerCase()),
      );
      if (exists) return false;
      const now = Date.now();
      const rule: IngredientAliasRule = { id: makeId(), recipeTerm: left, inventoryTerm: right, createdAtMs: now };
      setData((prev) => ({ ...prev, aliases: [rule, ...prev.aliases] }));
      queueChanges([{ entityType: "ingredient_alias", entityId: rule.id, op: "upsert", payload: rule as unknown as Record<string, unknown>, updatedAtMs: now }]);
      return true;
    },
    [queueChanges],
  );

  const deleteIngredientAlias = useCallback(
    (id: string) => {
      const now = Date.now();
      setData((prev) => ({ ...prev, aliases: removeById(prev.aliases, id) }));
      queueChanges([{ entityType: "ingredient_alias", entityId: id, op: "delete", updatedAtMs: now, deletedAtMs: now }]);
    },
    [queueChanges],
  );

  const updateProfile = useCallback(
    (patch: Partial<UserProfileSettings>) => {
      const now = Date.now();
      const next: UserProfileSettings = { ...dataRef.current.profile, ...patch, updatedAtMs: now };
      setData((prev) => ({ ...prev, profile: next }));
      queueChanges([{ entityType: "user_profile", entityId: next.id, op: "upsert", payload: next as unknown as Record<string, unknown>, updatedAtMs: now }]);
    },
    [queueChanges],
  );

  const updateThemeColor = useCallback(
    (color: AppThemeColor) => {
      updatePreferences({ themeColor: color });
    },
    [updatePreferences],
  );

  const todayRemainingNutritionBudget = useCallback((): NutritionSnapshot => {
    const key = dateKeyForDate(new Date());
    const consumed = dataRef.current.mealPlans
      .filter((e) => e.dateKey === key && e.isCompleted && !e.isSkipped)
      .reduce(
        (acc, e) => ({
          kcal: acc.kcal + e.kcal,
          proteinG: acc.proteinG + e.proteinG,
          carbsG: acc.carbsG + e.carbsG,
          fatG: acc.fatG + e.fatG,
        }),
        { kcal: 0, proteinG: 0, carbsG: 0, fatG: 0 },
      );
    const p = dataRef.current.profile;
    return {
      kcal: Math.max(0, p.dailyKcalTarget - consumed.kcal),
      proteinG: Math.max(0, p.dailyProteinTargetG - consumed.proteinG),
      carbsG: Math.max(0, p.dailyCarbsTargetG - consumed.carbsG),
      fatG: Math.max(0, p.dailyFatTargetG - consumed.fatG),
    };
  }, []);

  const forceRefreshFromCloud = useCallback(async () => {
    setSyncState("syncing");
    setSyncError(null);
    try {
      await refreshServiceConfigs();
      const boot = await apiClient.bootstrap(deviceId, "replace_local", []);
      const hydrated = applyRemoteChangesToData(
        {
          zones: [],
          items: [],
          recipes: [],
          mealPlans: [],
          cookware: [],
          barcodes: [],
          profile: createDefaultProfile(),
          activityLogs: [],
          consumables: [],
          aliases: [],
          preferences: createDefaultPreferences(),
        },
        boot.entities,
      );
      setData({
        ...hydrated,
        zones: hydrated.zones.length ? hydrated.zones : createDefaultZones(),
        cookware: hydrated.cookware.length ? hydrated.cookware : createDefaultCookware(),
        recipes: hydrated.recipes,
      });
      outboxRef.current = [];
      persistOutbox();
      setLastServerSeq(boot.latestSeq);
      localStorage.setItem(SEQ_KEY, String(boot.latestSeq));
      setLastSyncedAtMs(Date.now());
      setSyncState(wsRef.current?.readyState === WebSocket.OPEN ? "live" : "idle");
    } catch (err) {
      setSyncError(err instanceof Error ? err.message : "全量拉取失败");
      setSyncState("error");
    }
  }, [deviceId, persistOutbox, refreshServiceConfigs]);

  const cleanupWebSeedRecipes = useCallback((): number => {
    const { recipes, preferences } = dataRef.current;
    const targets = recipes.filter(isSeed);
    const now = Math.max(Date.now(), preferences.updatedAtMs + 1);
    const cutoff = targets.reduce((t, r) => Math.max(t, r.createdAtMs), Math.max(now, preferences.seedRecipesClearedAtMs ?? 0));
    const updated = { ...preferences, seedRecipesClearedAtMs: cutoff, updatedAtMs: now };
    setData((prev) => ({ ...prev, preferences: updated, recipes: withoutClearedSeeds(prev.recipes, cutoff) }));
    queueChanges([
      { entityType: "app_preferences", entityId: updated.id, op: "upsert", payload: updated, updatedAtMs: now },
      ...targets.map((r) => ({
        entityType: "recipe" as const,
        entityId: r.id,
        op: "delete" as const,
        updatedAtMs: Math.max(now, r.updatedAtMs + 1),
        deletedAtMs: Math.max(now, r.updatedAtMs + 1),
      })),
    ]);
    return targets.length;
  }, [queueChanges]);

  const loadBuiltInSeedRecipes = useCallback((): number => {
    const existingTitles = new Set(dataRef.current.recipes.map((r) => r.title.trim()));
    const seeds = createDefaultSeedRecipes(Date.now()).filter((r) => !existingTitles.has(r.title.trim()));
    if (seeds.length === 0) return 0;
    setData((prev) => ({ ...prev, recipes: [...prev.recipes, ...seeds] }));
    queueChanges(
      seeds.map((r) => ({
        entityType: "recipe" as const,
        entityId: r.id,
        op: "upsert" as const,
        payload: r as unknown as Record<string, unknown>,
        updatedAtMs: r.updatedAtMs,
      })),
    );
    return seeds.length;
  }, [queueChanges]);

  const value: FreshGridContextValue = {
    authenticated,
    authChecked,
    passphraseConfigured,
    deviceId,
    data,
    selectedTab,
    setSelectedTab,
    colorScheme,
    setColorScheme,
    syncState,
    lastSyncedAtMs,
    pendingOutboxCount,
    lastServerSeq,
    syncError,
    aiConfig,
    barcodeConfig,
    login,
    logout,
    syncNow: flushOutboxAndPull,
    forceRefreshFromCloud,
    refreshServiceConfigs,
    aiSettingsRequestNonce,
    openCloudAISettings,
    cleanupWebSeedRecipes,
    loadBuiltInSeedRecipes,
    saveItem,
    markItemConsumed,
    markItemDiscarded,
    deleteItem,
    saveZone,
    reorderZones,
    archiveZone,
    upsertBarcodeCatalog,
    upsertRecipe,
    deleteRecipe,
    toggleRecipeFavorite,
    updateRecipeFolder,
    updateRecipeLibraryTitle,
    addRecipeFolder,
    renameRecipeFolder,
    deleteRecipeFolder,
    ensureDateSlots,
    assignRecipeToPlan,
    assignCustomMealToPlan,
    completePlanEntrySilently,
    uncompletePlanEntry,
    removePlanEntryWithRollback,
    setPlanSlotSkippedWithRollback,
    buildAdjustmentCandidatesForEntry,
    completeRecipeWithSheet,
    toggleCookwareOwned,
    addCustomCookware,
    deleteCustomCookware,
    upsertConsumable,
    deleteConsumable,
    markConsumableReplaced,
    undoConsumableReplace,
    addIngredientAlias,
    deleteIngredientAlias,
    updateProfile,
    updateThemeColor,
    todayRemainingNutritionBudget,
  };

  return <FreshGridContext.Provider value={value}>{children}</FreshGridContext.Provider>;
}

export function useFreshGrid(): FreshGridContextValue {
  const ctx = useContext(FreshGridContext);
  if (!ctx) throw new Error("useFreshGrid must be used inside FreshGridProvider");
  return ctx;
}
