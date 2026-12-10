import SwiftUI

struct RecipeEditorSeed: Identifiable {
    let id = UUID()
    var recipe: RecipeSnapshot?
    var isEditingExisting: Bool
    var defaultFolderName: String = ""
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
    @State private var folderName: String = ""
    @State private var showNewFolderAlert = false
    @State private var newFolderDraft: String = ""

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

    // AI action states
    @State private var isOptimizingSOP = false
    @State private var isEstimatingNutrition = false
    @State private var aiStatusMessage: String? = nil
    @State private var aiErrorMessage: String? = nil

    // Custom label prompt alerts
    @State private var customGroupIngredientId: UUID? = nil
    @State private var customGroupDraft: String = ""
    @State private var customPhaseStepId: UUID? = nil
    @State private var customPhaseDraft: String = ""

    @State private var showDeleteConfirm = false
    @State private var didLoad = false

    private struct EditableStep: Identifiable, Hashable {
        var id: UUID = UUID()
        var phase: String
        var instruction: String
        var timerMinutesText: String
    }

    private var hasAIConfig: Bool {
        container.currentAIConfiguration().isConfigured
    }

    private let flavorChoices = ["清淡", "咸鲜", "酸辣", "重口"]
    private let goalChoices = ["减脂", "均衡", "放纵"]
    private let commonUnits = ["g", "ml", "个", "勺", "小勺", "袋", "盒", "片", "根", "瓣", "份", "适量"]
    private let ingredientGroups = [
        "主料", "配菜辅料", "肉类腌料", "酱汁料汁", "炒制调料", "炒制用油", "煮制汤底", "出锅点缀"
    ]
    private let stepPhases = [
        "备菜切配", "腌制上浆", "调制料汁", "焯水煮面", "预处理",
        "炒制", "煎制", "蒸制", "炖煮", "焖煮", "烘烤", "收汁出锅", "组装"
    ]

    private var missingKcalCount: Int {
        ingredients.filter {
            let n = $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return !n.isEmpty
                && $0.estimatedKcal <= 0
                && !RecipeMatcher.isAlwaysAvailableBasic(n)
                && !["盐", "食盐", "小苏打"].contains(n)
        }.count
    }

    var body: some View {
        NavigationStack {
            Form {
                if hasAIConfig {
                    aiAssistSection
                }

                basicSection
                tagsAndCookwareSection
                ingredientsSection
                stepsSection
                qualitySection
                nutritionSection

                if seed.isEditingExisting {
                    Section {
                        Button("删除此菜谱", role: .destructive) {
                            showDeleteConfirm = true
                        }
                        .frame(maxWidth: .infinity)
                        .confirmationDialog("确认删除这道菜谱？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                            Button("删除", role: .destructive) {
                                try? container.recipe.deleteRecipe(id: recipeId)
                                container.notifyDataChanged()
                                onDeleted?()
                                dismiss()
                            }
                            Button("取消", role: .cancel) {}
                        }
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
                        .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isOptimizingSOP)
                }
            }
            .alert("自定义食材分组", isPresented: Binding(
                get: { customGroupIngredientId != nil },
                set: { if !$0 { customGroupIngredientId = nil } }
            )) {
                TextField("如 牛肉腌料 / 炒面料汁", text: $customGroupDraft)
                Button("确定") {
                    if let targetId = customGroupIngredientId,
                       let idx = ingredients.firstIndex(where: { $0.id == targetId }) {
                        let cleaned = customGroupDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !cleaned.isEmpty {
                            ingredients[idx].group = cleaned
                        }
                    }
                    customGroupIngredientId = nil
                }
                Button("取消", role: .cancel) { customGroupIngredientId = nil }
            }
            .alert("自定义步骤阶段", isPresented: Binding(
                get: { customPhaseStepId != nil },
                set: { if !$0 { customPhaseStepId = nil } }
            )) {
                TextField("如 滑炒牛肉 / 煮拉条子", text: $customPhaseDraft)
                Button("确定") {
                    if let targetId = customPhaseStepId,
                       let idx = steps.firstIndex(where: { $0.id == targetId }) {
                        steps[idx].phase = customPhaseDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    customPhaseStepId = nil
                }
                Button("取消", role: .cancel) { customPhaseStepId = nil }
            }
            .alert("AI 处理失败", isPresented: Binding(
                get: { aiErrorMessage != nil },
                set: { if !$0 { aiErrorMessage = nil } }
            )) {
                Button("确定", role: .cancel) { aiErrorMessage = nil }
            } message: {
                Text(aiErrorMessage ?? "")
            }
            .alert("新建菜谱文件夹", isPresented: $showNewFolderAlert) {
                TextField("如 减脂餐 / 盖浇饭 / 拌面", text: $newFolderDraft)
                Button("创建") {
                    if let created = container.addRecipeFolder(newFolderDraft) {
                        folderName = created
                    }
                    newFolderDraft = ""
                }
                Button("取消", role: .cancel) { newFolderDraft = "" }
            }
            .onAppear(perform: loadInitial)
        }
    }

