import SwiftUI

struct DeductionConfirmSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let recipe: RecipeSnapshot
    let cookingServings: Double
    let targetDateKey: String
    let planContext: MealPlanSourceContext?
    let onCompleted: (MealSyncOutcome) -> Void

    @State private var candidates: [DeductionCandidate] = []
    @State private var logToPlan: Bool = true
    @State private var selectedMealSlot: MealSlot = .lunch
    @State private var loggedServings: Double = 1.0
    @State private var resolvedDateKey: String = ""
    @State private var resolvedEntryId: UUID? = nil
    @State private var autoLinkedSlot: MealSlot? = nil
    @State private var isAdjustingExisting: Bool = false
    @State private var didInit: Bool = false

    init(
        recipe: RecipeSnapshot,
        cookingServings: Double,
        targetDateKey: String = DateKeyFormatter.key(for: Date()),
        planContext: MealPlanSourceContext? = nil,
        onCompleted: @escaping (MealSyncOutcome) -> Void
    ) {
        self.recipe = recipe
        self.cookingServings = max(0.25, cookingServings)
        self.targetDateKey = targetDateKey
        self.planContext = planContext
        self.onCompleted = onCompleted
    }

    private var dateDisplayLabel: String {
        let todayKey = DateKeyFormatter.key(for: Date())
        let activeKey = resolvedDateKey.isEmpty ? targetDateKey : resolvedDateKey
        return activeKey == todayKey ? "今日" : activeKey
    }

    private var selectedDeductionCount: Int {
        candidates.filter(\.isSelected).count
    }

    private var confirmButtonTitle: String {
        if isAdjustingExisting {
            return "保存调整"
        }
        return logToPlan ? "确认并记入" : "确认扣减"
    }

    var body: some View {
        NavigationStack {
            Form {
                planSyncSection
                deductionSection
            }
            .navigationTitle(isAdjustingExisting ? "调整库存扣减" : "做好并记入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(confirmButtonTitle) { confirmAndApply() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear(perform: initializeIfNeeded)
        }
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder
    private var planSyncSection: some View {
        Section {
            if !isAdjustingExisting {
                Toggle("同步记入\(dateDisplayLabel)计划并标记已食用", isOn: $logToPlan)
                    .tint(Color.appAccent)
            }

            if logToPlan || isAdjustingExisting {
                Picker("对应餐次", selection: $selectedMealSlot) {
                    ForEach(MealSlot.allCases) { slot in
                        Text(slot.title).tag(slot)
                    }
                }
                .pickerStyle(.segmented)

                let maxStep = max(6.0, cookingServings)
                Stepper(value: $loggedServings, in: 0.5...maxStep, step: 0.5) {
                    HStack {
                        Text("食用 \(formatNum(loggedServings)) 份")
                        Spacer()
                        Text("\(Int((recipe.perServingNutrition.kcal * loggedServings).rounded())) kcal")
                            .foregroundStyle(Color.appAccent)
                            .fontWeight(.semibold)
                    }
                    .font(.footnote)
                    .monospacedDigit()
                }

                if let linked = autoLinkedSlot {
                    HStack(spacing: 6) {
                        Image(systemName: "link.circle.fill")
                            .font(.caption)
                            .foregroundStyle(Color.appAccent)
                        Text(
                            linked == selectedMealSlot
                                ? "已关联\(dateDisplayLabel)\(linked.title)待吃记录，确认后直接打卡"
                                : "原计划在\(dateDisplayLabel)\(linked.title)，确认后将移至\(selectedMealSlot.title)并打卡"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text(isAdjustingExisting ? "已关联计划 · \(dateDisplayLabel)" : "同步到饮食计划")
        } footer: {
            if cookingServings > loggedServings + 0.01 && (logToPlan || isAdjustingExisting) {
                Text("本次按烹饪 \(formatNum(cookingServings)) 份预填库存扣减，仅记入个人食用 \(formatNum(loggedServings)) 份热量。")
            }
        }
    }

    @ViewBuilder
    private var deductionSection: some View {
        if candidates.isEmpty {
            Section("库存扣减") {
                Text("当前冰箱中没有与这道菜谱匹配的可用条目，可直接确认完成餐次打卡。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        } else {
            Section {
                ForEach($candidates) { $candidate in
                    candidateRow(candidate: $candidate)
                }
            } header: {
                HStack {
                    Text("确认库存扣减 · 已选 \(selectedDeductionCount)/\(candidates.count)")
                    Spacer()
                    Button(selectedDeductionCount > 0 ? "全不扣" : "勾选主料") {
                        toggleAllCandidates()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
                    .textCase(nil)
                }
            } footer: {
                Text(
                    isAdjustingExisting
                        ? "上方余量已按扣减前恢复预览，保存时会自动撤回旧扣减并按当前勾选重新写入。"
                        : "精确条目支持微调数值，跨单位或酱料默认保留手动选择，归零条目自动移出在库列表。"
                )
            }
        }
    }

    private func candidateRow(candidate: Binding<DeductionCandidate>) -> some View {
        let value = candidate.wrappedValue
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Button {
                    candidate.isSelected.wrappedValue.toggle()
                } label: {
                    Image(systemName: value.isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(value.isSelected ? Color.appAccent : Color.secondary)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 2) {
                    Text(value.itemName)
                        .font(.body.weight(.semibold))
                    candidateSubtitle(for: value)
                }
                Spacer()
            }

            if value.isSelected {
                candidateEditor(candidate: candidate)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func candidateSubtitle(for value: DeductionCandidate) -> some View {
        if value.isUnitMismatch {
            let need = value.recipeAmountText.isEmpty ? value.ingredientName : "\(value.ingredientName) \(value.recipeAmountText)"
            Text("单位不同：需 \(need)，库内按「\(value.unit.displaySymbol)」计")
                .font(.caption)
                .foregroundStyle(Color.statusSoon)
        } else if value.isSubstituteMatch {
            Text("跨部位替代：\(value.ingredientName) → \(value.itemName)")
                .font(.caption)
                .foregroundStyle(Color.appAccent)
        } else if value.isFlexibleMatch {
            Text("同系部位：\(value.ingredientName) → \(value.itemName)")
                .font(.caption)
                .foregroundStyle(Color.statusFresh)
        } else {
            let suffix = value.recipeAmountText.isEmpty ? "" : " · \(value.recipeAmountText)"
            Text("对应食材：\(value.ingredientName)\(suffix)")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func candidateEditor(candidate: Binding<DeductionCandidate>) -> some View {
        let value = candidate.wrappedValue
        switch value.measureMode {
        case .exact:
            HStack {
                Text("可用 \(formatNum(value.currentQuantity))\(value.unit.displaySymbol)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Spacer()
                Text("扣减")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("0", value: candidate.suggestedDeduction, format: .number)
                    .keyboardType(.decimalPad)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(width: 68)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.appSurfaceSecondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(value.unit.displaySymbol)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .fuzzyLevel:
            VStack(alignment: .leading, spacing: 4) {
                Text("当前：\(value.currentFuzzyLevel.title)，调整后余量：")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Picker("余量", selection: candidate.targetFuzzyLevel) {
                    ForEach(FuzzyRemainingLevel.allCases) { level in
                        Text(level.title).tag(level)
                    }
                }
                .pickerStyle(.segmented)
            }

        case .percentage:
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("当前 \(value.currentPercent)%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("扣减后 \(value.targetPercent)%")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.appAccent)
                }
                .monospacedDigit()
                Slider(
                    value: Binding(
                        get: { Double(candidate.targetPercent.wrappedValue) },
                        set: { candidate.targetPercent.wrappedValue = Int($0.rounded()) }
                    ),
                    in: 0...Double(max(5, value.currentPercent)),
                    step: 5
                )
                .tint(Color.appAccent)
            }
        }
    }

    private func initializeIfNeeded() {
        guard !didInit else { return }
        didInit = true

        var existingSnapshot: [AppliedInventoryDeduction] = []

        if let ctx = planContext {
            resolvedDateKey = ctx.dateKey
            resolvedEntryId = ctx.entryId
            selectedMealSlot = ctx.slot
            loggedServings = max(0.5, (ctx.servings * 2).rounded() / 2)
            logToPlan = true
            if let live = try? container.mealPlan.fetchEntry(id: ctx.entryId) {
                isAdjustingExisting = live.isCompleted && live.inventoryDeducted
                existingSnapshot = live.deductionSnapshot
                autoLinkedSlot = live.isCompleted ? nil : live.slot
                selectedMealSlot = live.slot
                loggedServings = max(0.5, (live.servings * 2).rounded() / 2)
            } else {
                isAdjustingExisting = ctx.isCompleted && ctx.inventoryDeducted
                autoLinkedSlot = ctx.isCompleted ? nil : ctx.slot
            }
        } else {
            resolvedDateKey = targetDateKey
            if let pending = MealInventoryCoordinator.findMatchingPendingEntry(
                recipeId: recipe.id,
                dateKey: targetDateKey,
                mealPlanRepo: container.mealPlan
            ) {
                resolvedEntryId = pending.id
                selectedMealSlot = pending.slot
                autoLinkedSlot = pending.slot
                loggedServings = max(0.5, (pending.servings * 2).rounded() / 2)
            } else {
                resolvedEntryId = nil
                selectedMealSlot = MealInventoryCoordinator.inferredCurrentSlot()
                autoLinkedSlot = nil
                loggedServings = min(1.0, max(0.5, (cookingServings * 2).rounded() / 2))
            }
            logToPlan = true
            isAdjustingExisting = false
        }

        candidates = MealInventoryCoordinator.buildAdjustmentCandidates(
            recipe: recipe,
            servings: cookingServings,
            inventoryRepo: container.inventory,
            existingSnapshot: existingSnapshot
        )
    }

    private func toggleAllCandidates() {
        let shouldSelect = selectedDeductionCount == 0
        for idx in candidates.indices {
            if shouldSelect {
                let c = candidates[idx]
                candidates[idx].isSelected = (c.measureMode == .exact && !c.isUnitMismatch && c.suggestedDeduction > 0.001)
            } else {
                candidates[idx].isSelected = false
            }
        }
    }

    private func confirmAndApply() {
        let activeDate = resolvedDateKey.isEmpty ? targetDateKey : resolvedDateKey
        if let outcome = container.completeRecipeWithSheet(
            recipe: recipe,
            dateKey: activeDate,
            slot: selectedMealSlot,
            targetEntryId: resolvedEntryId,
            loggedServings: loggedServings,
            logToPlan: logToPlan || isAdjustingExisting,
            candidates: candidates
        ) {
            onCompleted(outcome)
        }
        dismiss()
    }

    private func formatNum(_ val: Double) -> String {
        val.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(val)) : String(format: "%.1f", val)
    }
}
