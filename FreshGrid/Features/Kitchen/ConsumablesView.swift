import SwiftUI

private enum ConsumableFilterMode: Hashable {
    case all
    case attention
    case category(ConsumableCategory)

    var title: String {
        switch self {
        case .all: return "全部"
        case .attention: return "待更换"
        case .category(let cat): return cat.title
        }
    }
}

struct ConsumablesView: View {
    @Environment(AppContainer.self) private var container

    @State private var filterMode: ConsumableFilterMode = .all
    @State private var editorItem: ConsumableEditorSeed? = nil
    @State private var pendingDelete: ConsumableCountdown? = nil
    @State private var undoTargetId: UUID? = nil
    @State private var toastText: String? = nil

    private var now: Date { Date() }

    private var sortedAll: [ConsumableCountdown] {
        let ref = now
        let cal = Calendar.current
        return container.consumables.sorted { lhs, rhs in
            let lDays = lhs.daysRemaining(referenceDate: ref, calendar: cal)
            let rDays = rhs.daysRemaining(referenceDate: ref, calendar: cal)
            if lDays != rDays { return lDays < rDays }
            return lhs.name < rhs.name
        }
    }

    private var attentionCount: Int {
        let ref = now
        let cal = Calendar.current
        return container.consumables.filter { $0.isAttentionNeeded(referenceDate: ref, calendar: cal) }.count
    }

    private var activeCategories: [ConsumableCategory] {
        let present = Set(container.consumables.map(\.category))
        return ConsumableCategory.allCases.filter { present.contains($0) }
    }

