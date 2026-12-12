import React, { useState } from "react";
import { Copy, FileText, Loader2, Sparkles } from "lucide-react";
import { ModalSheet } from "../../components/CommonUI";
import { webAIService } from "../../data/aiClient";
import { SHELF_LIFE_RULES } from "../../data/seedBootstrap";
import { useFreshGrid } from "../../data/store";
import { parseLocalRecipeText } from "../../domain/localRecipeTextParser";
import { RecipeRecord } from "../../domain/types";

const BLANK_SOP_TEMPLATE = `菜名 SOP

份量：1份

主料：
食材A 150g
食材B 80g

酱汁：
生抽 1勺
蚝油 0.5勺

备菜切配：
1. 食材切块备用。

炒制：
1. 热锅少油翻炒 2 分钟。
2. 倒入酱汁收汁出锅。

成品标准：
- 色泽：油亮诱人
- 口感：鲜嫩不柴
- 味道：咸鲜适口`;

const SAMPLE_SOP = `番茄滑蛋肥牛饭 SOP

份量：1份

主料：
肥牛卷 150g
番茄 2个
鸡蛋 2个
熟米饭 180g

酱汁：
生抽 1.5勺
蚝油 0.5勺
白糖 3g
清水 80ml

备菜切配：
1. 番茄去皮切丁，鸡蛋打散。
2. 肥牛卷沸水焯烫 20 秒捞出沥干。

炒制：
1. 热锅少油炒香番茄丁至出沙，加入酱汁煮 2 分钟。
2. 放入肥牛卷翻拌 40 秒，沿锅边淋入蛋液小火滑熟。
3. 浇在热米饭上即可出锅。`;

export function RecipeImportSheet({
  open,
  onClose,
  onImported,
}: {
  open: boolean;
  onClose: () => void;
  onImported: (recipe: RecipeRecord) => void;
}) {
  const { upsertRecipe, aiConfig, openCloudAISettings } = useFreshGrid();
  const [text, setText] = useState("");
  const [loadingAI, setLoadingAI] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);

  const handleLocalParse = () => {
    if (!text.trim()) return;
    const recipe = parseLocalRecipeText(text, SHELF_LIFE_RULES);
    upsertRecipe(recipe);
    setText("");
    onImported(recipe);
    onClose();
  };

  const handleAIParse = async () => {
    if (!text.trim()) return;
    setLoadingAI(true);
    setNotice(null);
    try {
      const recipe = await webAIService.parseRecipeText(text);
      upsertRecipe(recipe);
      setText("");
      onImported(recipe);
      onClose();
    } catch (err) {
      setNotice(err instanceof Error ? err.message : "AI 解析失败，可使用下方离线解析。");
    } finally {
      setLoadingAI(false);
    }
  };

  return (
    <ModalSheet
      open={open}
      onClose={onClose}
      title="导入与转化菜谱 SOP"
      subtitle="粘贴小红书、B站、下厨房任意食谱文案，自动结构化"
      footer={
        <div className="flex flex-wrap items-center justify-end gap-2">
          <button
            type="button"
            disabled={!text.trim() || loadingAI}
            onClick={handleLocalParse}
            className="fg-btn-surface inline-flex items-center gap-1.5 px-4 py-2 text-[13px] font-semibold cursor-pointer"
          >
            <FileText size={14} />
            <span>离线极速解析</span>
          </button>
          <button
            type="button"
            disabled={!text.trim() || loadingAI || !aiConfig?.isConfigured}
            onClick={() => void handleAIParse()}
            className="fg-btn-accent inline-flex items-center gap-1.5 px-4 py-2 text-[13px] font-semibold cursor-pointer"
          >
            {loadingAI ? <Loader2 size={14} className="animate-spin" /> : <Sparkles size={14} />}
            <span>AI 标准化为 SOP</span>
          </button>
        </div>
      }
    >
      <div className="space-y-3">
        <div className="flex flex-wrap gap-2">
          <button
            type="button"
            onClick={async () => {
              await navigator.clipboard.writeText(BLANK_SOP_TEMPLATE);
              setNotice("空白 SOP 模板已复制到剪贴板");
            }}
            className="fg-btn-surface inline-flex items-center gap-1.5 px-3 py-1.5 text-[12px] font-medium cursor-pointer"
          >
            <Copy size={13} />
            <span>复制标准模板</span>
          </button>
          <button
            type="button"
            onClick={() => setText(SAMPLE_SOP)}
            className="fg-btn-soft px-3 py-1.5 text-[12px] font-semibold cursor-pointer"
          >
            填入示例 SOP
          </button>
        </div>

        {!aiConfig?.isConfigured && (
          <div
            className="flex flex-wrap items-center justify-between gap-2 rounded-[12px] px-3.5 py-2 text-[12px]"
            style={{ backgroundColor: "var(--status-soon-soft)", color: "var(--status-soon)" }}
          >
            <span>未配置云端 AI 时仍可使用「离线极速解析」；如需 AI 标准化，先在云端填入密钥。</span>
            <button
              type="button"
              onClick={() => {
                onClose();
                openCloudAISettings();
              }}
              className="fg-btn-accent px-3 py-1 text-[11px] font-semibold cursor-pointer"
            >
              配置云端 AI
            </button>
          </div>
        )}

        {notice && (
          <div
            className="rounded-[12px] px-3 py-2 text-[12px] font-medium"
            style={{ backgroundColor: "var(--app-accent-soft)", color: "var(--app-accent)" }}
          >
            {notice}
          </div>
        )}

        <textarea
          rows={12}
          value={text}
          onChange={(e) => setText(e.target.value)}
          placeholder="在这里粘贴任意食谱文案、视频简介或 SOP 笔记…"
          className="w-full rounded-[16px] p-3.5 text-[14px] leading-relaxed outline-none"
          style={{
            backgroundColor: "var(--app-surface)",
            border: "1px solid var(--app-border-subtle)",
            color: "var(--app-text-primary)",
          }}
        />
      </div>
    </ModalSheet>
  );
}
