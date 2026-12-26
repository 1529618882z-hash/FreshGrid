import { formatIngredientAmount, RecipeRecord } from "../../domain/types";

// Keep the share payload independent of the private recipe, notes and household data.
export function posterContent(recipe: RecipeRecord, servings: number) {
  const scale = servings / Math.max(1, recipe.baseServings);
  const groups = [false, true].map((seasoning) => ({
    title: seasoning ? "配料与调味" : "食材",
    rows: recipe.ingredients.filter((r) => Boolean(r.isPantrySeasoning) === seasoning).map((r) => ({
      label: r.name + (r.isOptional ? " · 可选" : ""),
      amount: r.amount > 0 ? formatIngredientAmount(r, scale) : "适量",
    })),
  })).filter((group) => group.rows.length);
  return {
    title: recipe.title, servings, groups,
    kcal: Math.round(recipe.perServingKcal * servings),
    metrics: [
      ["蛋白质", recipe.perServingProteinG],
      ["碳水", recipe.perServingCarbsG],
      ["脂肪", recipe.perServingFatG],
    ].map(([label, grams]) => ({ label: String(label), value: (Number(grams) * servings).toFixed(1) + " g" })),
  };
}

export function renderPoster(recipe: RecipeRecord, servings: number): HTMLCanvasElement {
  const data = posterContent(recipe, servings);
  const canvas = document.createElement("canvas");
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("无法生成图片");
  const ink = "#1a4036", gold = "#ffc775", paper = "#fcfaf0";
  const font = (size: number, weight: number) =>
    weight + " " + size + 'px system-ui, "PingFang SC", "Microsoft YaHei", sans-serif';
  function wrap(value: string, width: number, style: string) {
    ctx!.font = style;
    const lines: string[] = [];
    let line = "";
    for (const char of value.trim()) {
      if (char === "\n" || (line && ctx!.measureText(line + char).width > width)) {
        lines.push(line);
        line = "";
      }
      if (char !== "\n") line += char;
    }
    return [...lines, line];
  }
  const title = wrap(data.title, 312, font(29, 700));
  const head = 218 + 37 * title.length;
  let height = head + 48;
  const groups = data.groups.map((group, index) => {
    height += 30 + (index ? 22 : 0);
    const rows = group.rows.map(({ label, amount }) => {
      const names = wrap(label, 190, font(15, 500));
      const amounts = wrap(amount, 110, font(15, 700));
      const rowHeight = 20 + 21 * Math.max(names.length, amounts.length);
      height += rowHeight;
      return { names, amounts, rowHeight };
    });
    return { title: group.title, rows };
  });
  if (!groups.length) height += 22;
  const scale = Math.min(3, 8192 / height);
  canvas.width = Math.ceil(360 * scale);
  canvas.height = Math.ceil(height * scale);
  ctx.scale(scale, scale);
  const box = (color: string, x: number, y: number, w: number, h: number) => {
    ctx.fillStyle = color;
    ctx.fillRect(x, y, w, h);
  };
  const text = (value: string, x: number, y: number, style: string, color = ink, right = false, width = 312) => {
    ctx.font = style;
    ctx.fillStyle = color;
    ctx.textAlign = right ? "right" : "left";
    ctx.textBaseline = "middle";
    ctx.fillText(value, x, y, width);
  };
  box(paper, 0, 0, 361, height + 1);
  box(ink, 0, 0, 361, head);
  box(gold, 0, height - 6, 361, 7);
  ctx.beginPath();
  ctx.moveTo(24, 33);
  ctx.quadraticCurveTo(23, 20, 39, 21);
  ctx.quadraticCurveTo(39, 35, 24, 33);
  ctx.fill();
  text("食 材 清 单", 46, 28, font(13, 600), gold);
  text(servings + " 人份", 336, 28, font(13, 600), gold, true);
  title.forEach((line, i) => text(line, 24, 69 + i * 37, font(29, 700), paper));
  const kcal = String(data.kcal);
  text(kcal, 24, head - 112, font(38, 800), gold, false, 210);
  const labelX = 32 + Math.min(210, ctx.measureText(kcal).width);
  text("kcal 总热量", labelX, head - 105, font(13, 500), paper);
  box("#ffffff40", 24, head - 78, 312, 1);
  data.metrics.forEach(({ label, value }, i) => {
    text(label, 24 + 106 * i, head - 56, font(12, 500), "#d2dfd6");
    text(value, 24 + 106 * i, head - 31, font(18, 700), paper, false, 100);
  });
  let y = head + 24;
  if (!groups.length) text("暂无食材记录", 24, y + 10, font(15, 500));
  groups.forEach((group, index) => {
    if (index) y += 22;
    ctx.fillStyle = gold;
    ctx.beginPath();
    ctx.arc(29, y + 11, 5, 0, Math.PI * 2);
    ctx.fill();
    text(group.title, 42, y + 11, font(17, 700));
    y += 30;
    for (const row of group.rows) {
      row.names.forEach((line, i) => text(line, 24, y + 21 + 21 * i, font(15, 500)));
      row.amounts.forEach((line, i) => text(line, 336, y + 21 + 21 * i, font(15, 700), ink, true));
      y += row.rowHeight;
      box("#1a403623", 24, y - 1, 312, 1);
    }
  });
  return canvas;
}

export async function sharePoster(recipe: RecipeRecord, servings: number) {
  // Synchronous encoding preserves the click's user activation on mobile Safari.
  const url = renderPoster(recipe, servings).toDataURL("image/png");
  if (!url.startsWith("data:image/png")) throw new Error("无法生成图片");
  const name = (recipe.title.replace(/[\\/:*?"<>|]/g, "_").slice(0, 64) || "菜谱") + ".png";
  if (navigator.share && navigator.canShare) {
    const bytes = Uint8Array.from(atob(url.split(",")[1]), (c) => c.charCodeAt(0));
    const files = [new File([bytes], name, { type: "image/png" })];
    try {
      if (navigator.canShare({ files })) {
        await navigator.share({ files });
        return;
      }
    } catch (error) {
      if (error instanceof DOMException && error.name === "AbortError") return;
    }
  }
  const link = document.createElement("a");
  link.href = url;
  link.download = name;
  link.click();
  return "已生成菜谱简图，正在下载 PNG";
}
