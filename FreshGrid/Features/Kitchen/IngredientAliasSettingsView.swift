import SwiftUI

struct IngredientAliasSettingsView: View {
    @Environment(AppContainer.self) private var container

    @State private var showAddSheet = false
    @State private var inventoryNames: [String] = []

    var body: some View {
        List {
            if container.customAliases.isEmpty {
                emptySection
            } else {
                rulesSection
            }
            builtInHintSection
        }
        .navigationTitle("食材匹配词典")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("新增食材映射")
            }
        }
        .sheet(isPresented: $showAddSheet) {
            AddIngredientAliasSheet(inventoryNames: inventoryNames)
        }
        .onAppear(perform: loadInventoryNames)
    }

    private var emptySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                Text("暂无自定义映射")
                    .font(.subheadline.weight(.semibold))
                Text("已内置肉类部位层级、形态隔离与加工品过滤。针对特殊品牌或自定商品名，点右上角加号添加双向映射。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    showAddSheet = true
                } label: {
                    Text("新增一条映射")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.appAccent)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Color.appAccentSoft, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(.top, 2)
            }
            .padding(.vertical, 6)
        } header: {
            Text("自定义规则")
        }
    }

    private var rulesSection: some View {
        Section("自定义规则 · \(container.customAliases.count)") {
            ForEach(container.customAliases) { rule in
                aliasRow(rule)
            }
            .onDelete(perform: deleteAtOffsets)
        }
    }

    private func aliasRow(_ rule: IngredientAliasRule) -> some View {
        HStack(spacing: 8) {
            Text(rule.recipeTerm)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
            Image(systemName: "arrow.left.arrow.right")
                .font(.caption2)
                .foregroundStyle(Color.appAccent)
            Text(rule.inventoryTerm)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 4)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                container.deleteIngredientAlias(id: rule.id)
            } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private var builtInHintSection: some View {
        Section("匹配优先级") {
            VStack(alignment: .leading, spacing: 6) {
                Text("1. 自定义映射与完全同名优先命中")
                Text("2. 泛称主料优先匹配同形态整肉子部位，例如牛肉优先匹配牛里脊与牛上脑")
                Text("3. 炖煮部位与肉馅作为次级候选，避免肉馅覆盖整肉")
                Text("4. 酱料、肉丸、肉干、面点与生鲜原料自动隔离")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .padding(.vertical, 4)
        }
    }

    private func deleteAtOffsets(_ offsets: IndexSet) {
        let targets = offsets.compactMap { idx -> UUID? in
            guard container.customAliases.indices.contains(idx) else { return nil }
            return container.customAliases[idx].id
        }
        for id in targets {
            container.deleteIngredientAlias(id: id)
        }
    }

    private func loadInventoryNames() {
        let items = (try? container.inventory.fetchActiveItems()) ?? []
        var seen = Set<String>()
        var names: [String] = []
        for item in items where seen.insert(item.name).inserted {
            names.append(item.name)
        }
        inventoryNames = names
    }
}

private struct AddIngredientAliasSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let inventoryNames: [String]

    @State private var recipeTerm: String = ""
    @State private var inventoryTerm: String = ""

    private var canSave: Bool {
        let left = recipeTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        let right = inventoryTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        return !left.isEmpty && !right.isEmpty && left.lowercased() != right.lowercased()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("双向等同规则") {
                    TextField("菜谱食材名，如 牛肉 / 牛奶", text: $recipeTerm)
                    TextField("冰箱食材名，如 山姆原切牛柳 / A2β-酪蛋白", text: $inventoryTerm)
                }

                if !inventoryNames.isEmpty {
                    Section("快速填入当前冰箱食材") {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(inventoryNames.prefix(24), id: \.self) { name in
                                    SelectableCapsuleChip(
                                        title: name,
                                        isSelected: inventoryTerm == name
                                    ) {
                                        inventoryTerm = name
                                    }
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("新增食材映射")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        container.addIngredientAlias(recipeTerm: recipeTerm, inventoryTerm: inventoryTerm)
                        dismiss()
                    }
                    .disabled(!canSave)
                }
            }
        }
        .presentationDetents([.medium])
    }
}

struct BindInventoryAliasSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let recipeTerm: String
    let inventoryItems: [InventoryItemSnapshot]

    @State private var searchText: String = ""

    private var availableItems: [InventoryItemSnapshot] {
        filterItems(inventoryItems.filter(\.isAvailableForCooking))
    }

    private var expiredItems: [InventoryItemSnapshot] {
        filterItems(inventoryItems.filter { $0.urgency == .expired })
    }

    var body: some View {
        NavigationStack {
            List {
                headerSection
                availableSection
                if !expiredItems.isEmpty {
                    expiredSection
                }
            }
            .navigationTitle("关联库内食材")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "筛选冰箱内食材名称")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var headerSection: some View {
        Section {
            HStack(spacing: 8) {
                Text("菜谱需要")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(recipeTerm)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.appAccent)
                Spacer()
                Text("点击下方条目永久关联")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var availableSection: some View {
        Section("可用库存 · \(availableItems.count)") {
            if availableItems.isEmpty {
                Text("没有符合条件的可用库存")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(availableItems) { item in
                    Button {
                        container.addIngredientAlias(recipeTerm: recipeTerm, inventoryTerm: item.name)
                        dismiss()
                    } label: {
                        availableRow(item)
                    }
                }
            }
        }
    }

    private func availableRow(_ item: InventoryItemSnapshot) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                Text("\(item.zoneName) · \(item.formattedAmount)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let days = item.daysRemaining {
                Text(days <= 0 ? "今日到期" : "剩 \(days) 天")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(days <= 3 ? Color.statusSoon : Color.secondary)
            }
            Image(systemName: "link.badge.plus")
                .font(.subheadline)
                .foregroundStyle(Color.appAccent)
        }
    }

    private var expiredSection: some View {
        Section {
            ForEach(expiredItems) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.name)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Text("\(item.zoneName) · \(item.formattedAmount)")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Text("已过期")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Color.statusUrgent)
                }
            }
        } header: {
            Text("已过期 · 不参与匹配")
        } footer: {
            Text("已过期库存不会参与菜谱与缺料匹配，如需继续使用请先在冰箱页更新保质期。")
        }
    }

    private func filterItems(_ source: [InventoryItemSnapshot]) -> [InventoryItemSnapshot] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered: [InventoryItemSnapshot]
        if q.isEmpty {
            filtered = source
        } else {
            filtered = source.filter { item in
                item.name.lowercased().contains(q)
                    || item.zoneName.lowercased().contains(q)
                    || RecipeMatcher.matchesSearchQuery(q, itemName: item.name, categoryTag: item.categoryTag)
            }
        }
        var seen = Set<String>()
        var unique: [InventoryItemSnapshot] = []
        for item in filtered where seen.insert(item.name).inserted {
            unique.append(item)
        }
        return unique.sorted { lhs, rhs in
            let lHint = RecipeMatcher.matchesSearchQuery(recipeTerm, itemName: lhs.name, categoryTag: lhs.categoryTag)
            let rHint = RecipeMatcher.matchesSearchQuery(recipeTerm, itemName: rhs.name, categoryTag: rhs.categoryTag)
            if lHint != rHint { return lHint }
            return lhs.name < rhs.name
        }
    }
}