    private var filteredItems: [ConsumableCountdown] {
        let ref = now
        let cal = Calendar.current
        return sortedAll.filter { item in
            switch filterMode {
            case .all:
                return true
            case .attention:
                return item.isAttentionNeeded(referenceDate: ref, calendar: cal)
            case .category(let cat):
                return item.category == cat
            }
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                summaryHeaderCard

                if !container.consumables.isEmpty {
                    filterStrip
                }

                if let toastText {
                    toastBanner(toastText)
                }

                listContent
            }
            .padding(.horizontal, AppSpacing.screenHorizontal)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .background(Color.appCanvas.ignoresSafeArea())
        .navigationTitle("耗材倒计时")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    editorItem = ConsumableEditorSeed(existing: nil)
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("新增耗材倒计时")
            }
        }
        .sheet(item: $editorItem) { seed in
            ConsumableEditorSheet(seed: seed) { saved in
                container.upsertConsumable(saved)
            } onDelete: { id in
                container.deleteConsumable(id: id)
            }
        }
        .confirmationDialog(
            "确认删除「\(pendingDelete?.name ?? "")」？",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button("删除耗材", role: .destructive) {
                if let target = pendingDelete {
                    container.deleteConsumable(id: target.id)
                }
                pendingDelete = nil
            }
            Button("取消", role: .cancel) { pendingDelete = nil }
        }
    }

    private func toastBanner(_ text: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "checkmark.circle.fill")
                .font(.footnote)
                .foregroundStyle(Color.statusFresh)
            Text(text)
                .font(.footnote)
                .foregroundStyle(.primary)
            Spacer()
            if let targetId = undoTargetId {
                Button("撤销") {
                    container.undoConsumableReplace(id: targetId)
                    self.toastText = nil
                    self.undoTargetId = nil
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.appAccent)
            }
        }
        .appContentCard(cornerRadius: AppRadius.compactCard, padding: 11)
    }

    @ViewBuilder
    private var listContent: some View {
        if container.consumables.isEmpty {
            emptyWithPresetsCard
        } else if filteredItems.isEmpty {
            AppEmptyPlaceholder(
                icon: "checkmark.seal",
                title: "当前筛选下暂无耗材",
                subtitle: filterMode == .attention ? "所有耗材均在正常使用周期内。" : "切换分类或点击右上角新增耗材。",
                actionTitle: "查看全部"
            ) {
                filterMode = .all
            }
            .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 16)
        } else {
            let ref = now
            let cal = Calendar.current
            ForEach(filteredItems) { item in
                makeCard(for: item, referenceDate: ref, calendar: cal)
            }
        }
    }

    private func makeCard(for item: ConsumableCountdown, referenceDate: Date, calendar: Calendar) -> some View {
        ConsumableCountdownCard(
            item: item,
            referenceDate: referenceDate,
            calendar: calendar,
            onReplace: {
                container.markConsumableReplaced(id: item.id)
                showToast("已重置「\(item.name)」倒计时为 \(item.cycleDays) 天", undoId: item.id)
            },
            onUndoReplace: item.historyDates.isEmpty ? nil : {
                container.undoConsumableReplace(id: item.id)
                showToast("已撤销「\(item.name)」的上次更换记录", undoId: nil)
            },
            onEdit: {
                editorItem = ConsumableEditorSeed(existing: item)
            },
            onDelete: {
                pendingDelete = item
            }
        )
    }

    private var summaryHeaderCard: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("自定义耗材周期")
                    .font(.headline.weight(.bold))
                Text(
                    container.consumables.isEmpty
                        ? "记录滤芯、海绵、油网等更换周期与到期提醒"
                        : "共 \(container.consumables.count) 项 · 待更换 \(attentionCount) 项"
                )
                .font(.caption)
                .monospacedDigit()
                .foregroundStyle(attentionCount > 0 ? Color.statusSoon : Color.secondary)
            }

            Spacer()

            Button {
                editorItem = ConsumableEditorSeed(existing: nil)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "plus")
                        .font(.caption.weight(.bold))
                    Text("新增")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 12)
                .frame(height: 34)
                .background(Color.appAccent, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 14)
    }

    private var filterStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                SelectableCapsuleChip(
                    title: "全部 \(container.consumables.count)",
                    isSelected: filterMode == .all
                ) {
                    filterMode = .all
                }

                SelectableCapsuleChip(
                    title: attentionCount > 0 ? "待更换 \(attentionCount)" : "待更换",
                    isSelected: filterMode == .attention
                ) {
                    filterMode = .attention
                }

                ForEach(activeCategories) { cat in
                    SelectableCapsuleChip(
                        title: cat.title,
                        isSelected: filterMode == .category(cat)
                    ) {
                        filterMode = .category(cat)
                    }
                }
            }
        }
    }

    private var emptyWithPresetsCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            AppEmptyPlaceholder(
                icon: "hourglass",
                title: "暂无耗材倒计时",
                subtitle: "手动添加任意周期耗材，或直接点选下方常见模板快速建立。",
                actionTitle: "自定义新增"
            ) {
                editorItem = ConsumableEditorSeed(existing: nil)
            }

            Text("常见模板一键填入")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 2)

            FlowChipsLayout(spacing: 8) {
                ForEach(ConsumablePreset.defaults) { preset in
                    Button {
                        editorItem = ConsumableEditorSeed(preset: preset)
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: preset.iconName)
                                .font(.caption2)
                                .foregroundStyle(Color.appAccent)
                            Text("\(preset.name) · \(preset.cycleDays)天")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(Color.appSurfaceSecondary, in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .appContentCard(cornerRadius: AppRadius.zoneCard, padding: 14)
    }

    private func showToast(_ text: String, undoId: UUID?) {
        toastText = text
        undoTargetId = undoId
        let captured = text
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            if toastText == captured {
                toastText = nil
                undoTargetId = nil
            }
        }
    }
}

private struct ConsumableCountdownCard: View {
    let item: ConsumableCountdown
    let referenceDate: Date
    let calendar: Calendar
    let onReplace: () -> Void
    let onUndoReplace: (() -> Void)?
    let onEdit: () -> Void
    let onDelete: () -> Void

    private static func shortDate(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }

    var body: some View {
        let urgency = item.urgency(referenceDate: referenceDate, calendar: calendar)
        let daysLeft = item.daysRemaining(referenceDate: referenceDate, calendar: calendar)
        let ratio = item.remainingRatio(referenceDate: referenceDate, calendar: calendar)
        let tint = urgency == .fresh ? Color.appAccent : Color.forUrgency(urgency)
        let due = item.dueDate(calendar: calendar)

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: item.iconName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(tint)
                    .frame(width: 36, height: 36)
                    .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name)
                        .font(.headline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text(item.category.title)
                        Text("·")
                        Text("周期 \(item.cycleDays) 天")
                            .monospacedDigit()
                        if item.replacedCount > 0 {
                            Text("· 已换 \(item.replacedCount) 次")
                                .monospacedDigit()
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                    if !item.notes.isEmpty {
                        Text(item.notes)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                VStack(alignment: .trailing, spacing: 2) {
                    Text(daysLeft < 0 ? "\(-daysLeft)" : "\(daysLeft)")
                        .font(.title3.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(tint)
                    Text(daysLeft < 0 ? "天已超期" : (daysLeft == 0 ? "今日更换" : "天后更换"))
                        .font(.caption2)
                        .foregroundStyle(daysLeft <= 1 ? tint : Color.secondary)
                }
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.15))
                    Capsule()
                        .fill(tint)
                        .frame(width: max(ratio > 0 ? 6 : 0, geo.size.width * ratio))
                }
            }
            .frame(height: 6)

