import React, { useState } from "react";
import { KeyRound, Loader2, Lock, Refrigerator } from "lucide-react";
import { useFreshGrid } from "../data/store";

export function LoginGate() {
  const { login, passphraseConfigured } = useFreshGrid();
  const [passphrase, setPassphrase] = useState("");
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();
    if (!passphrase.trim()) {
      setError("请输入家庭同步口令");
      return;
    }
    setSubmitting(true);
    setError(null);
    try {
      await login(passphrase.trim());
    } catch (err) {
      setError(err instanceof Error ? err.message : "口令验证失败");
    } finally {
      setSubmitting(false);
    }
  };

  return (
    <div
      className="flex min-h-[100dvh] items-center justify-center p-5"
      style={{ backgroundColor: "var(--app-canvas)" }}
    >
      <div className="fg-zone-card w-full max-w-[400px] p-7 shadow-lg">
        <div className="mb-6 flex flex-col items-center text-center">
          <div
            className="mb-4 flex h-16 w-16 items-center justify-center rounded-[22px]"
            style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}
          >
            <Refrigerator size={32} strokeWidth={1.8} />
          </div>
          <h1 className="text-[22px] font-bold tracking-tight" style={{ color: "var(--app-text-primary)" }}>
            鸡面家的饭
          </h1>
          <p className="mt-1 text-[13px]" style={{ color: "var(--app-text-secondary)" }}>
            家庭冰箱库存、菜谱库与双端实时云同步
          </p>
        </div>

        <form onSubmit={handleSubmit} className="space-y-4">
          <div>
            <label
              htmlFor="fg-passphrase"
              className="mb-1.5 block text-[12px] font-semibold"
              style={{ color: "var(--app-text-secondary)" }}
            >
              家庭访问口令
            </label>
            <div className="relative">
              <KeyRound
                size={16}
                className="pointer-events-none absolute top-1/2 left-3.5 -translate-y-1/2"
                style={{ color: "var(--app-text-tertiary)" }}
              />
              <input
                id="fg-passphrase"
                type="password"
                autoFocus
                autoComplete="current-password"
                placeholder="输入家庭同步主口令"
                value={passphrase}
                onChange={(e) => setPassphrase(e.target.value)}
                className="w-full rounded-[14px] py-3 pr-4 pl-10 text-[15px] outline-none transition-all"
                style={{
                  backgroundColor: "var(--app-surface-secondary)",
                  color: "var(--app-text-primary)",
                  border: "1px solid var(--app-border-subtle)",
                }}
              />
            </div>
          </div>

          {error && (
            <div
              className="rounded-[12px] px-3.5 py-2.5 text-[13px] font-medium"
              style={{ backgroundColor: "var(--status-urgent-soft)", color: "var(--status-urgent)" }}
            >
              {error}
            </div>
          )}

          {!passphraseConfigured && (
            <div
              className="rounded-[12px] px-3.5 py-2.5 text-[12px]"
              style={{ backgroundColor: "var(--status-soon-soft)", color: "var(--status-soon)" }}
            >
              服务端尚未设置 HOUSEHOLD_PASSPHRASE 密钥，请先配置 Worker 环境变量。
            </div>
          )}

          <button
            type="submit"
            disabled={submitting}
            className="fg-btn-accent flex w-full items-center justify-center gap-2 py-3 text-[15px] font-semibold cursor-pointer"
          >
            {submitting ? <Loader2 size={17} className="animate-spin" /> : <Lock size={16} />}
            <span>{submitting ? "正在连接云端…" : "进入家庭空间"}</span>
          </button>
        </form>

        <div
          className="mt-6 border-t pt-4 text-center text-[11px] leading-relaxed"
          style={{ borderColor: "var(--app-border-subtle)", color: "var(--app-text-tertiary)" }}
        >
          会话采用 HttpOnly 签名 Cookie 保护，与 iPhone 端共用同一份 Cloudflare D1 数据。
        </div>
      </div>
    </div>
  );
}
