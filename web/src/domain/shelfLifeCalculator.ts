import type {
  ConsumableCountdown,
  ExpiryUrgency,
  InventoryItem,
  InventoryItemKind,
  ShelfLifeRule,
  StorageZoneType,
} from "./types";

function startOfLocalDay(ms: number): number {
  const d = new Date(ms);
  return new Date(d.getFullYear(), d.getMonth(), d.getDate()).getTime();
}

export function daysRemaining(expiryAtMs: number | null, referenceMs: number = Date.now()): number | null {
  if (expiryAtMs === null || expiryAtMs === undefined) return null;
  const startRef = startOfLocalDay(referenceMs);
  const startExp = startOfLocalDay(expiryAtMs);
  return Math.round((startExp - startRef) / (24 * 60 * 60 * 1000));
}

export function urgencyForExpiry(
  expiryAtMs: number | null,
  referenceMs: number = Date.now(),
): ExpiryUrgency {
  const days = daysRemaining(expiryAtMs, referenceMs);
  if (days === null) return "unknown";
  if (days < 0) return "expired";
  if (days <= 1) return "urgent";
  if (days <= 3) return "soon";
  return "fresh";
}

export function urgencyRank(u: ExpiryUrgency): number {
  switch (u) {
    case "expired":
      return 0;
    case "urgent":
      return 1;
    case "soon":
      return 2;
    case "fresh":
      return 3;
    case "unknown":
      return 4;
  }
}

export function expiryBadgeText(
  expiryAtMs: number | null,
  referenceMs: number = Date.now(),
): string {
  const days = daysRemaining(expiryAtMs, referenceMs);
  if (days === null) return "未设期限";
  if (days < 0) return `过期 ${-days} 天`;
  if (days === 0) return "今日到期";
  return `剩 ${days} 天`;
}

export function isItemAvailableForCooking(
  item: Pick<InventoryItem, "statusRaw" | "expiryAtMs" | "measureModeRaw" | "quantity" | "fuzzyLevelRaw" | "remainingPercent">,
  referenceMs: number = Date.now(),
): boolean {
  if (item.statusRaw !== "active") return false;
  if (urgencyForExpiry(item.expiryAtMs, referenceMs) === "expired") return false;
  if (item.measureModeRaw === "exact") return item.quantity > 0;
  if (item.measureModeRaw === "fuzzyLevel") return item.fuzzyLevelRaw !== "empty";
  return item.remainingPercent > 0;
}

export function ruleDaysForZone(
  rule: ShelfLifeRule,
  zoneType: StorageZoneType,
  isOpened: boolean,
): number | null {
  switch (zoneType) {
    case "chilled":
      return isOpened ? (rule.chilledOpened ?? rule.chilledUnopened ?? null) : (rule.chilledUnopened ?? null);
    case "softFreeze":
      return isOpened
        ? (rule.softFreezeOpened ?? rule.softFreezeUnopened ?? rule.chilledOpened ?? null)
        : (rule.softFreezeUnopened ?? rule.chilledUnopened ?? null);
    case "frozen":
      return isOpened ? (rule.frozenOpened ?? rule.frozenUnopened ?? null) : (rule.frozenUnopened ?? null);
    case "pantry":
      return isOpened ? (rule.pantryOpened ?? rule.pantryUnopened ?? null) : (rule.pantryUnopened ?? null);
  }
}

export function matchShelfLifeRule(
  name: string,
  rules: ShelfLifeRule[],
  categoryTag?: string | null,
): ShelfLifeRule | null {
  const tag = categoryTag?.trim();
  if (tag && tag !== "other") {
    const exact = rules.find((r) => r.categoryTag.toLowerCase() === tag.toLowerCase());
    if (exact) return exact;
  }

  const normalized = name.trim().toLowerCase();
  if (!normalized) return null;

  for (const rule of rules) {
    if (rule.displayName.toLowerCase() === normalized) return rule;
    if (rule.keywords.some((kw) => kw.toLowerCase() === normalized)) return rule;
  }

  let bestRule: ShelfLifeRule | null = null;
  let bestScore = 0;
  for (const rule of rules) {
    const disp = rule.displayName.toLowerCase();
    if (normalized.includes(disp) && disp.length * 10 > bestScore) {
      bestRule = rule;
      bestScore = disp.length * 10;
    }
    for (const kw of rule.keywords) {
      const lowered = kw.toLowerCase();
      if (!lowered) continue;
      if (normalized.includes(lowered)) {
        const score = lowered.length * 10 + 1;
        if (score > bestScore) {
          bestRule = rule;
          bestScore = score;
        }
      }
    }
  }
  return bestRule;
}