    private var aiAssistSection: some View {
        Section {
            Button {
                Task { await runAISOPOptimize() }
            } label: {
                HStack(spacing: 10) {
                    if isOptimizingSOP {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: "sparkles")
                            .foregroundStyle(Color.appAccent)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(isOptimizingSOP ? "AI 正在重排 SOP 与热量..." : "AI 一键优化分组、阶段与热量")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("自动区分肉类腌料/酱汁料汁/主辅料、补全每步阶段与计时、修正每条食材热量")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 2)
            }
            .disabled(isOptimizingSOP || isEstimatingNutrition || (ingredients.isEmpty && steps.isEmpty))

            if let aiStatusMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(Color.statusFresh)
                    Text(aiStatusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("AI 辅助整理 · \(container.currentAIConfiguration().textModel)")
        }
    }

    private var basicSection: some View {
        Section("基本信息") {
            TextField("菜谱名称，如 过油肉拌面 SOP", text: $title)
            TextField("一句话亮点（选填）", text: $summary)
            HStack {
                Text("所属文件夹")
                Spacer()
                Menu {
                    Button {
                        folderName = ""
                    } label: {
                        if folderName.isEmpty {
                            Label("未分类", systemImage: "checkmark")
                        } else {
                            Text("未分类")
                        }
                    }
                    if !container.recipeFolders.isEmpty {
                        Divider()
                        ForEach(container.recipeFolders, id: \.self) { folder in
                            Button {
                                folderName = folder
                            } label: {
                                if folderName == folder {
                                    Label(folder, systemImage: "checkmark")
                                } else {
                                    Text(folder)
                                }
                            }
                        }
                    }
                    Divider()
                    Button {
                        newFolderDraft = ""
                        showNewFolderAlert = true
                    } label: {
                        Label("新建文件夹...", systemImage: "folder.badge.plus")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: folderName.isEmpty ? "folder" : "folder.fill")
                            .font(.caption)
                        Text(folderName.isEmpty ? "未分类" : folderName)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                    }
                    .font(.subheadline)
                    .foregroundStyle(folderName.isEmpty ? Color.secondary : Color.appAccent)
                }
            }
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
    }

    private var tagsAndCookwareSection: some View {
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
    }

    private var ingredientsSection: some View {
        Section {
            ForEach($ingredients) { $ing in
                VStack(alignment: .leading, spacing: 7) {
                    // Row 1: Name + Amount + Unit
                    HStack(spacing: 8) {
                        TextField("食材名", text: $ing.name)
                            .font(.body.weight(.semibold))
                        TextField("用量", value: $ing.amount, format: .number)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(width: 56)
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

                    // Row 2: Semantic SOP Group + Optional note
                    HStack(spacing: 8) {
                        Menu {
                            ForEach(ingredientGroups, id: \.self) { g in
                                Button(g) {
                                    ing.group = g
                                    if g.contains("腌料") || g.contains("酱汁") || g.contains("调料") || g.contains("用油") {
                                        ing.isPantrySeasoning = true
                                    } else if g == "主料" || g == "配菜辅料" {
                                        ing.isPantrySeasoning = false
                                    }
                                }
                            }
                            Divider()
                            Button("自定义分组...") {
                                customGroupDraft = ing.group ?? ""
                                customGroupIngredientId = ing.id
                            }
                        } label: {
                            let label = (ing.group?.isEmpty == false)
                                ? ing.group!
                                : (ing.isPantrySeasoning ? "炒制调料" : "主料")
                            HStack(spacing: 3) {
                                Text(label)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.appAccent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3.5)
                            .background(Color.appAccentSoft, in: Capsule())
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

                    // Row 3: Editable per-ingredient kcal + compact self-explanatory role chips
                    HStack(spacing: 8) {
                        HStack(spacing: 3) {
                            Text("热量")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            TextField("0", value: $ing.estimatedKcal, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .monospacedDigit()
                                .font(.caption.weight(.medium))
                                .frame(width: 48)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2.5)
                                .background(Color.appSurfaceSecondary, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            Text("kcal")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 4)

                        compactFlagChip(
                            title: "基础调料",
                            active: ing.isPantrySeasoning
                        ) {
                            ing.isPantrySeasoning.toggle()
                        }

                        compactFlagChip(
                            title: "可省略",
                            active: ing.isOptional
                        ) {
                            ing.isOptional.toggle()
                        }
                    }
                }
                .padding(.vertical, 4)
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
            HStack {
                Text("量化食材 · \(ingredients.count) 项")
                Spacer()
                if missingKcalCount > 0 {
                    Text("\(missingKcalCount) 项待补热量")
                        .font(.caption2)
                        .foregroundStyle(Color.statusSoon)
                }
            }
        } footer: {
            Text("「基础调料」指油盐酱醋香料等常备品，不计主料缺口且做完菜默认不强制扣减；「可省略」指不放也能做的点缀配料。每项热量均可直接手动修改或交由 AI 估算。")
        }
    }

    private func compactFlagChip(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(active ? .semibold : .regular))
                .foregroundStyle(active ? Color.white : Color.secondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(active ? Color.appAccent : Color.appSurfaceSecondary, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private var stepsSection: some View {
        Section {
            ForEach($steps) { $step in
                let displayIndex = (steps.firstIndex(where: { $0.id == step.id }) ?? 0) + 1
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Text("步骤 \(displayIndex)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.appAccent)
                        Menu {
                            ForEach(stepPhases, id: \.self) { p in
                                Button(p) { step.phase = p }
                            }
                            Divider()
                            Button("自定义阶段...") {
                                customPhaseDraft = step.phase
                                customPhaseStepId = step.id
                            }
                            Button("清除阶段") { step.phase = "" }
                        } label: {
                            let label = step.phase.isEmpty ? "选阶段" : step.phase
                            HStack(spacing: 3) {
                                Text(label)
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 8, weight: .bold))
                            }
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(step.phase.isEmpty ? Color.secondary : Color.appAccent)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(step.phase.isEmpty ? Color.appSurfaceSecondary : Color.appAccentSoft, in: Capsule())
                        }
                        Spacer()
                        Text("计时")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        TextField("0", text: $step.timerMinutesText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(width: 44)
                        Text("分")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    TextField("输入具体做法...", text: $step.instruction, axis: .vertical)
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
        } footer: {
            Text("可直接点顶部「AI 一键优化分组、阶段与热量」自动分配所有步骤阶段与计时。")
        }
    }

    private var qualitySection: some View {
        Section("成品标准（选填）") {
            TextField("色泽：如 金黄油亮、肉片微焦", text: $qualityColor)
            TextField("口感：如 肉嫩弹牙、面条劲道", text: $qualityTexture)
            TextField("味道：如 咸鲜微辣、蒜香突出", text: $qualityTaste)
            TextField("状态：如 汤汁收干、紧裹面条", text: $qualityState)
        }
    }

    private var nutritionSection: some View {
        Section {
            if hasAIConfig {
                Button {
                    Task { await runAINutritionEstimate() }
                } label: {
                    HStack(spacing: 8) {
                        if isEstimatingNutrition {
                            ProgressView().controlSize(.small)
                            Text("AI 正在逐项核算热量...")
                        } else {
                            Image(systemName: "sparkles")
                            Text("AI 估算每项食材与单份营养")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
                }
                .disabled(isEstimatingNutrition || isOptimizingSOP || ingredients.isEmpty)
            }

            HStack(spacing: 12) {
                Button {
                    sumCaloriesFromIngredients()
                } label: {
                    Label("按明细求和", systemImage: "sum")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)

                Button {
                    recalculateNutritionLocally()
                } label: {
                    Label("本地库重算", systemImage: "internaldrive")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
            }

            metricField("热量", text: $kcalText, unit: "kcal")
            metricField("蛋白质", text: $proteinText, unit: "g")
            metricField("碳水化合物", text: $carbsText, unit: "g")
            metricField("脂肪", text: $fatText, unit: "g")
        } header: {
            Text("单人份营养数值")
        } footer: {
            Text("本地库查不到的特色食材如干拉条子面，可点「AI 估算每项食材与单份营养」自动补全，或直接改单条热量后点「按明细求和」。")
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
            applySnapshot(rec)
            if folderName.isEmpty && !seed.defaultFolderName.isEmpty {
                folderName = seed.defaultFolderName
            }
        } else {
            folderName = seed.defaultFolderName
            ingredients = [
                RecipeIngredient(name: "", amount: 100, unit: "g", group: "主料")
            ]
            steps = [
                EditableStep(phase: "备菜切配", instruction: "", timerMinutesText: "")
            ]
        }
    }

    private func applySnapshot(_ rec: RecipeSnapshot) {
        recipeId = rec.id
        source = rec.source
        title = rec.title
        summary = rec.summary
        baseServings = max(1, rec.baseServings)
        prepMinutes = max(1, rec.prepMinutes)
        includesInstantFood = rec.includesInstantFood
        isFavorite = rec.isFavorite
        cookedCount = rec.cookedCount
        folderName = rec.folderName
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
    }

    private func currentDraftSnapshot() -> RecipeSnapshot {
        let cleanedIngredients = ingredients.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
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
        return RecipeSnapshot(
            id: recipeId,
            title: title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "未命名菜谱" : title.trimmingCharacters(in: .whitespacesAndNewlines),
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
            perServingNutrition: NutritionSnapshot(
                kcal: Double(kcalText) ?? 0,
                proteinG: Double(proteinText) ?? 0,
                carbsG: Double(carbsText) ?? 0,
                fatG: Double(fatText) ?? 0
            ),
            isFavorite: isFavorite,
            cookedCount: cookedCount,
            matchReason: nil,
            folderName: folderName.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    private func runAISOPOptimize() async {
        isOptimizingSOP = true
        aiErrorMessage = nil
        defer { isOptimizingSOP = false }
        do {
            let draft = currentDraftSnapshot()
            let optimized = try await container.aiService.optimizeRecipeSOP(draft)
            applySnapshot(optimized)
            let groupCount = Set(optimized.ingredients.compactMap(\.group)).count
            let phaseCount = Set(optimized.steps.compactMap(\.phase)).count
            aiStatusMessage = "AI 已优化：\(groupCount) 类食材分组、\(phaseCount) 个步骤阶段，单份约 \(Int(optimized.perServingNutrition.kcal.rounded())) kcal。"
        } catch {
            aiErrorMessage = error.localizedDescription
        }
    }

    private func runAINutritionEstimate() async {
        let valid = ingredients.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !valid.isEmpty else { return }
        isEstimatingNutrition = true
        aiErrorMessage = nil
        defer { isEstimatingNutrition = false }
        do {
            let outcome = try await container.aiService.estimateRecipeNutrition(
                title: title,
                servings: baseServings,
                ingredients: valid
            )
            ingredients = outcome.ingredients
            kcalText = String(Int(outcome.perServing.kcal.rounded()))
            proteinText = String(Int(outcome.perServing.proteinG.rounded()))
            carbsText = String(Int(outcome.perServing.carbsG.rounded()))
            fatText = String(Int(outcome.perServing.fatG.rounded()))
            aiStatusMessage = "AI 已补全 \(outcome.ingredients.count) 项食材热量，单份约 \(Int(outcome.perServing.kcal.rounded())) kcal。"
        } catch {
            aiErrorMessage = error.localizedDescription
        }
    }

    private func sumCaloriesFromIngredients() {
        let total = ingredients.reduce(0.0) { $0 + max(0, $1.estimatedKcal) }
        let perServing = (total / Double(max(1, baseServings))).rounded()
        kcalText = String(Int(perServing))
        aiStatusMessage = "已按当前食材明细求和更新单份热量：\(Int(perServing)) kcal。"
    }

    private func recalculateNutritionLocally() {
        let valid = ingredients.filter { !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        let updated = valid.map { ing -> RecipeIngredient in
            var copy = ing
            let localEst = LocalRecipeTextParser.estimateIngredientKcal(
                name: ing.name,
                amount: ing.amount,
                unit: ing.unit,
                isSeasoning: ing.isPantrySeasoning,
                rules: container.shelfLifeRules
            )
            // Keep existing manual/AI value if local DB doesn't recognize this ingredient
            if localEst > 0 {
                copy.estimatedKcal = localEst
            }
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

        var snapshot = currentDraftSnapshot()
        snapshot.ingredients = snapshot.ingredients.map { ing in
            var copy = ing
            copy.name = ing.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if copy.estimatedKcal <= 0 {
                copy.estimatedKcal = LocalRecipeTextParser.estimateIngredientKcal(
                    name: copy.name,
                    amount: copy.amount,
                    unit: copy.unit,
                    isSeasoning: copy.isPantrySeasoning,
                    rules: container.shelfLifeRules
                )
            }
            return copy
        }

        if snapshot.perServingNutrition.kcal == 0 && !snapshot.ingredients.isEmpty {
            snapshot.perServingNutrition = LocalRecipeTextParser.estimateNutrition(
                ingredients: snapshot.ingredients,
                servings: baseServings,
                rules: container.shelfLifeRules
            )
        }

        _ = try? container.recipe.upsertRecipe(snapshot)
        container.notifyDataChanged()
        onSaved(snapshot)
        dismiss()
    }
}
