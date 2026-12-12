import SwiftUI

struct KitchenView: View {
    @Environment(AppContainer.self) private var container

    @State private var ownedCookwareCount: Int = 0
    @State private var totalCookwareCount: Int = 0
    @State private var launchTab: LaunchTabOption = .fridge
    @State private var defaultServings: Int = 1
    @State private var expiryRemindersEnabled: Bool = true
    @State private var reminderTime: Date = Date()
    @State private var leadThreeDays: Bool = true
    @State private var leadOneDay: Bool = true
    @State private var leadZeroDay: Bool = true
    @State private var showGoalSheet = false
    @State private var fastingSummary: String = "无断食"
    @State private var kcalSummary: String = "1600 kcal"
    @State private var didLoad = false

    private var aiConfig: AIConfiguration {
        container.currentAIConfiguration()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("核心配置") {
                    NavigationLink {
                        CookwareView()
                    } label: {
                        HStack {
                            Label("家庭厨具档案", systemImage: "frying.pan")
                            Spacer()
                            Text("已拥有 \(ownedCookwareCount)/\(totalCookwareCount)")
                                .font(.footnote)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }

                    NavigationLink {
                        ConsumablesView()
                    } label: {
                        let dueCount = container.dueConsumablesCount()
                        HStack {
                            Label("耗材倒计时", systemImage: "hourglass")
                            Spacer()
                            if container.consumables.isEmpty {
                                Text("点击添加")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            } else if dueCount > 0 {
                                Text("待更换 \(dueCount)/\(container.consumables.count)")
                                    .font(.footnote.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.statusSoon)
                            } else {
                                Text("共 \(container.consumables.count) 项")
                                    .font(.footnote)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    NavigationLink {
                        AISettingsView()
                    } label: {
                        HStack {
                            Label("AI 模型与接口", systemImage: "sparkles")
                            Spacer()
                            Text(aiConfig.isConfigured ? aiConfig.textModel : "未配置")
                                .font(.footnote)
                                .foregroundStyle(aiConfig.isConfigured ? Color.appAccent : Color.secondary)
                                .lineLimit(1)
                        }
                    }

                    NavigationLink {
                        BarcodeSettingsView()
                    } label: {
                        HStack {
                            Label("条码数据源", systemImage: "barcode.viewfinder")
                            Spacer()
                            Text(container.currentBarcodeConfig().summaryLabel)
                                .font(.footnote)
                                .foregroundStyle(container.currentBarcodeConfig().hasMXNZP || container.currentBarcodeConfig().hasCustomAPI ? Color.appAccent : Color.secondary)
                                .lineLimit(1)
                        }
                    }

                    NavigationLink {
                        IngredientAliasSettingsView()
                    } label: {
                        HStack {
                            Label("食材匹配词典", systemImage: "link")
                            Spacer()
                            Text(container.customAliases.isEmpty ? "内置规则" : "自定义 \(container.customAliases.count) 条")
                                .font(.footnote)
                                .monospacedDigit()
                                .foregroundStyle(container.customAliases.isEmpty ? Color.secondary : Color.appAccent)
                        }
                    }

                    Button {
                        showGoalSheet = true
                    } label: {
                        HStack {
                            Label("营养目标与断食", systemImage: "target")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(kcalSummary) · \(fastingSummary)")
                                .font(.footnote)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }

                Section {
                    themeColorPickerRow
                } header: {
                    HStack {
                        Text("外观主题色")
                        Spacer()
                        Text(container.themeColor.title)
                            .foregroundStyle(container.themeColor.accentColor)
                    }
                }

                Section("通用偏好") {
                    Picker("默认启动首页", selection: $launchTab) {
                        ForEach(LaunchTabOption.allCases) { option in
                            Text(option.title).tag(option)
                        }
                    }
                    .onChange(of: launchTab) { _, _ in
                        if didLoad { savePreferences() }
                    }

                    Stepper(value: $defaultServings, in: 1...6) {
                        HStack {
                            Text("默认用餐人数")
                            Spacer()
                            Text("\(defaultServings) 人食")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                    .onChange(of: defaultServings) { _, _ in
                        if didLoad { savePreferences() }
                    }
                }

                Section {
                    Toggle("开启临期本地通知", isOn: $expiryRemindersEnabled)
                        .tint(Color.appAccent)
                        .onChange(of: expiryRemindersEnabled) { _, enabled in
                            if didLoad {
                                if enabled {
                                    Task {
                                        _ = await NotificationService.shared.requestAuthorization()
                                        await MainActor.run { savePreferences() }
                                    }
                                } else {
                                    savePreferences()
                                }
                            }
                        }

                    if expiryRemindersEnabled {
                        DatePicker("每日提醒时间", selection: $reminderTime, displayedComponents: .hourAndMinute)
                            .onChange(of: reminderTime) { _, _ in
                                if didLoad { savePreferences() }
                            }

                        Toggle("提前 3 天提醒", isOn: $leadThreeDays)
                            .tint(Color.appAccent)
                            .onChange(of: leadThreeDays) { _, _ in if didLoad { savePreferences() } }

                        Toggle("提前 1 天提醒", isOn: $leadOneDay)
                            .tint(Color.appAccent)
                            .onChange(of: leadOneDay) { _, _ in if didLoad { savePreferences() } }

                        Toggle("到期当日提醒", isOn: $leadZeroDay)
                            .tint(Color.appAccent)
                            .onChange(of: leadZeroDay) { _, _ in if didLoad { savePreferences() } }
                    }
                } header: {
                    Text("临期提醒")
                }

                Section {
                    NavigationLink {
                        CloudSyncSettingsView()
                    } label: {
                        HStack {
                            Label("双端云同步", systemImage: "icloud.and.arrow.up")
                            Spacer()
                            Text(container.cloudSyncEngine.connectionState.title)
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(
                                    container.cloudSyncEngine.config.isEnabled ? Color.appAccent : Color.secondary
                                )
                        }
                    }
                    LabeledContent("同步架构", value: "Cloudflare D1 + WebSocket")
                    LabeledContent("本机 Agent 联动", value: "Siri 与快捷指令")
                } header: {
                    Text("双端同步与快捷指令")
                } footer: {
                    Text("双端云同步支持免 CloudKit 权限自签部署，与 Web 网页端实时互通。已在系统「快捷指令」中注册 4 项原生指令。")
                }
            }
            .navigationTitle("厨房")
            .sheet(isPresented: $showGoalSheet, onDismiss: loadState) {
                NutritionGoalSheet()
            }
            .onAppear(perform: loadState)
            .onChange(of: container.dataRevision) { _, _ in
                loadState()
            }
        }
    }

    private var themeColorPickerRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(AppThemeColor.allCases) { option in
                    let selected = container.themeColor == option
                    Button {
                        container.updateThemeColor(option)
                    } label: {
                        VStack(spacing: 6) {
                            ZStack {
                                Circle()
                                    .fill(option.accentColor)
                                    .frame(width: 34, height: 34)
                                if selected {
                                    Circle()
                                        .strokeBorder(option.accentColor, lineWidth: 2)
                                        .frame(width: 42, height: 42)
                                    Image(systemName: "checkmark")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.white)
                                }
                            }
                            .frame(width: 44, height: 44)

                            Text(option.title)
                                .font(.caption2.weight(selected ? .semibold : .regular))
                                .foregroundStyle(selected ? .primary : .secondary)
                                .lineLimit(1)
                        }
                        .frame(width: 54)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("主题色 \(option.title)")
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func loadState() {
        let tools = (try? container.cookware.fetchAll()) ?? []
        totalCookwareCount = tools.count
        ownedCookwareCount = tools.filter(\.isOwned).count

        if let settings = try? container.settings.fetchOrCreateSettings() {
            didLoad = false
            launchTab = settings.defaultLaunchTab
            defaultServings = settings.defaultServings
            expiryRemindersEnabled = settings.expiryRemindersEnabled
            var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
            comps.hour = settings.reminderHour
            comps.minute = settings.reminderMinute
            reminderTime = Calendar.current.date(from: comps) ?? Date()
            let leads = Set(settings.expiryLeadDays)
            leadThreeDays = leads.contains(3)
            leadOneDay = leads.contains(1)
            leadZeroDay = leads.contains(0)
            fastingSummary = settings.fastingMode.title
            kcalSummary = "\(Int(settings.dailyKcalTarget.rounded())) kcal"
            didLoad = true
        }
    }

    private func savePreferences() {
        guard let settings = try? container.settings.fetchOrCreateSettings() else { return }
        settings.defaultLaunchTab = launchTab
        settings.defaultServings = defaultServings
        settings.expiryRemindersEnabled = expiryRemindersEnabled
        let comps = Calendar.current.dateComponents([.hour, .minute], from: reminderTime)
        settings.reminderHour = comps.hour ?? 9
        settings.reminderMinute = comps.minute ?? 0

        var leads: [Int] = []
        if leadThreeDays { leads.append(3) }
        if leadOneDay { leads.append(1) }
        if leadZeroDay { leads.append(0) }
        settings.expiryLeadDays = leads.isEmpty ? [1] : leads

        try? container.settings.saveSettings()
        container.notifyDataChanged()
        container.syncExpiryNotifications()
        container.syncConsumableNotifications()
    }
}
