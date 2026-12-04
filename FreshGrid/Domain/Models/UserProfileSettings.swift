import Foundation
import SwiftData

@Model
final class UserProfileSettings {
    var id: UUID = UUID()
    var profileKey: String = "default"
    var defaultServings: Int = 1
    var defaultGoalRaw: String = DietGoal.balanced.rawValue
    var dailyKcalTarget: Double = 1600
    var dailyProteinTargetG: Double = 100
    var dailyCarbsTargetG: Double = 160
    var dailyFatTargetG: Double = 55
    var fastingModeRaw: String = FastingMode.none.rawValue
    var eatingWindowStartMinute: Int = 720
    var eatingWindowEndMinute: Int = 1200
    var fastingRemindersEnabled: Bool = false
    var expiryRemindersEnabled: Bool = true
    var defaultLaunchTabRaw: String = LaunchTabOption.fridge.rawValue
    var expiryLeadDaysJSON: String = "[3,1,0]"
    var reminderHour: Int = 9
    var reminderMinute: Int = 0
    var updatedAt: Date = Date()

    init(
        id: UUID = UUID(),
        profileKey: String = "default",
        defaultServings: Int = 1,
        defaultGoal: DietGoal = .balanced,
        dailyKcalTarget: Double = 1600,
        dailyProteinTargetG: Double = 100,
        dailyCarbsTargetG: Double = 160,
        dailyFatTargetG: Double = 55,
        fastingMode: FastingMode = .none,
        eatingWindowStartMinute: Int = 720,
        eatingWindowEndMinute: Int = 1200,
        fastingRemindersEnabled: Bool = false,
        expiryRemindersEnabled: Bool = true,
        defaultLaunchTab: LaunchTabOption = .fridge,
        expiryLeadDays: [Int] = [3, 1, 0],
        reminderHour: Int = 9,
        reminderMinute: Int = 0,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.profileKey = profileKey
        self.defaultServings = max(1, min(6, defaultServings))
        self.defaultGoalRaw = defaultGoal.rawValue
        self.dailyKcalTarget = max(800, dailyKcalTarget)
        self.dailyProteinTargetG = max(20, dailyProteinTargetG)
        self.dailyCarbsTargetG = max(20, dailyCarbsTargetG)
        self.dailyFatTargetG = max(15, dailyFatTargetG)
        self.fastingModeRaw = fastingMode.rawValue
        self.eatingWindowStartMinute = eatingWindowStartMinute
        self.eatingWindowEndMinute = eatingWindowEndMinute
        self.fastingRemindersEnabled = fastingRemindersEnabled
        self.expiryRemindersEnabled = expiryRemindersEnabled
        self.defaultLaunchTabRaw = defaultLaunchTab.rawValue
        self.expiryLeadDaysJSON = JSONStringCodec.encode(expiryLeadDays)
        self.reminderHour = reminderHour
        self.reminderMinute = reminderMinute
        self.updatedAt = updatedAt
    }

    var defaultGoal: DietGoal {
        get { DietGoal(rawValue: defaultGoalRaw) ?? .balanced }
        set { defaultGoalRaw = newValue.rawValue }
    }

    var fastingMode: FastingMode {
        get { FastingMode(rawValue: fastingModeRaw) ?? .none }
        set {
            fastingModeRaw = newValue.rawValue
            if let duration = newValue.eatingWindowMinutes {
                eatingWindowEndMinute = (eatingWindowStartMinute + duration) % 1440
            }
        }
    }

    var defaultLaunchTab: LaunchTabOption {
        get { LaunchTabOption(rawValue: defaultLaunchTabRaw) ?? .fridge }
        set { defaultLaunchTabRaw = newValue.rawValue }
    }

    var expiryLeadDays: [Int] {
        get { JSONStringCodec.decode([Int].self, from: expiryLeadDaysJSON, fallback: [3, 1, 0]) }
        set { expiryLeadDaysJSON = JSONStringCodec.encode(Array(Set(newValue)).sorted(by: >)) }
    }

    var dailyTargetNutrition: NutritionSnapshot {
        NutritionSnapshot(
            kcal: dailyKcalTarget,
            proteinG: dailyProteinTargetG,
            carbsG: dailyCarbsTargetG,
            fatG: dailyFatTargetG
        )
    }
}
