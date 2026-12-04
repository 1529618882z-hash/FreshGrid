import SwiftUI

struct ItemDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let item: InventoryItem
    let zones: [StorageZone]
    let onEdit: (InventoryItem) -> Void

    @State private var refreshToken = 0
    @State private var pendingRecalcDays: Int? = nil
    @State private var showRecalcAlert = false

    var body: some View {
        let _ = refreshToken
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    headerCard
                    quickAdjustCard
                    storageAndOpenedCard
                    if item.kcal > 0 || item.proteinG > 0 || item.carbsG > 0 || item.fatG > 0 {
                        nutritionCard
                    }
                    actionButtons
                }
                .padding(AppSpacing.screenHorizontal)
            }
            .background(Color.appCanvas.ignoresSafeArea())
            .navigationTitle("库存详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("编辑") { onEdit(item) }
                        .fontWeight(.semibold)
                }
            }
            .alert("更新保质期建议", isPresented: $showRecalcAlert) {
                Button("按新条件更新") {
                    if let days = pendingRecalcDays {
                        item.expiryAt = ShelfLifeCalculator.suggestedExpiryDate(days: days)
                        item.expirySource = .ruleTable
                        try? container.inventory.updateItem(item, logAction: .adjusted, delta: nil)
                        container.notifyDataChanged()
                        container.syncExpiryNotifications()
                        refreshToken &+= 1
                    }
                    pendingRecalcDays = nil
                }
                Button("保留原日期", role: .cancel) {
                    pendingRecalcDays = nil
                }
            } message: {
                if let days = pendingRecalcDays {
                    Text("按当前温区与开封状态，本地规则建议保存 \(days) 天。是否覆盖当前过期日期？")
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var headerCard: some View {
        HStack(spacing: 14) {
            IngredientCoverView(
                coverFileName: item.coverFileName,
                coverStyle: item.coverStyle,
                bowlTemplate: item.bowlTemplate,
                itemKind: item.itemKind,
                foodGroup: item.foodGroup,
                size: 78,
                overlayBadgeText: item.expiryAt == nil ? nil : item.expiryBadgeText()
            )

            VStack(alignment: .leading, spacing: 5) {
                Text(item.name)
                    .font(.title3.weight(.bold))
                HStack(spacing: 6) {
                    Text(item.foodGroup.title)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let brand = item.brand, !brand.isEmpty {
                        Text("· \(brand)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 8) {
                    ExpiryPillBadge(text: item.expiryBadgeText(), urgency: item.urgency())
                    if let price = item.totalPrice ?? item.unitPrice {
                        Text(String(format: "¥%.1f", price))
                            .font(.caption.weight(.medium))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: AppRadius.zoneCardPadding)
    }

    private var quickAdjustCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("快捷调整余量")
                    .font(.headline.weight(.semibold))
                Spacer()
                Text(item.formattedAmount)
                    .font(.headline.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(Color.appAccent)
            }

            switch item.measureMode {
            case .exact:
                let step = item.unit.stepAmount
                HStack(spacing: 10) {
                    Button {
                        adjustExact(by: -step)
                    } label: {
                        Label("-\(stepLabel(step))", systemImage: "minus")
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.bordered)

                    Button {
                        adjustExact(by: step)
                    } label: {
                        Label("+\(stepLabel(step))", systemImage: "plus")
                            .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.bordered)
                }

            case .fuzzyLevel:
                HStack(spacing: 8) {
                    ForEach(FuzzyRemainingLevel.allCases) { level in
                        let selected = item.fuzzyLevel == level
                        Button {
                            item.fuzzyLevel = level
                            if level == .empty {
                                try? container.inventory.markConsumed(item)
                                container.notifyDataChanged()
                                container.syncExpiryNotifications()
                                dismiss()
                            } else {
                                try? container.inventory.updateItem(item, logAction: .adjusted, delta: nil)
                                container.notifyDataChanged()
                                refreshToken &+= 1
                            }
                        } label: {
                            Text(level.title)
                                .font(.footnote.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? Color.white : Color.primary)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .background(selected ? Color.appAccent : Color.appSurfaceSecondary, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }

            case .percentage:
                Slider(
                    value: Binding(
                        get: { Double(item.remainingPercent) },
                        set: { newVal in
                            item.remainingPercent = Int(newVal.rounded())
                            try? container.inventory.updateItem(item, logAction: .adjusted, delta: nil)
                            container.notifyDataChanged()
                            refreshToken &+= 1
                        }
                    ),
                    in: 0...100,
                    step: 5
                )
                .tint(Color.appAccent)
            }
        }
        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
    }

    private var storageAndOpenedCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("储存状态")
                .font(.headline.weight(.semibold))

            Toggle("已开封", isOn: Binding(
                get: { item.isOpened },
                set: { newValue in
                    item.isOpened = newValue
                    item.openedAt = newValue ? Date() : nil
                    try? container.inventory.updateItem(item, logAction: .adjusted, delta: nil)
                    container.notifyDataChanged()
                    refreshToken &+= 1
                    promptExpiryRecalculation()
                }
            ))
            .tint(Color.appAccent)

            HStack {
                Text("所在温区")
                Spacer()
                Menu {
                    ForEach(zones, id: \.id) { zone in
                        Button {
                            item.zone = zone
                            try? container.inventory.updateItem(item, logAction: .adjusted, delta: nil)
                            container.notifyDataChanged()
                            refreshToken &+= 1
                            promptExpiryRecalculation()
                        } label: {
                            Label(zone.name, systemImage: zone.iconName)
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Text(item.zone?.name ?? "未分区")
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.caption2)
                    }
                    .foregroundStyle(Color.appAccent)
                }
            }

            if let expiry = item.expiryAt {
                HStack {
                    Text("过期日期")
                    Spacer()
                    Text(expiry, format: .dateTime.year().month().day())
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            if !item.notes.isEmpty {
                Text(item.notes)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }
        }
        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
    }

    private var nutritionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("营养参考")
                    .font(.headline.weight(.semibold))
                Spacer()
                Text(item.nutritionBasis.title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                MacroMetricChip(title: "热量", value: item.kcal, unit: "kcal")
                MacroMetricChip(title: "蛋白", value: item.proteinG, unit: "g")
                MacroMetricChip(title: "碳水", value: item.carbsG, unit: "g")
                MacroMetricChip(title: "脂肪", value: item.fatG, unit: "g")
            }
        }
        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
    }

    private var actionButtons: some View {
        HStack(spacing: 12) {
            Button(role: .destructive) {
                try? container.inventory.markDiscarded(item)
                container.notifyDataChanged()
                container.syncExpiryNotifications()
                dismiss()
            } label: {
                Label("过期丢弃", systemImage: "trash")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glass)

            Button {
                try? container.inventory.markConsumed(item)
                container.notifyDataChanged()
                container.syncExpiryNotifications()
                dismiss()
            } label: {
                Label("标记已用尽", systemImage: "checkmark.circle.fill")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.glassProminent)
            .tint(Color.appAccent)
        }
        .padding(.top, 4)
    }

    private func adjustExact(by delta: Double) {
        let updated = max(0, ((item.quantity + delta) * 10).rounded() / 10)
        if updated <= 0.001 {
            try? container.inventory.markConsumed(item)
            container.notifyDataChanged()
            container.syncExpiryNotifications()
            dismiss()
            return
        }
        item.quantity = updated
        try? container.inventory.updateItem(item, logAction: delta < 0 ? .deducted : .adjusted, delta: delta)
        container.notifyDataChanged()
        refreshToken &+= 1
    }

    private func promptExpiryRecalculation() {
        let zoneType = item.zone?.zoneType ?? .chilled
        let suggestion = ShelfLifeCalculator.suggestedDays(
            name: item.name,
            categoryTag: item.categoryTag,
            itemKind: item.itemKind,
            zoneType: zoneType,
            isOpened: item.isOpened,
            rules: container.shelfLifeRules
        )
        pendingRecalcDays = suggestion.days
        showRecalcAlert = true
    }

    private func stepLabel(_ value: Double) -> String {
        let num = value.truncatingRemainder(dividingBy: 1) == 0 ? String(Int(value)) : String(format: "%.1f", value)
        return "\(num)\(item.unit.displaySymbol)"
    }
}
