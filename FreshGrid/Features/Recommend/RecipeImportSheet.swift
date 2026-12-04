import SwiftUI
import UIKit

struct RecipeImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let onParsed: (RecipeSnapshot) -> Void

    @State private var rawText: String = ""
    @State private var isParsingAI = false
    @State private var errorMessage: String? = nil

    private var hasAIConfig: Bool {
        container.currentAIConfiguration().isConfigured
    }

    private let sampleRecipeText = """
    电饭煲嫩滑番茄牛肉焖饭
    1人份，耗时约25分钟

    食材：
    大米 80g
    牛里脊 120g
    番茄 1个
    口蘑 60g
    生抽 1勺
    蚝油 1小勺
    黑胡椒 适量

    步骤：
    1. 牛里脊切薄片，加生抽、蚝油和黑胡椒抓匀腌制10分钟。
    2. 大米淘洗入电饭煲，加水略少于平时煮饭量，铺上口蘑片和整颗划十字的番茄。
    3. 按快煮键煮15分钟，开盖铺上牛肉片再焖5分钟。
    4. 捣碎番茄拌匀即可开吃。
    """

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("粘贴或输入任意菜谱文案")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Button("粘贴剪贴板") {
                            if let clip = UIPasteboard.general.string, !clip.isEmpty {
                                rawText = clip
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.appAccent)

                        Button("填入示例") {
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

                    Text("支持直接粘贴自己写的备忘录、聊天记录或图文菜谱；自动识别菜名、人数、食材克重、估算热量、厨具与步骤计时，并在下一步允许逐项修改。")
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