            HStack(spacing: 8) {
                Text("上次 \(Self.shortDate(item.lastReplacedAt, calendar: calendar))")
                Text("·")
                Text("到期 \(Self.shortDate(due, calendar: calendar))")
                Spacer(minLength: 4)

                Button(action: onReplace) {
                    HStack(spacing: 3) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .bold))
                        Text("已更换")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.appAccent, in: Capsule())
                }
                .buttonStyle(.plain)

                Menu {
                    Button(action: onReplace) {
                        Label("记录已更换并重置", systemImage: "arrow.clockwise")
                    }
                    if let onUndoReplace {
                        Button(action: onUndoReplace) {
                            Label("撤销上次更换", systemImage: "arrow.uturn.backward")
                        }
                    }
                    Button(action: onEdit) {
                        Label("编辑耗材", systemImage: "pencil")
                    }
                    Divider()
                    Button(role: .destructive, action: onDelete) {
                        Label("删除耗材", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 26, height: 26)
                        .background(Color.appSurfaceSecondary, in: Circle())
                }
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .appContentCard(cornerRadius: AppRadius.secondaryCard, padding: 14)
        .contentShape(RoundedRectangle(cornerRadius: AppRadius.secondaryCard, style: .continuous))
        .onTapGesture(perform: onEdit)
        .contextMenu {
            Button(action: onReplace) {
                Label("记录已更换并重置", systemImage: "arrow.clockwise")
            }
            if let onUndoReplace {
                Button(action: onUndoReplace) {
                    Label("撤销上次更换", systemImage: "arrow.uturn.backward")
                }
            }
            Button(action: onEdit) {
                Label("编辑耗材", systemImage: "pencil")
            }
            Divider()
            Button(role: .destructive, action: onDelete) {
                Label("删除耗材", systemImage: "trash")
            }
        }
    }
}

struct ConsumableEditorSeed: Identifiable {
    let id = UUID()
    var existing: ConsumableCountdown? = nil
    var preset: ConsumablePreset? = nil
}

