import SwiftUI

struct ZoneEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    @State private var zones: [StorageZone] = []
    @State private var editingZone: StorageZone? = nil
    @State private var showCreateForm = false
    @State private var pendingDeleteZone: StorageZone? = nil
    @State private var migrationTargetZoneId: UUID? = nil

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(zones, id: \.id) { zone in
                        HStack(spacing: 12) {
                            Image(systemName: zone.iconName)
                                .font(.headline)
                                .foregroundStyle(Color.forZoneType(zone.zoneType))
                                .frame(width: 28)

                            VStack(alignment: .leading, spacing: 3) {
                                Text(zone.name)
                                    .font(.body.weight(.medium))
                                Text("\(zone.zoneType.title) · \(zone.temperatureLabel) · \(zone.columnSpan == 2 ? "通栏" : "半宽") · \(heightTitle(zone.heightWeight))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Text("\(zone.activeItems.count) 项")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)

                            Button("编辑") {
                                editingZone = zone
                            }
                            .font(.footnote.weight(.medium))
                            .buttonStyle(.borderless)
                        }
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            if zones.count > 1 {
                                Button("删除", role: .destructive) {
                                    prepareDelete(zone)
                                }
                            }
                        }
                    }
                    .onMove(perform: moveZones)
                } header: {
                    Text("拖拽调整层架顺序")
                } footer: {
                    Text("两个相邻的半宽温区会自动并排显示，通栏温区独占整行。")
                }
            }
            .navigationTitle("自定义冰箱分区")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    EditButton()
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showCreateForm = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showCreateForm, onDismiss: reload) {
                ZoneDetailFormSheet(zone: nil, nextSortOrder: zones.count)
            }
            .sheet(item: $editingZone, onDismiss: reload) { zone in
                ZoneDetailFormSheet(zone: zone, nextSortOrder: zone.sortOrder)
            }
            .sheet(item: $pendingDeleteZone) { target in
                ZoneMigrationSheet(
                    deletingZone: target,
                    candidates: zones.filter { $0.id != target.id },
                    selectedTargetId: $migrationTargetZoneId
                ) { destination in
                    try? container.inventory.archiveZone(target, migrateItemsTo: destination)
                    container.notifyDataChanged()
                    pendingDeleteZone = nil
                    reload()
                }
            }
            .onAppear(perform: reload)
        }
    }

    private func reload() {
        zones = (try? container.inventory.fetchZones(includeArchived: false)) ?? []
    }

    private func moveZones(from source: IndexSet, to destination: Int) {
        var reordered = zones
        reordered.move(fromOffsets: source, toOffset: destination)
        zones = reordered
        try? container.inventory.reorderZones(reordered)
        container.notifyDataChanged()
    }

    private func prepareDelete(_ zone: StorageZone) {
        if zone.activeItems.isEmpty {
            try? container.inventory.archiveZone(zone, migrateItemsTo: nil)
            container.notifyDataChanged()
            reload()
        } else {
            migrationTargetZoneId = zones.first(where: { $0.id != zone.id })?.id
            pendingDeleteZone = zone
        }
    }

    private func heightTitle(_ weight: Double) -> String {
        if weight >= 1.6 { return "高格" }
        if weight >= 1.25 { return "中格" }
        return "标准"
    }
}

private struct ZoneDetailFormSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    let zone: StorageZone?
    let nextSortOrder: Int

    @State private var name: String = ""
    @State private var zoneType: StorageZoneType = .chilled
    @State private var temperatureLabel: String = "4-8°C"
    @State private var columnSpan: Int = 2
    @State private var heightWeight: Double = 1.0
    @State private var iconName: String = "refrigerator"

    private let iconOptions = [
        "refrigerator", "thermometer.low", "snowflake", "cabinet",
        "leaf", "fish", "cup.and.saucer", "waterbottle", "shippingbox", "tray.full"
    ]

    var body: some View {
        NavigationStack {
            Form {
                Section("基本信息") {
                    TextField("温区名称，如 冷藏果蔬抽屉", text: $name)
                    Picker("温区类型", selection: $zoneType) {
                        ForEach(StorageZoneType.allCases) { type in
                            Text(type.title).tag(type)
                        }
                    }
                    .onChange(of: zoneType) { _, newValue in
                        if zone == nil {
                            temperatureLabel = newValue.defaultTemperatureLabel
                            iconName = newValue.defaultIconName
                        }
                    }
                    TextField("温度标注", text: $temperatureLabel)
                }

                Section("格块比例") {
                    Picker("宽度跨度", selection: $columnSpan) {
                        Text("半宽").tag(1)
                        Text("通栏").tag(2)
                    }
                    .pickerStyle(.segmented)

                    Picker("高度权重", selection: $heightWeight) {
                        Text("标准").tag(1.0)
                        Text("中格").tag(1.4)
                        Text("高格").tag(1.8)
                    }
                    .pickerStyle(.segmented)
                }

                Section("图标") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 12) {
                        ForEach(iconOptions, id: \.self) { icon in
                            Button {
                                iconName = icon
                            } label: {
                                Image(systemName: icon)
                                    .font(.title3)
                                    .foregroundStyle(iconName == icon ? Color.white : Color.primary)
                                    .frame(width: 44, height: 44)
                                    .background(iconName == icon ? Color.appAccent : Color.appSurfaceSecondary, in: Circle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 6)
                }
            }
            .navigationTitle(zone == nil ? "新增温区" : "编辑温区")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onAppear {
                if let zone {
                    name = zone.name
                    zoneType = zone.zoneType
                    temperatureLabel = zone.temperatureLabel
                    columnSpan = zone.columnSpan
                    heightWeight = zone.heightWeight
                    iconName = zone.iconName
                }
            }
        }
    }

    private func save() {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let temp = temperatureLabel.trimmingCharacters(in: .whitespacesAndNewlines)

        if let zone {
            zone.name = trimmed
            zone.zoneType = zoneType
            zone.temperatureLabel = temp.isEmpty ? zoneType.defaultTemperatureLabel : temp
            zone.columnSpan = columnSpan
            zone.heightWeight = heightWeight
            zone.iconName = iconName
            try? container.inventory.saveZone(zone)
        } else {
            let created = StorageZone(
                name: trimmed,
                zoneType: zoneType,
                temperatureLabel: temp.isEmpty ? zoneType.defaultTemperatureLabel : temp,
                sortOrder: nextSortOrder,
                columnSpan: columnSpan,
                heightWeight: heightWeight,
                iconName: iconName
            )
            try? container.inventory.saveZone(created)
        }
        container.notifyDataChanged()
        dismiss()
    }
}

private struct ZoneMigrationSheet: View {
    @Environment(\.dismiss) private var dismiss
    let deletingZone: StorageZone
    let candidates: [StorageZone]
    @Binding var selectedTargetId: UUID?
    let onConfirm: (StorageZone) -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("「\(deletingZone.name)」内仍有 \(deletingZone.activeItems.count) 项在库食材，删除前请选择迁入的目标温区。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("迁入目标温区") {
                    ForEach(candidates, id: \.id) { zone in
                        Button {
                            selectedTargetId = zone.id
                        } label: {
                            HStack {
                                Image(systemName: zone.iconName)
                                    .foregroundStyle(Color.forZoneType(zone.zoneType))
                                Text(zone.name)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if selectedTargetId == zone.id {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Color.appAccent)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("迁移食材")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("迁移并删除", role: .destructive) {
                        if let id = selectedTargetId, let dest = candidates.first(where: { $0.id == id }) {
                            onConfirm(dest)
                        }
                    }
                    .disabled(selectedTargetId == nil)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
