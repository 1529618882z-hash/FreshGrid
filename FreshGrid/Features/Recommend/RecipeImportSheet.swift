import SwiftUI
import UIKit

struct RecipeImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let onParsed: (RecipeSnapshot) -> Void

    @State private var rawText: String = ""
    @State private var isParsingAI = false
    @State private var errorMessage: String? = nil
    @State private var copiedTemplateNotice = false

    private var hasAIConfig: Bool {
        container.currentAIConfiguration().isConfigured
    }

    private let blankSOPTemplate = """
    [菜品名称] SOP

    份量：1份

    主料：
    [食材名称] [重量]g
    炒制用油 [X]g

    腌料：
    [调料名称] [重量]g

    炒制调料：
    [调料名称] [重量]g

    预处理：
    1. [食材切制方式、大小及厚度]。
    2. [腌制顺序、操作方式及腌制时间]。
    3. [辅料处理与调味汁预混方式]。

    炒制：
    1. [锅具预热、火力及用油量]。
    2. [食材下锅顺序、火力及炒制时间]。
    3. [辅料与调味料加入时机及出锅条件]。

    成品标准：
    - 色泽：
    - 口感：
    - 味道：
    - 状态：

    热量及营养：
    总热量：约[X]kcal
    蛋白质：约[X]g
    脂肪：约[X]g
    碳水化合物：约[X]g
    """

    private let sampleRecipeText = """
    黑椒蒜香鸡腿肉 SOP

    份量：1份

    主料：
    去皮去骨鸡腿肉 180g
    口蘑 100g
    炒制用油 8g

    腌料：
    生抽 10g
    料酒 8g
    黑胡椒 2g
    玉米淀粉 5g

    炒制调料：
    蚝油 10g
    蒜瓣 4瓣，约16g

    预处理：
    1. 鸡腿肉切2cm见方小块，口蘑切片，蒜瓣切末。
    2. 鸡腿肉加腌料抓匀，腌制10分钟。

    炒制：
    1. 平底不粘锅中火预热，倒入8g食用油。
    2. 下鸡腿肉煎4分钟至两面微焦盛出。
    3. 倒入口蘑干煎3分钟出汁，下蒜末爆香。
    4. 倒回鸡肉加蚝油大火翻炒1分钟收汁出锅。

    成品标准：
    - 色泽：鸡肉金黄微焦，口蘑浅棕油亮
    - 口感：鸡肉外微脆内多汁，口蘑弹嫩
    - 味道：咸鲜蒜香，黑椒微辛
    - 状态：盘底无多余明水

    热量及营养：
    总热量：约385kcal
    蛋白质：约39g
    脂肪：约18g
    碳水化合物：约16g
    """

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("粘贴或输入任意菜谱文案")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button("粘贴") {
                            if let clip = UIPasteboard.general.string, !clip.isEmpty {
                                rawText = clip
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.appAccent)

                        Button(copiedTemplateNotice ? "已复制" : "复制空模板") {
                            UIPasteboard.general.string = blankSOPTemplate
                            copiedTemplateNotice = true
                            Task { @MainActor in
                                try? await Task.sleep(for: .seconds(2))
                                copiedTemplateNotice = false
                            }
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)

                        Button("示例") {
                            rawText = sampleRecipeText
                        }
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    }

                    TextEditor(text: $rawText)
                        .font(.body)
                        .frame(minHeight: 240, maxHeight: .infinity)
                        .padding(8)
                        .scrollContentBackground(.hidden)
                        .background(Color.appSurfaceSecondary, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(alignment: .topLeading) {
                            if rawText.isEmpty {
                                Text("例如：\n番茄滑蛋\n材料：番茄2个、鸡蛋3个、生抽1勺、盐适量\n步骤：\n1. 番茄切块，鸡蛋打散\n2. 炒熟鸡蛋盛出，番茄炒出沙焖2分钟\n3. 倒回鸡蛋翻匀出锅")
                                    .font(.footnote)
                                    .foregroundStyle(.tertiary)
                                    .padding(14)
                                    .allowsHitTesting(false)
                            }
                        }

                    Text(hasAIConfig
                         ? "已接入 AI 模型：点击「AI 智能转化」可自动区分主料/配菜/肉类腌料/酱汁料汁、分配每步阶段，并估算干拉条子面等未收录食材热量；也可改用离线规则秒转。"
                         : "已针对标准 SOP 模板深度适配：自动保留主料/腌料/炒制调料/酱汁分组、推断步骤阶段、保留成品标准与原文热量；支持「4根，约12g」合并量化与「150—180g」区间取中值。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 14)

                if let errorMessage {
                    Text(errorMessage)
                        .font(.footnote)
                        .foregroundStyle(Color.statusUrgent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .appContentCard(cornerRadius: AppRadius.compactCard, padding: 12)
                }

                VStack(spacing: 10) {
                    if hasAIConfig {
                        Button {
                            Task { await parseWithAI() }
                        } label: {
                            HStack(spacing: 8) {
                                if isParsingAI {
                                    ProgressView().tint(.white)
                                    Text("AI 正在拆解量化...")
                                } else {
                                    Image(systemName: "sparkles")
                                    Text("AI 智能转化")
                                }
                            }
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Color.appAccent)
                        .disabled(isParsingAI || trimmedText.isEmpty)

                        Button {
                            parseLocally()
                        } label: {
                            Label("离线规则秒转", systemImage: "bolt")
                                .font(.subheadline.weight(.medium))
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.glass)
                        .disabled(isParsingAI || trimmedText.isEmpty)
                    } else {
                        Button {
                            parseLocally()
                        } label: {
                            Label("一键转化为统一菜谱", systemImage: "wand.and.stars")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Color.appAccent)
                        .disabled(trimmedText.isEmpty)
                    }
                }
            }
            .padding(AppSpacing.screenHorizontal)
            .padding(.bottom, 12)
            .background(Color.appCanvas.ignoresSafeArea())
            .navigationTitle("导入菜谱文案")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                if !rawText.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("清空") { rawText = "" }
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var trimmedText: String {
        rawText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func parseLocally() {
        let snapshot = LocalRecipeTextParser.parse(rawText: trimmedText, rules: container.shelfLifeRules)
        dismiss()
        Task { @MainActor in
            onParsed(snapshot)
        }
    }

    private func parseWithAI() async {
        isParsingAI = true
        errorMessage = nil
        defer { isParsingAI = false }
        do {
            let snapshot = try await container.aiService.parseRecipeText(trimmedText)
            dismiss()
            Task { @MainActor in
                onParsed(snapshot)
            }
        } catch {
            errorMessage = "\(error.localizedDescription) 可改点下方「离线规则秒转」。"
        }
    }
}
