import { describe, expect, it } from "vitest";
import {
  decryptJSON,
  encryptJSON,
  maskSecret,
  signSessionToken,
  verifyPassphrase,
  verifySessionToken,
} from "../src/crypto";
import { computeNaturalKey, normalizePayloadIds } from "../src/syncService";

describe("cloud crypto & session helpers", () => {
  it("verifies passphrases in constant time", async () => {
    expect(await verifyPassphrase("my-secret-pass", "my-secret-pass")).toBe(true);
    expect(await verifyPassphrase("wrong-pass", "my-secret-pass")).toBe(false);
    expect(await verifyPassphrase("", "my-secret-pass")).toBe(false);
  });

  it("signs and verifies HMAC session tokens and rejects expired or tampered tokens", async () => {
    const now = Date.now();
    const token = await signSessionToken(
      { sub: "household", device: "web-1", iat: now, exp: now + 60_000 },
      "top-secret-key",
    );
    const verified = await verifySessionToken(token, "top-secret-key", now + 1000);
    expect(verified?.device).toBe("web-1");

    const expired = await verifySessionToken(token, "top-secret-key", now + 120_000);
    expect(expired).toBeNull();

    const tampered = `${token.slice(0, -2)}xx`;
    expect(await verifySessionToken(tampered, "top-secret-key", now + 1000)).toBeNull();
  });

  it("encrypts and decrypts service configuration secrets with AES-256-GCM", async () => {
    const payload = { baseURL: "https://api.openai.com/v1", apiKey: "sk-test-1234567890" };
    const cipher = await encryptJSON(payload, "enc-key-abc");
    expect(cipher.startsWith("v1.")).toBe(true);
    expect(cipher).not.toContain("sk-test-1234567890");

    const decrypted = await decryptJSON<typeof payload>(cipher, "enc-key-abc");
    expect(decrypted).toEqual(payload);
    expect(await decryptJSON(cipher, "wrong-key")).toBeNull();
    expect(maskSecret("sk-test-1234567890")).toBe("sk-••••7890");
  });
});

describe("sync natural key deduplication and foreign-key remapping", () => {
  it("computes deterministic natural keys for built-in seed records and singletons", () => {
    expect(computeNaturalKey("storage_zone", { zoneTypeRaw: "chilled", name: "冷藏区" })).toBe(
      "zone:chilled:冷藏区",
    );
    expect(computeNaturalKey("cookware_item", { code: "rice_cooker", name: "电饭煲" })).toBe(
      "cookware:code:rice_cooker",
    );
    expect(computeNaturalKey("recipe", { sourceRaw: "seed", title: "经典番茄炒蛋" })).toBe(
      "recipe:seed:经典番茄炒蛋",
    );
    expect(computeNaturalKey("recipe", { sourceRaw: "manual", title: "自建番茄炒蛋" })).toBeNull();
    expect(computeNaturalKey("user_profile", { profileKey: "default" })).toBe("profile:default");
    expect(
      computeNaturalKey("meal_plan_entry", {
        dateKey: "2026-12-12",
        slotRaw: "lunch",
        recipeId: null,
        customTitle: null,
      }),
    ).toBe("meal_placeholder:2026-12-12:lunch");
    expect(
      computeNaturalKey("meal_plan_entry", {
        dateKey: "2026-12-12",
        slotRaw: "lunch",
        recipeId: "abc",
        customTitle: "番茄炒蛋",
      }),
    ).toBeNull();
  });

  it("rewrites dependent foreign keys when built-in zone or recipe UUIDs remap", () => {
    const remaps = { "local-zone-1": "cloud-zone-1", "local-recipe-1": "cloud-recipe-1" };
    const item = normalizePayloadIds(
      "inventory_item",
      { id: "item-1", name: "牛里脊", zoneId: "local-zone-1" },
      "item-1",
      remaps,
    );
    expect(item.zoneId).toBe("cloud-zone-1");

    const plan = normalizePayloadIds(
      "meal_plan_entry",
      { id: "plan-1", recipeId: "local-recipe-1" },
      "plan-1",
      remaps,
    );
    expect(plan.recipeId).toBe("cloud-recipe-1");
  });
});
