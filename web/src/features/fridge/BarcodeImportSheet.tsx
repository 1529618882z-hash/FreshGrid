import React, { useEffect, useRef, useState } from "react";
import { Barcode, Camera, CheckCircle2, Loader2, Search } from "lucide-react";
import { ModalSheet } from "../../components/CommonUI";
import { apiClient } from "../../data/apiClient";
import { useFreshGrid } from "../../data/store";
import { parseFlexibleUnit } from "../../domain/types";
import type { ItemEditorPrefill } from "./ItemEditorSheet";

interface BarcodeDetectorLike {
  detect: (source: ImageBitmapSource) => Promise<Array<{ rawValue?: string }>>;
}

export function BarcodeImportSheet({
  open,
  onClose,
  onResolved,
}: {
  open: boolean;
  onClose: () => void;
  onResolved: (prefill: ItemEditorPrefill) => void;
}) {
  const { data } = useFreshGrid();
  const [code, setCode] = useState("");
  const [loading, setLoading] = useState(false);
  const [traces, setTraces] = useState<Array<{ sourceName: string; detail: string; hit: boolean }>>([]);
  const [error, setError] = useState<string | null>(null);
  const [scanning, setScanning] = useState(false);
  const videoRef = useRef<HTMLVideoElement | null>(null);
  const streamRef = useRef<MediaStream | null>(null);

  const stopCamera = () => {
    streamRef.current?.getTracks().forEach((t) => t.stop());
    streamRef.current = null;
    setScanning(false);
  };

  useEffect(() => {
    if (!open) stopCamera();
    return () => stopCamera();
  }, [open]);

  const lookup = async (rawCode: string) => {
    const clean = rawCode.trim();
    if (!clean) return;
    setLoading(true);
    setError(null);
    setTraces([]);

    // 1. Check local synced barcode catalog first
    const localHit = data.barcodes.find((b) => b.barcode === clean);
    if (localHit) {
      setLoading(false);
      onResolved({
        name: localHit.name,
        brand: localHit.brand,
        categoryTag: localHit.categoryTag,
        quantity: localHit.defaultQuantity,
        unit: localHit.defaultUnitRaw,
        kcal: localHit.kcal,
        proteinG: localHit.proteinG,
        carbsG: localHit.carbsG,
        fatG: localHit.fatG,
        nutritionBasis: localHit.nutritionBasisRaw,
        shelfLifeDays: localHit.defaultShelfLifeDays,
        barcode: localHit.barcode,
        totalPrice: localHit.lastKnownPrice,
      });
      onClose();
      return;
    }

    // 2. Call Worker multi-source proxy
    try {
      const resp = await apiClient.lookupBarcode(clean);
      setTraces(resp.traces);
      if (resp.result) {
        onResolved({
          name: resp.result.name,
          brand: resp.result.brand,
          categoryTag: resp.result.categoryTag,
          quantity: resp.result.defaultQuantity,
          unit: parseFlexibleUnit(resp.result.defaultUnit),
          kcal: resp.result.nutrition.kcal,
          proteinG: resp.result.nutrition.proteinG,
          carbsG: resp.result.nutrition.carbsG,
          fatG: resp.result.nutrition.fatG,
          nutritionBasis: resp.result.nutritionBasis,
          shelfLifeDays: resp.result.defaultShelfLifeDays,
          barcode: resp.result.barcode,
          totalPrice: resp.result.lastKnownPrice,
        });
        onClose();
      } else {
        setError("所有商品数据源均未命中该条码，可直接手动入库。");
      }
    } catch (err) {
      setError(err instanceof Error ? err.message : "条码查询失败");
    } finally {
      setLoading(false);
    }
  };

  const startCameraScan = async () => {
    const DetectorCtor = (window as unknown as { BarcodeDetector?: new (opts: { formats: string[] }) => BarcodeDetectorLike })
      .BarcodeDetector;
    if (!DetectorCtor || !navigator.mediaDevices?.getUserMedia) {
      setError("当前浏览器不支持原生摄像头扫码，请直接输入条形码数字。");
      return;
    }
    setError(null);
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: "environment" } });
      streamRef.current = stream;
      setScanning(true);
      const detector = new DetectorCtor({ formats: ["ean_13", "ean_8", "upc_a", "upc_e", "code_128"] });
      setTimeout(() => {
        if (videoRef.current) {
          videoRef.current.srcObject = stream;
          void videoRef.current.play();
        }
      }, 50);

      const tick = async () => {
        if (!streamRef.current || !videoRef.current) return;
        try {
          if (videoRef.current.readyState >= 2) {
            const found = await detector.detect(videoRef.current);
            const val = found[0]?.rawValue?.trim();
            if (val) {
              stopCamera();
              setCode(val);
              void lookup(val);
              return;
            }
          }
        } catch {
          // ignore frame errors
        }
        if (streamRef.current) requestAnimationFrame(() => void tick());
      };
      requestAnimationFrame(() => void tick());
    } catch {
      setError("无法访问摄像头，请检查权限或改为手动输入条码。");
    }
  };

  return (
    <ModalSheet open={open} onClose={onClose} title="条码扫码入库" subtitle="通过云端代理查询国内与国际食品库">
      <div className="space-y-4">
        <div className="flex gap-2">
          <div className="relative flex-1">
            <Barcode
              size={16}
              className="pointer-events-none absolute top-1/2 left-3 -translate-y-1/2"
              style={{ color: "var(--app-text-tertiary)" }}
            />
            <input
              type="text"
              inputMode="numeric"
              placeholder="输入 8-14 位商品条形码"
              value={code}
              onChange={(e) => setCode(e.target.value)}
              onKeyDown={(e) => {
                if (e.key === "Enter") void lookup(code);
              }}
              className="w-full rounded-[14px] py-2.5 pr-3 pl-9 text-[15px] tabular-nums outline-none"
              style={{ backgroundColor: "var(--app-surface)", border: "1px solid var(--app-border-subtle)" }}
            />
          </div>
          <button
            type="button"
            disabled={loading || !code.trim()}
            onClick={() => void lookup(code)}
            className="fg-btn-accent inline-flex items-center gap-1.5 px-4 py-2.5 text-[14px] font-semibold cursor-pointer"
          >
            {loading ? <Loader2 size={15} className="animate-spin" /> : <Search size={15} />}
            <span>查询</span>
          </button>
        </div>

        <button
          type="button"
          onClick={() => (scanning ? stopCamera() : void startCameraScan())}
          className="fg-btn-soft flex w-full items-center justify-center gap-2 py-2.5 text-[14px] font-semibold cursor-pointer"
        >
          <Camera size={16} />
          <span>{scanning ? "停止摄像头扫描" : "打开摄像头扫描条码"}</span>
        </button>

        {scanning && (
          <div className="overflow-hidden rounded-[18px] bg-black">
            <video ref={videoRef} playsInline muted className="h-56 w-full object-cover" />
          </div>
        )}

        {error && (
          <div
            className="rounded-[14px] px-3.5 py-2.5 text-[13px]"
            style={{ backgroundColor: "var(--status-urgent-soft)", color: "var(--status-urgent)" }}
          >
            <div>{error}</div>
            {code.trim() && (
              <button
                type="button"
                onClick={() => {
                  onResolved({ barcode: code.trim() });
                  onClose();
                }}
                className="mt-2 underline font-semibold cursor-pointer"
              >
                带着条码 {code.trim()} 前往手动录入
              </button>
            )}
          </div>
        )}

        {traces.length > 0 && (
          <div className="fg-secondary-card space-y-1.5">
            <div className="text-[12px] font-bold" style={{ color: "var(--app-text-secondary)" }}>
              数据源查询轨迹
            </div>
            {traces.map((t, idx) => (
              <div key={idx} className="flex items-center justify-between text-[12px]">
                <span className="font-medium">{t.sourceName}</span>
                <span
                  className="inline-flex items-center gap-1"
                  style={{ color: t.hit ? "var(--status-fresh)" : "var(--app-text-secondary)" }}
                >
                  {t.hit && <CheckCircle2 size={12} />}
                  {t.detail}
                </span>
              </div>
            ))}
          </div>
        )}
      </div>
    </ModalSheet>
  );
}