export function searchShelfLifeSuggestions(
  query: string,
  rules: ShelfLifeRule[],
  limit = 8,
): ShelfLifeRule[] {
  const normalized = query.trim().toLowerCase();
  if (!normalized) return [];

  const scored: Array<{ rule: ShelfLifeRule; score: number }> = [];
  for (const rule of rules) {
    const disp = rule.displayName.toLowerCase();
    let score = 0;
    if (disp === normalized) score = 100;
    else if (disp.startsWith(normalized)) score = 80;
    else if (disp.includes(normalized)) score = 60;
    else if (normalized.includes(disp)) score = 50 + disp.length;

    for (const kw of rule.keywords) {
      const lowered = kw.toLowerCase();
      if (lowered === normalized) score = Math.max(score, 95);
      else if (lowered.startsWith(normalized)) score = Math.max(score, 75);
      else if (lowered.includes(normalized)) score = Math.max(score, 55);
      else if (normalized.includes(lowered)) score = Math.max(score, 45 + lowered.length);
    }
    if (score > 0) scored.push({ rule, score });
  }

  return scored
    .sort((a, b) =>
      a.score !== b.score ? b.score - a.score : a.rule.displayName.length - b.rule.displayName.length,
    )
    .slice(0, limit)
    .map((s) => s.rule);
}

export function fallbackShelfDays(
  itemKind: InventoryItemKind,
  zoneType: StorageZoneType,
  isOpened: boolean,
): number {
  if (itemKind === "fresh") {
    if (zoneType === "chilled") return isOpened ? 2 : 5;
    if (zoneType === "softFreeze") return isOpened ? 3 : 7;
    if (zoneType === "frozen") return isOpened ? 45 : 90;
    return isOpened ? 2 : 4;
  }
  if (itemKind === "condiment") {
    if (zoneType === "frozen") return 180;
    if (zoneType === "pantry") return isOpened ? 90 : 365;
    return isOpened ? 90 : 180;
  }
  if (zoneType === "chilled") return isOpened ? 2 : 14;
  if (zoneType === "softFreeze") return isOpened ? 3 : 21;
  if (zoneType === "frozen") return isOpened ? 60 : 180;
  return isOpened ? 3 : 180;
}

export function suggestedShelfDays(
  name: string,
  itemKind: InventoryItemKind,
  zoneType: StorageZoneType,
  isOpened: boolean,
  rules: ShelfLifeRule[],
  categoryTag?: string | null,
): { days: number; matchedRule: ShelfLifeRule | null } {
  const rule = matchShelfLifeRule(name, rules, categoryTag);
  if (rule) {
    const days = ruleDaysForZone(rule, zoneType, isOpened);
    if (days !== null) return { days, matchedRule: rule };
  }
  return { days: fallbackShelfDays(itemKind, zoneType, isOpened), matchedRule: null };
}

export function suggestedExpiryMs(days: number, baseMs: number = Date.now()): number {
  return startOfLocalDay(baseMs) + Math.max(0, days) * 24 * 60 * 60 * 1000;
}

// MARK: - Consumable countdown helpers

export function consumableDueDateMs(item: ConsumableCountdown): number {
  return startOfLocalDay(item.lastReplacedAtMs) + Math.max(1, item.cycleDays) * 24 * 60 * 60 * 1000;
}

export function consumableDaysRemaining(
  item: ConsumableCountdown,
  referenceMs: number = Date.now(),
): number {
  const today = startOfLocalDay(referenceMs);
  const due = consumableDueDateMs(item);
  return Math.round((due - today) / (24 * 60 * 60 * 1000));
}

export function consumableUrgency(
  item: ConsumableCountdown,
  referenceMs: number = Date.now(),
): ExpiryUrgency {
  const left = consumableDaysRemaining(item, referenceMs);
  if (left < 0) return "expired";
  if (left <= 1) return "urgent";
  const soonThreshold = Math.max(3, item.remindLeadDays);
  if (left <= soonThreshold) return "soon";
  return "fresh";
}

export function consumableBadgeText(
  item: ConsumableCountdown,
  referenceMs: number = Date.now(),
): string {
  const left = consumableDaysRemaining(item, referenceMs);
  if (left < 0) return `超期 ${-left} 天`;
  if (left === 0) return "今日更换";
  return `剩 ${left} 天`;
}

export function isConsumableAttentionNeeded(
  item: ConsumableCountdown,
  referenceMs: number = Date.now(),
): boolean {
  const u = consumableUrgency(item, referenceMs);
  return u === "expired" || u === "urgent" || u === "soon";
}
