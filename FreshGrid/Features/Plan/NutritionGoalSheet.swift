import SwiftUI

struct NutritionGoalSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppContainer.self) private var container

    @State private var goal: DietGoal = .balanced
    @State private var weightText: String = "65"
    @State private var kcalText: String = "1600"
    @State private var proteinText: String = "100"
    @State private var carbsText: String = "160"
    @State private var fatText: String = "55"

    @State private var fastingMode: FastingMode = .none
    @State private var startDate: Date = Self.dateFromMinute(720)
    @State private var endDate: Date = Self.dateFromMinute(1200)
    @State private var fastingRemindersEnabled: Bool = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("默认饮食目标", selection: $goal) {
                        ForEach(DietGoal.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        Text("参考体重")
                        Spacer()
                        TextField("65", text: $weightText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .frame(width: 72)
                        Text("kg").foregroundStyle(.secondary)
                        Button("一键估算") {
                            let weight = Double(weightText) ?? 65
                            let estimated = NutritionBudgetCalculator.estimateDailyTarget(weightKg: weight, goal: goal)
                            kcalText = String(Int(estimated.kcal))
                            proteinText = String(Int(estimated.proteinG))
                            carbsText = String(Int(estimated.carbsG))
                            fatText = String(Int(estimated.fatG))
                        }
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.bordered)
                    }
                } header: {
                    Text("快速估算")
                } footer: {
                    Text("按体重与目标给出日常参考值，实际配餐可随时手动微调。")
                }

                Section("每日营养目标") {
                    metricRow(title: "总热量", text: $kcalText, unit: "kcal")
                    metricRow(title: "蛋白质", text: $proteinText, unit: "g")
                    metricRow(title: "碳水化合物", text: $carbsText, unit: "g")
                    metricRow(title: "脂肪", text: $fatText, unit: "g")
                }

                Section {
                    Picker("断食方案", selection: $fastingMode) {
                        ForEach(FastingMode.allCases) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .onChange(of: fastingMode) { _, newMode in
                        if let duration = newMode.eatingWindowMinutes {
                            let startMin = Self.minuteFromDate(startDate)
                            endDate = Self.dateFromMinute((startMin + duration) % 1440)
                        }
                    }

                    if fastingMode != .none {
                        DatePicker("进食开始时间", selection: $startDate, displayedComponents: .hourAndMinute)
                            .onChange(of: startDate) { _, newStart in
                                if let duration = fastingMode.eatingWindowMinutes {
                                    let startMin = Self.minuteFromDate(newStart)
                                    endDate = Self.dateFromMinute((startMin + duration) % 1440)
                                }
                            }

                        if fastingMode == .custom {
                            DatePicker("进食结束时间", selection: $endDate, displayedComponents: .hourAndMinute)
                        } else {
                            HStack {
                                Text("自动封口时间")
                                Spacer()
                                Text(DateKeyFormatter.minuteText(Self.minuteFromDate(endDate)))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Toggle("开启开食与封口本地提醒", isOn: $fastingRemindersEnabled)
                            .tint(Color.appAccent)
                            .onChange(of: fastingRemindersEnabled) { _, enabled in
                                if enabled {
                                    Task { _ = await NotificationService.shared.requestAuthorization() }
                                }
                            }
                    }
                } header: {
                    Text("间歇性断食")
                } footer: {
                    Text("16-8 与 18-6 模式下修改开始时间会自动推算结束时间；跳过餐次后预算会重分配至剩余餐次。")
                }
            }
            .navigationTitle("营养目标与断食")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") { save() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear(perform: load)
        }
    }

    private func metricRow(title: String, text: Binding<String>, unit: String) -> some View {
        HStack {
            Text(title)
            Spacer()
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 90)
            Text(unit).foregroundStyle(.secondary)
        }
    }

    private func load() {
        guard let settings = try? container.settings.fetchOrCreateSettings() else { return }
        goal = settings.defaultGoal
        kcalText = String(Int(settings.dailyKcalTarget.rounded()))
        proteinText = String(Int(settings.dailyProteinTargetG.rounded()))
        carbsText = String(Int(settings.dailyCarbsTargetG.rounded()))
        fatText = String(Int(settings.dailyFatTargetG.rounded()))
        fastingMode = settings.fastingMode
        startDate = Self.dateFromMinute(settings.eatingWindowStartMinute)
        endDate = Self.dateFromMinute(settings.eatingWindowEndMinute)
        fastingRemindersEnabled = settings.fastingRemindersEnabled
    }

    private func save() {
        guard let settings = try? container.settings.fetchOrCreateSettings() else { return }
        settings.defaultGoal = goal
        settings.dailyKcalTarget = max(800, Double(kcalText) ?? settings.dailyKcalTarget)
        settings.dailyProteinTargetG = max(20, Double(proteinText) ?? settings.dailyProteinTargetG)
        settings.dailyCarbsTargetG = max(20, Double(carbsText) ?? settings.dailyCarbsTargetG)
        settings.dailyFatTargetG = max(15, Double(fatText) ?? settings.dailyFatTargetG)
        settings.fastingMode = fastingMode
        let startMin = Self.minuteFromDate(startDate)
        settings.eatingWindowStartMinute = startMin
        if let duration = fastingMode.eatingWindowMinutes {
            settings.eatingWindowEndMinute = (startMin + duration) % 1440
        } else {
            settings.eatingWindowEndMinute = Self.minuteFromDate(endDate)
        }
        settings.fastingRemindersEnabled = fastingRemindersEnabled
        try? container.settings.saveSettings()
        container.notifyDataChanged()
        container.syncFastingNotifications()
        dismiss()
    }

    private static func dateFromMinute(_ minute: Int) -> Date {
        let clamped = ((minute % 1440) + 1440) % 1440
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        comps.hour = clamped / 60
        comps.minute = clamped % 60
        return Calendar.current.date(from: comps) ?? Date()
    }

    private static func minuteFromDate(_ date: Date) -> Int {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
    }
}
