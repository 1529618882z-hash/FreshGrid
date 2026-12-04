import SwiftUI

struct QuickDecisionSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Binding var filter: RecommendationFilter
    let cookware: [CookwareItem]
    let hasAIConfig: Bool
    let onApplyLocal: () -> Void
    let onGenerateAI: () -> Void

    private var ownedCookware: [CookwareItem] {
        cookware.filter(\.isOwned)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    sectionBlock("库存策略") {
                        VStack(spacing: 8) {
                            ForEach(InventoryMatchStrategy.allCases) { strategy in
                                let selected = filter.strategy == strategy
                                Button {
                                    filter.strategy = strategy
                                } label: {
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(strategy.title)
                                                .font(.subheadline.weight(.semibold))
                                                .foregroundStyle(.primary)
                                            Text(strategy.subtitle)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(selected ? Color.appAccent : Color.secondary)
                                    }
                                    .padding(11)
                                    .appConcentricTile(
                                        minimumRadius: 12,
                                        fill: selected ? Color.appAccentSoft : Color.appSurfaceSecondary
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    sectionBlock("用餐人数") {
                        HStack {
                            Text("按人数自动缩放食谱用量与热量")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Stepper(value: $filter.servings, in: 1...6) {
                                Text("\(filter.servings) 人食")
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                            }
                            .fixedSize()
                        }
                    }

                    sectionBlock("口味倾向") {
                        FlowChipsLayout(spacing: 8) {
                            ForEach(FlavorPreference.allCases) { item in
                                SelectableCapsuleChip(
                                    title: item.rawValue,
                                    isSelected: filter.flavor == item
                                ) {
                                    filter.flavor = item
                                }
                            }
                        }
                    }

                    sectionBlock("饮食目标") {
                        FlowChipsLayout(spacing: 8) {
                            SelectableCapsuleChip(title: "不限", isSelected: filter.goal == nil) {
                                filter.goal = nil
                            }
                            ForEach(DietGoal.allCases) { goal in
                                SelectableCapsuleChip(
                                    title: goal.title,
                                    isSelected: filter.goal == goal
                                ) {
                                    filter.goal = goal
                                }
                            }
                        }
                    }

                    sectionBlock("餐食形态") {
                        FlowChipsLayout(spacing: 8) {
                            ForEach(MealStyleFilter.allCases) { style in
                                SelectableCapsuleChip(
                                    title: style.rawValue,
                                    isSelected: filter.mealStyle == style
                                ) {
                                    filter.mealStyle = style
                                }
                            }
                        }
                    }

                    sectionBlock("烹饪时长上限") {
                        FlowChipsLayout(spacing: 8) {
                            ForEach(PrepTimeLimit.allCases) { limit in
                                SelectableCapsuleChip(
                                    title: limit.title,
                                    isSelected: filter.maxPrepMinutes == limit
                                ) {
                                    filter.maxPrepMinutes = limit
                                }
                            }
                        }
                    }

                    sectionBlock("厨具约束") {
                        VStack(alignment: .leading, spacing: 10) {
                            Toggle("仅限已登记厨具", isOn: $filter.restrictToOwnedCookware)
                                .tint(Color.appAccent)

                            if !ownedCookware.isEmpty {
                                Text("临时指定单件厨具")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                FlowChipsLayout(spacing: 8) {
                                    SelectableCapsuleChip(
                                        title: "全部可用",
                                        isSelected: filter.pinnedCookwareCode == nil
                                    ) {
                                        filter.pinnedCookwareCode = nil
                                    }
                                    ForEach(ownedCookware, id: \.id) { tool in
                                        let key = tool.code.isEmpty ? tool.name : tool.code
                                        SelectableCapsuleChip(
                                            title: tool.name,
                                            systemImage: tool.iconName,
                                            isSelected: filter.pinnedCookwareCode == key
                                        ) {
                                            filter.pinnedCookwareCode = (filter.pinnedCookwareCode == key ? nil : key)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(AppSpacing.screenHorizontal)
                .padding(.bottom, 16)
            }
            .background(Color.appCanvas.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    Button {
                        onApplyLocal()
                        dismiss()
                    } label: {
                        Text(hasAIConfig ? "筛选本地" : "生成推荐")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(.glass)

                    if hasAIConfig {
                        Button {
                            onGenerateAI()
                            dismiss()
                        } label: {
                            Label("AI 生成推荐", systemImage: "sparkles")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 46)
                        }
                        .buttonStyle(.glassProminent)
                        .tint(Color.appAccent)
                    }
                }
                .padding(.horizontal, AppSpacing.screenHorizontal)
                .padding(.vertical, 10)
            }
            .navigationTitle("不知道吃什么")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("重置") {
                        filter = RecommendationFilter()
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("关闭") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func sectionBlock<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline.weight(.semibold))
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
    }
}
