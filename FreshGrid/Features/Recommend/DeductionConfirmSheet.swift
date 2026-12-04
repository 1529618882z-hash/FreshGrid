import SwiftUI

struct DeductionConfirmSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let recipe: RecipeSnapshot
    let servings: Int
    let inventory: [InventoryItemSnapshot]
    let onCompleted: (MealSlot?) -> Void

    @State private var candidates: [DeductionCandidate] = []
    @State private var logToTodayPlan: Bool = true
    @State private var selectedMealSlot: MealSlot = .lunch
    @State private var loggedServings: Double = 1.0

    var body: some View {
        NavigationStack {
            Form {
                if candidates.isEmpty {
                    Section {
                        Text("当前冰箱中没有与这道食谱直接匹配的在库条目，可直接记录烹饪次数与今日餐次摄入。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Section {
                        ForEach($candidates) { $candidate in
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 10) {
                                    Button {
                                        candidate.isSelected.toggle()
                                    } label: {
                                        Image(systemName: candidate.isSelected ? "checkmark.circle.fill" : "circle")
                                            .font(.title3)
                                            .foregroundStyle(candidate.isSelected ? Color.appAccent : Color.secondary)
                                    }
                                    .buttonStyle(.plain)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(candidate.itemName)
                                            .font(.body.weight(.semibold))
                                        Text(candidate.isFlexibleMatch ? "灵活匹配：\(candidate.ingredientName) → \(candidate.itemName)" : "对应食材：\(candidate.ingredientName)")
                                            .font(.caption)
                                            .foregroundStyle(candidate.isFlexibleMatch ? Color.appAccent : Color.secondary)
                                    }
                                    Spacer()
                                }

                                if candidate.isSelected {
                                    switch candidate.measureMode {
                                    case .exact:
                                        HStack {
                                            Text("当前 \(formatNum(candidate.currentQuantity))\(candidate.unit.displaySymbol)")
                                                .font(.caption)
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            Text("扣减")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            TextField("0", value: $candidate.suggestedDeduction, format: .number)
                                                .keyboardType(.decimalPad)
                                                .multilineTextAlignment(.trailing)
                                                .monospacedDigit()
                                                .frame(width: 68)
                                                .padding(.horizontal, 8)
                                                .padding(.vertical, 4)
                                                .background(Color.appSurfaceSecondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                            Text(candidate.unit.displaySymbol)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }

                                    case .fuzzyLevel:
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text("当前：\(candidate.currentFuzzyLevel.title)，调整后余量：")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            Picker("余量", selection: $candidate.targetFuzzyLevel) {
                                                ForEach(FuzzyRemainingLevel.allCases) { level in
                                                    Text(level.title).tag(level)
                                                }
                                            }
                                            .pickerStyle(.segmented)
                                        }

                                    case .percentage:
                                        VStack(alignment: .leading, spacing: 4) {
                                            HStack {
                                                Text("当前 \(candidate.currentPercent)%")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                Spacer()
                                                Text("扣减后 \(candidate.targetPercent)%")
                                                    .font(.caption.weight(.semibold))
                                                    .foregroundStyle(Color.appAccent)
                                            }
                                            .monospacedDigit()
                                            Slider(
                                                value: Binding(
                                                    get: { Double(candidate.targetPercent) },
                                                    set: { candidate.targetPercent = Int($0.rounded()) }
                                                ),
                                                in: 0...Double(candidate.currentPercent),
                                                step: 5
                                            )
                                            .tint(Color.appAccent)
                                        }
                                    }
                                }
                            }
                            .padding(.vertical, 4)
                        }
                    } header: {
                        Text("确认库存扣减")
                    } footer: {
                        Text("可微调精确克重或下调酱料余量档位，扣减归零的条目会自动移出在库列表。")
                    }
                }

                Section("同步记入今日饮食") {
                    Toggle("记入今日餐次热量", isOn: $logToTodayPlan)
                        .tint(Color.appAccent)
                    if logToTodayPlan {
                        Picker("对应餐次", selection: $selectedMealSlot) {
                            ForEach(MealSlot.allCases) { slot in
                                Text(slot.title).tag(slot)
                            }
                        }
                        Stepper(value: $loggedServings, in: 0.5...Double(max(1, servings)), step: 0.5) {
                            Text("本人食用 \(formatNum(loggedServings)) 份 · \(Int((recipe.perServingNutrition.kcal * loggedServings).rounded())) kcal")
                                .font(.footnote)
                                .monospacedDigit()
                        }
                    }
                }
            }
            .navigationTitle("完成烹饪")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("确认更新") { confirmAndApply() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                candidates = RecipeMatcher.buildDeductionCandidates(
                    recipe: recipe,
                    servings: servings,
                    inventory: inventory
                )
                selectedMealSlot = inferredCurrentSlot()
                loggedServings = 1.0
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func confirmAndApply() {
        try? container.inventory.applyDeductions(candidates)

        if (try? container.recipe.fetchRecipe(id: recipe.id)) == nil {
            _ = try? container.recipe.saveGeneratedRecipe(recipe, favorite: recipe.isFavorite)
        }
        try? container.recipe.incrementCookedCount(id: recipe.id)

        var logged: MealSlot? = nil
        if logToTodayPlan {
            let key = DateKeyFormatter.key(for: Date())
            try? container.mealPlan.assignRecipe(
                dateKey: key,
                slot: selectedMealSlot,
                recipe: recipe,
                servings: loggedServings,
                markCompleted: true,
                deducted: !candidates.filter(\.isSelected).isEmpty
            )
            logged = selectedMealSlot
        }

        container.notifyDataChanged()
        container.syncExpiryNotifications()
        onCompleted(logged)
        dismiss()
    }

    private func inferredCurrentSlot() -> MealSlot {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<10: return .breakfast
        case 10..<15: return .lunch
        case 15..<17: return .snack
        default: return .dinner
        }
    }

    private func formatNum(_ val: Double) -> String {
        val.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(val)) : String(format: "%.1f", val)
    }
}