private struct ConsumableEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let seed: ConsumableEditorSeed
    let onSave: (ConsumableCountdown) -> Void
    let onDelete: (UUID) -> Void

    @State private var itemId: UUID = UUID()
    @State private var name: String = ""
    @State private var category: ConsumableCategory = .kitchenSupply
    @State private var iconName: String = "hourglass"
    @State private var cycleDays: Int = 30
    @State private var cycleDaysText: String = "30"
    @State private var lastReplacedAt: Date = Date()
    @State private var reminderEnabled: Bool = true
    @State private var remindLeadDays: Int = 3
    @State private var notes: String = ""
    @State private var replacedCount: Int = 0
    @State private var historyDates: [Date] = []
    @State private var showDeleteConfirm = false
    @State private var didInit = false

    private let quickCycles = [7, 14, 30, 60, 90, 180, 365]
    private let leadChoices = [0, 1, 2, 3, 5, 7, 14, 30]
    private let iconChoices = [
        "drop.fill", "drop.halffull", "refrigerator", "fan.fill",
        "washer.fill", "sparkles", "leaf.fill", "cup.and.saucer.fill",
        "wind", "mouth.fill", "flame.fill", "shippingbox.fill",
        "wrench.and.screwdriver.fill", "hourglass", "house.fill", "bolt.fill"
    ]

    private var previewDueDateText: String {
        let cal = Calendar.current
        let start = cal.startOfDay(for: lastReplacedAt)
        let due = cal.date(byAdding: .day, value: max(1, cycleDays), to: start) ?? start
        let c = cal.dateComponents([.year, .month, .day], from: due)
        return String(format: "%04d-%02d-%02d", c.year ?? 2026, c.month ?? 1, c.day ?? 1)
    }

    var body: some View {
        NavigationStack {
            Form {
                if seed.existing == nil {
                    Section("快捷模板") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(ConsumablePreset.defaults) { preset in
                                    Button {
                                        applyPreset(preset)
                                    } label: {
                                        HStack(spacing: 4) {
                                            Image(systemName: preset.iconName)
                                                .font(.caption2)
                                            Text(preset.name)
                                                .font(.caption.weight(.medium))
                                        }
                                        .foregroundStyle(Color.appAccent)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color.appAccentSoft, in: Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }

                Section("基本信息") {
                    TextField("耗材名称，如 净水器 RO 滤芯", text: $name)
                    Picker("分类", selection: $category) {
                        ForEach(ConsumableCategory.allCases) { cat in
                            Text(cat.title).tag(cat)
                        }
                    }
                    TextField("型号或备注，如 小米 600G 滤芯", text: $notes)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("图标")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 8), spacing: 8) {
                            ForEach(iconChoices, id: \.self) { symbol in
                                let selected = iconName == symbol
                                Button {
                                    iconName = symbol
                                } label: {
                                    Image(systemName: symbol)
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(selected ? .white : .primary)
                                        .frame(width: 32, height: 32)
                                        .background(selected ? Color.appAccent : Color.appSurfaceSecondary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                }

                Section {
                    HStack {
                        Text("更换周期")
                        Spacer()
                        TextField("30", text: $cycleDaysText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(width: 72)
                            .onChange(of: cycleDaysText) { _, newValue in
                                if let parsed = Int(newValue.filter(\.isNumber)), parsed >= 1 {
                                    cycleDays = min(3650, parsed)
                                }
                            }
                        Text("天")
                            .foregroundStyle(.secondary)
                    }

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(quickCycles, id: \.self) { days in
                                let active = cycleDays == days
                                Button {
                                    cycleDays = days
                                    cycleDaysText = "\(days)"
                                } label: {
                                    Text(days == 365 ? "1 年" : "\(days) 天")
                                        .font(.caption.weight(active ? .semibold : .regular))
                                        .foregroundStyle(active ? .white : .primary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(active ? Color.appAccent : Color.appSurfaceSecondary, in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }

                    DatePicker("上次更换日期", selection: $lastReplacedAt, displayedComponents: .date)

                    LabeledContent("预计下次更换", value: previewDueDateText)
                } header: {
                    Text("周期与日期")
                }

                Section("本地提醒") {
                    Toggle("到期前发送本地通知", isOn: $reminderEnabled)
                        .tint(Color.appAccent)
                    if reminderEnabled {
                        Picker("提前提醒", selection: $remindLeadDays) {
                            ForEach(leadChoices, id: \.self) { d in
                                Text(d == 0 ? "仅到期当日" : "提前 \(d) 天").tag(d)
                            }
                        }
                    }
                }

                if seed.existing != nil {
                    Section {
                        Button("删除此耗材", role: .destructive) {
                            showDeleteConfirm = true
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle(seed.existing == nil ? "新增耗材" : "编辑耗材")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .confirmationDialog("确认删除此耗材？", isPresented: $showDeleteConfirm, titleVisibility: .visible) {
                Button("删除", role: .destructive) {
                    onDelete(itemId)
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            }
            .onAppear(perform: loadInitial)
        }
    }

    private func loadInitial() {
        guard !didInit else { return }
        didInit = true
        if let existing = seed.existing {
            itemId = existing.id
            name = existing.name
            category = existing.category
            iconName = existing.iconName
            cycleDays = existing.cycleDays
            cycleDaysText = "\(existing.cycleDays)"
            lastReplacedAt = existing.lastReplacedAt
            reminderEnabled = existing.reminderEnabled
            remindLeadDays = existing.remindLeadDays
            notes = existing.notes
            replacedCount = existing.replacedCount
            historyDates = existing.historyDates
        } else if let preset = seed.preset {
            applyPreset(preset)
        }
    }

    private func applyPreset(_ preset: ConsumablePreset) {
        name = preset.name
        category = preset.category
        iconName = preset.iconName
        cycleDays = preset.cycleDays
        cycleDaysText = "\(preset.cycleDays)"
        remindLeadDays = preset.remindLeadDays
        notes = preset.noteHint
    }

    private func save() {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        let safeDays = max(1, min(3650, Int(cycleDaysText.filter(\.isNumber)) ?? cycleDays))
        let item = ConsumableCountdown(
            id: itemId,
            name: cleaned,
            category: category,
            iconName: iconName,
            cycleDays: safeDays,
            lastReplacedAt: lastReplacedAt,
            remindLeadDays: remindLeadDays,
            reminderEnabled: reminderEnabled,
            replacedCount: replacedCount,
            historyDates: historyDates,
            notes: notes,
            updatedAt: Date()
        )
        onSave(item)
        dismiss()
    }
}
