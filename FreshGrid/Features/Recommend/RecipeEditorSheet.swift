import SwiftUI

struct RecipeEditorSeed: Identifiable {
    let id = UUID()
    var recipe: RecipeSnapshot?
    var isEditingExisting: Bool
}

struct RecipeEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let seed: RecipeEditorSeed
    let onSaved: (RecipeSnapshot) -> Void
    var onDeleted: (() -> Void)? = nil

    @State private var recipeId: UUID = UUID()
    @State private var source: RecipeSource = .manual
    @State private var title: String = ""
    @State private var summary: String = ""
    @State private var baseServings: Int = 1
    @State private var prepMinutes: Int = 15
    @State private var includesInstantFood: Bool = false
    @State private var isFavorite: Bool = false
    @State private var cookedCount: Int = 0

    @State private var selectedFlavors: Set<String> = ["咸鲜"]
    @State private var selectedGoals: Set<String> = ["均衡"]
    @State private var selectedCookware: Set<String> = []

    @State private var ingredients: [RecipeIngredient] = []
    @State private var steps: [EditableStep] = []

    @State private var qualityColor: String = ""
    @State private var qualityTexture: String = ""
    @State private var qualityTaste: String = ""
    @State private var qualityState: String = ""

    @State private var kcalText: String = "0"
    @State private var proteinText: String = "0"
    @State private var carbsText: String = "0"
    @State private var fatText: String = "0"

    @State private var showDeleteConfirm = false
    @State private var didLoad = false

    private struct EditableStep: Identifiable, Hashable {
        var id: UUID = UUID()
        var phase: String
        var instruction: String
        var timerMinutesText: String
    }

    private let flavorChoices = ["清淡", "咸鲜", "酸辣", "重口"]
    private let goalChoices = ["减脂", "均衡", "放纵"]
    private let commonUnits = ["g", "ml", "个", "勺", "小勺", "袋", "盒", "片", "根", "瓣", "份", "适量"]
    private let ingredientGroups = ["主料", "辅料", "腌料", "炒制调料", "酱汁"]
    private let stepPhases = ["预处理", "炒制", "煎制", "蒸制", "炖煮", "焖煮", "烘烤", "组装", "收尾"]

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("菜谱名称，如 番茄滑蛋", text: $title)
                    TextField("一句话亮点（选填）", text: $summary)
                    Stepper(value: $baseServings, in: 1...8) {
                        HStack {
                            Text("基准份量")
                            Spacer()
                            Text("\(baseServings) 人份")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    Stepper(value: $prepMinutes, in: 1...240, step: 5) {
                        HStack {
                            Text("预计耗时")
                            Spacer()
                            Text("\(prepMinutes) 分钟")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    Toggle("包含速食简餐混搭", isOn: $includesInstantFood)
                        .tint(Color.appAccent)
                }

                Section("标签与所需厨具") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("口味").font(.caption).foregroundStyle(.secondary)
                        FlowChipsLayout(spacing: 6) {
                            ForEach(flavorChoices, id: \.self) { tag in
                                SelectableCapsuleChip(title: tag, isSelected: selectedFlavors.contains(tag)) {
                                    toggleSet(&selectedFlavors, value: tag)
                                }
                            }
                        }

                        Text("目标").font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                        FlowChipsLayout(spacing: 6) {
                            ForEach(goalChoices, id: \.self) { tag in
                                SelectableCapsuleChip(title: tag, isSelected: selectedGoals.contains(tag)) {
                                    toggleSet(&selectedGoals, value: tag)
                                }
                            }
                        }

                        Text("厨具").font(.caption).foregroundStyle(.secondary).padding(.top, 4)
                        FlowChipsLayout(spacing: 6) {
                            ForEach(SeedDataBootstrap.defaultCookwareSpecs, id: \.code) { spec in
                                SelectableCapsuleChip(
                                    title: spec.name,
                                    systemImage: spec.icon,
                                    isSelected: selectedCookware.contains(spec.code)
                                ) {
                                    toggleSet(&selectedCookware, value: spec.code)
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    ForEach($ingredients) { $ing in
                        VStack(spacing: 8) {
                            HStack(spacing: 8) {
                                TextField("食材名", text: $ing.name)
                                    .font(.body.weight(.medium))
                                TextField("用量", value: $ing.amount, format: .number)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .monospacedDigit()
                                    .frame(width: 58)
                                Menu {
                                    ForEach(commonUnits, id: \.self) { u in
                                        Button(u) { ing.unit = u }
                                    }
                                } label: {
                                    Text(ing.unit.isEmpty ? "g" : ing.unit)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(Color.appAccent)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Color.appAccentSoft, in: Capsule())
                                }
                            }
                            HStack(spacing: 8) {
                                Menu {
                                    ForEach(ingredientGroups, id: \.self) { g in
                                        Button(g) {
                                            ing.group = g
                                            if g == "腌料" || g == "炒制调料" || g == "酱汁" {
                                                ing.isPantrySeasoning = true
                                            }
                                        }
                                    }
                                } label: {
                                    Text(ing.group ?? (ing.isPantrySeasoning ? "炒制调料" : "主料"))
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.appSurfaceSecondary, in: Capsule())
                                }

                                TextField(
                                    "备注如 4根 / 150-180g",
                                    text: Binding(
                                        get: { ing.note ?? "" },
                                        set: { ing.note = $0.isEmpty ? nil : $0 }
                                    )
                                )
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            }
                            HStack(spacing: 14) {
                                Toggle("调味", isOn: $ing.isPantrySeasoning)
                                    .font(.caption)
                                    .tint(Color.appAccent)
                                Toggle("可选", isOn: $ing.isOptional)
                                    .font(.caption)
                                    .tint(Color.appAccent)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .onDelete { offsets in
                        ingredients.remove(atOffsets: offsets)
                    }

                    Button {
                        ingredients.append(RecipeIngredient(name: "", amount: 100, unit: "g", group: "主料"))
                    } label: {
                        Label("添加食材", systemImage: "plus.circle.fill")
                            .foregroundStyle(Color.appAccent)
                    }
                } header: {
                    Text("量化食材 · \(ingredients.count) 项")
                }

                Section {
                    ForEach(Array(steps.enumerated()), id: \.element.id) { idx, _ in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Text("步骤 \(idx + 1)")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(Color.appAccent)
                                Menu {
                                    Button("无分组") { steps[idx].phase = "" }
                                    ForEach(stepPhases, id: \.self) { p in
                                        Button(p) { steps[idx].phase = p }
                                    }
                                } label: {
                                    Text(steps[idx].phase.isEmpty ? "选阶段" : steps[idx].phase)
                                        .font(.caption2.weight(.medium))
                                        .foregroundStyle(.secondary)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2.5)
                                        .background(Color.appSurfaceSecondary, in: Capsule())
                                }
                                Spacer()
                                Text("计时")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                TextField("0", text: $steps[idx].timerMinutesText)
                                    .keyboardType(.decimalPad)
                                    .multilineTextAlignment(.trailing)
                                    .monospacedDigit()
                                    .frame(width: 44)
                                Text("分")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            TextField("输入具体做法...", text: $steps[idx].instruction, axis: .vertical)
                                .lineLimit(2...5)
                        }
                        .padding(.vertical, 2)
                    }
                    .onDelete { offsets in
                        steps.remove(atOffsets: offsets)
                    }
                    .onMove { from, to in
                        steps.move(fromOffsets: from, toOffset: to)
                    }

                    Button {
                        let lastPhase = steps.last?.phase ?? "炒制"
                        steps.append(EditableStep(phase: lastPhase, instruction: "", timerMinutesText: ""))
                    } label: {
                        Label("添加步骤", systemImage: "plus.circle.fill")
                            .foregroundStyle(Color.appAccent)
                    }
                } header: {
                    Text("烹饪步骤 · \(steps.count) 步")
                }

                Section("成品标准（选填）") {
                    TextField("色泽：如 金黄油亮、肉沫焦香", text: $qualityColor)
                    TextField("口感：如 肉嫩弹牙、爽脆不软塌", text: $qualityTexture)
                    TextField("味道：如 咸鲜微辣、罗勒香突出", text: $qualityTaste)
                    TextField("状态：如 汤汁收干、紧裹米饭", text: $qualityState)
                }

                Section {
                    Button {
                        recalculateNutrition()
                    } label: {
                        Label("按食材库自动估算单份营养", systemImage: "function")
                            .font(.subheadline.weight(.medium))
                    }

                    metricField("热量", text: $kcalText, unit: "kcal")
                    metricField("蛋白质", text: $proteinText, unit: "g")
                    metricField("碳水化合物", text: $carbsText, unit: "g")
                    metricField("脂肪", text: $fatText, unit: "g")
                } header: {
                    Text("单人份营养数值")
                }

                if seed.isEditingExisting {
                    Section {
                        Button("删除此菜谱", role: .destructive) {
                            showDeleteConfirm = true
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(navigationTitleText)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("确认删除这道菜谱？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    try? container.recipe.deleteRecipe(id: recipeId)
                    container.notifyDataChanged()
                    onDeleted?()
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            }
            .onAppear(perform: loadInitial)
        }
    }

    private var navigationTitleText: String {
        if seed.isEditingExisting { return "编辑菜谱" }
        if seed.recipe?.source == .importedText { return "确认转化结果" }
        return "新建菜谱"
    }

    private func metricField(_ label: String, text: Binding<String>, unit: String) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 86)
            Text(unit).foregroundStyle(.secondary)
        }
    }

    private func toggleSet(_ set: inout Set<String>, value: String) {
        if set.contains(value) { set.remove(value) } else { set.insert(value) }
    }

    private func loadInitial() {
        guard !didLoad else { return }
        didLoad = true
        if let rec = seed.recipe {
            recipeId = rec.id
            source = rec.source
            title = rec.title
            summary = rec.summary
            baseServings = max(1, rec.baseServings)
            prepMinutes = max(1, rec.prepMinutes)
            includesInstantFood = rec.includesInstantFood
            isFavorite = rec.isFavorite
            cookedCount = rec.cookedCount
            selectedFlavors = Set(rec.flavorTags)
            selectedGoals = Set(rec.goalTags)
            selectedCookware = Set(rec.requiredCookwareCodes)
            ingredients = rec.ingredients
            steps = rec.steps.sorted(by: { $0.index < $1.index }).map { step in
                let minsText: String
                if let sec = step.timerSeconds, sec > 0 {
                    let mins = Double(sec) / 60.0
                    minsText = mins.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(mins)) : String(format: "%.1f", mins)
                } else {
                    minsText = ""
                }
                return EditableStep(id: step.id, phase: step.phase ?? "", instruction: step.instruction, timerMinutesText: minsText)
            }
            qualityColor = rec.qualityStandards?.color ?? ""
            qualityTexture = rec.qualityStandards?.texture ?? ""
            qualityTaste = rec.qualityStandards?.taste ?? ""
            qualityState = rec.qualityStandards?.state ?? ""
            kcalText = String(Int(rec.perServingNutrition.kcal.rounded()))
            proteinText = String(Int(rec.perServingNutrition.proteinG.rounded()))
            carbsText = String(Int(rec.perServingNutrition.carbsG.rounded()))
            fatText = String(Int(rec.perServingNutrition.fatG.rounded()))
        } else {
            ingredients = [
                RecipeIngredient(name: "", amount: 100, unit: "g", group: "主料")
            ]
            steps = [
                EditableStep(phase: "预处理", instruction: "", timerMinutesText: "")
            ]
        }
    }

    private func recalculateNutrition() {
        let valid = ingredients.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let updated = valid.map { ing -> RecipeIngredient in
            var copy = ing
            copy.estimatedKcal = LocalRecipeTextParser.estimateIngredientKcal(
                name: ing.name,
                amount: ing.amount,
                unit: ing.unit,
                isSeasoning: ing.isPantrySeasoning,
                rules: container.shelfLifeRules
            )
            return copy
        }
        ingredients = updated
        let estimated = LocalRecipeTextParser.estimateNutrition(
            ingredients: updated,
            servings: baseServings,
            rules: container.shelfLifeRules
        )
        kcalText = String(Int(estimated.kcal.rounded()))
        proteinText = String(Int(estimated.proteinG.rounded()))
        carbsText = String(Int(estimated.carbsG.rounded()))
        fatText = String(Int(estimated.fatG.rounded()))
    }

    private func save() {
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return }

        let cleanedIngredients = ingredients.compactMap { ing -> RecipeIngredient? in
            let n = ing.name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !n.isEmpty else { return nil }
            var copy = ing
            copy.name = n
            if copy.estimatedKcal <= 0 {
                copy.estimatedKcal = LocalRecipeTextParser.estimateIngredientKcal(
                    name: n,
                    amount: copy.amount,
                    unit: copy.unit,
                    isSeasoning: copy.isPantrySeasoning,
                    rules: container.shelfLifeRules
                )
            }
            return copy
        }

        let cleanedSteps = steps.enumerated().compactMap { idx, item -> RecipeStep? in
            let text = item.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }
            let timerSec: Int? = Double(item.timerMinutesText).flatMap { $0 > 0 ? Int(($0 * 60).rounded()) : nil }
            let phaseTrimmed = item.phase.trimmingCharacters(in: .whitespacesAndNewlines)
            return RecipeStep(id: item.id, index: idx + 1, phase: phaseTrimmed.isEmpty ? nil : phaseTrimmed, instruction: text, timerSeconds: timerSec)
        }

        let standards = RecipeQualityStandards(
            color: qualityColor.trimmingCharacters(in: .whitespacesAndNewlines),
            texture: qualityTexture.trimmingCharacters(in: .whitespacesAndNewlines),
            taste: qualityTaste.trimmingCharacters(in: .whitespacesAndNewlines),
            state: qualityState.trimmingCharacters(in: .whitespacesAndNewlines)
        )

        var nutrition = NutritionSnapshot(
            kcal: Double(kcalText) ?? 0,
            proteinG: Double(proteinText) ?? 0,
            carbsG: Double(carbsText) ?? 0,
            fatG: Double(fatText) ?? 0
        )
        if nutrition.kcal == 0 && !cleanedIngredients.isEmpty {
            nutrition = LocalRecipeTextParser.estimateNutrition(
                ingredients: cleanedIngredients,
                servings: baseServings,
                rules: container.shelfLifeRules
            )
        }

        let snapshot = RecipeSnapshot(
            id: recipeId,
            title: cleanTitle,
            summary: summary.trimmingCharacters(in: .whitespacesAndNewlines),
            source: source,
            baseServings: baseServings,
            prepMinutes: prepMinutes,
            flavorTags: Array(selectedFlavors).sorted(),
            goalTags: Array(selectedGoals).sorted(),
            includesInstantFood: includesInstantFood,
            requiredCookwareCodes: Array(selectedCookware).sorted(),
            ingredients: cleanedIngredients,
            steps: cleanedSteps,
            qualityStandards: standards.isEmpty ? nil : standards,
            perServingNutrition: nutrition,
            isFavorite: isFavorite,
            cookedCount: cookedCount,
            matchReason: nil
        )

        _ = try? container.recipe.upsertRecipe(snapshot)
        container.notifyDataChanged()
        onSaved(snapshot)
        dismiss()
    }
}
