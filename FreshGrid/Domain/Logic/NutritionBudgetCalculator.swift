import Foundation

struct FastingWindowStatus: Hashable, Sendable {
    var mode: FastingMode
    var isEatingWindow: Bool
    var minutesUntilTransition: Int
    var windowStartMinute: Int
    var windowEndMinute: Int
    var progressRatio: Double

    var statusTitle: String {
        if mode == .none {
            return "常规进食模式"
        }
        return isEatingWindow ? "当前处于进食窗口" : "当前处于断食窗口"
    }

    var countdownText: String {
        if mode == .none {
            return "未启用断食计时"
        }
        let hours = minutesUntilTransition / 60
        let mins = minutesUntilTransition % 60
        let target = isEatingWindow ? "封口" : "开食"
        if hours > 0 {
            return "距\(target)还有 \(hours) 小时 \(mins) 分"
        }
        return "距\(target)还有 \(mins) 分钟"
    }

    var windowRangeText: String {
        "\(DateKeyFormatter.minuteText(windowStartMinute)) - \(DateKeyFormatter.minuteText(windowEndMinute))"
    }
}

enum NutritionBudgetCalculator {
    struct SlotInput: Hashable, Sendable {
        var slot: MealSlot
        var isSkipped: Bool
        var isCompleted: Bool
        var loggedNutrition: NutritionSnapshot
    }

    /// Redistributes remaining daily nutrition across active (non-skipped, non-completed) slots.
    /// Uses default weights: breakfast 0.25, lunch 0.40, dinner 0.35; snack 0.10 when included and not skipped.
    static func allocateBudgets(
        dailyTarget: NutritionSnapshot,
        slots: [SlotInput]
    ) -> [MealSlotBudget] {
        let lookup = Dictionary(uniqueKeysWithValues: slots.map { ($0.slot, $0) })
        let orderedInputs = MealSlot.allCases.map { slot in
            lookup[slot] ?? SlotInput(slot: slot, isSkipped: slot == .snack, isCompleted: false, loggedNutrition: .zero)
        }

        let completedSum = orderedInputs
            .filter { $0.isCompleted && !$0.isSkipped }
            .reduce(NutritionSnapshot.zero) { $0 + $1.loggedNutrition }

        let remainingTarget = dailyTarget - completedSum

        let activeOpenSlots = orderedInputs.filter { !$0.isSkipped && !$0.isCompleted }
        let totalWeight = activeOpenSlots.reduce(0.0) { $0 + $1.slot.defaultWeight }

        return orderedInputs.map { input in
            if input.isSkipped {
                return MealSlotBudget(
                    slot: input.slot,
                    isSkipped: true,
                    isCompleted: false,
                    loggedNutrition: .zero,
                    allocatedBudget: .zero
                )
            }
            if input.isCompleted {
                return MealSlotBudget(
                    slot: input.slot,
                    isSkipped: false,
                    isCompleted: true,
                    loggedNutrition: input.loggedNutrition,
                    allocatedBudget: input.loggedNutrition
                )
            }
            guard totalWeight > 0 else {
                return MealSlotBudget(
                    slot: input.slot,
                    isSkipped: false,
                    isCompleted: false,
                    loggedNutrition: input.loggedNutrition,
                    allocatedBudget: .zero
                )
            }
            let ratio = input.slot.defaultWeight / totalWeight
            return MealSlotBudget(
                slot: input.slot,
                isSkipped: false,
                isCompleted: false,
                loggedNutrition: input.loggedNutrition,
                allocatedBudget: remainingTarget.scaled(by: ratio)
            )
        }
    }

    static func fastingStatus(
        mode: FastingMode,
        startMinute: Int,
        endMinute: Int,
        at date: Date = Date(),
        calendar: Calendar = .current
    ) -> FastingWindowStatus {
        let normStart = ((startMinute % 1440) + 1440) % 1440
        let normEnd = ((endMinute % 1440) + 1440) % 1440
        guard mode != .none else {
            return FastingWindowStatus(
                mode: .none,
                isEatingWindow: true,
                minutesUntilTransition: 0,
                windowStartMinute: normStart,
                windowEndMinute: normEnd,
                progressRatio: 0
            )
        }

        let comps = calendar.dateComponents([.hour, .minute], from: date)
        let nowMinute = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)

        let eatingDuration = normEnd > normStart
            ? (normEnd - normStart)
            : (1440 - normStart + normEnd)
        let clampedEating = max(60, min(1380, eatingDuration))
        let fastingDuration = 1440 - clampedEating

        let isInside: Bool
        if normEnd > normStart {
            isInside = nowMinute >= normStart && nowMinute < normEnd
        } else {
            isInside = nowMinute >= normStart || nowMinute < normEnd
        }

        if isInside {
            let elapsed = (nowMinute - normStart + 1440) % 1440
            let remaining = max(0, clampedEating - elapsed)
            let progress = Double(elapsed) / Double(clampedEating)
            return FastingWindowStatus(
                mode: mode,
                isEatingWindow: true,
                minutesUntilTransition: remaining,
                windowStartMinute: normStart,
                windowEndMinute: normEnd,
                progressRatio: min(1, max(0, progress))
            )
        } else {
            let elapsed = (nowMinute - normEnd + 1440) % 1440
            let remaining = max(0, fastingDuration - elapsed)
            let progress = Double(elapsed) / Double(max(1, fastingDuration))
            return FastingWindowStatus(
                mode: mode,
                isEatingWindow: false,
                minutesUntilTransition: remaining,
                windowStartMinute: normStart,
                windowEndMinute: normEnd,
                progressRatio: min(1, max(0, progress))
            )
        }
    }

    static func suggestedSkippedSlots(
        mode: FastingMode,
        startMinute: Int,
        endMinute: Int
    ) -> Set<MealSlot> {
        guard mode != .none else { return [] }
        let normStart = ((startMinute % 1440) + 1440) % 1440
        let normEnd = ((endMinute % 1440) + 1440) % 1440

        var skipped = Set<MealSlot>()
        for slot in MealSlot.allCases {
            let minute = slot.typicalMinuteOfDay
            let inWindow: Bool
            if normEnd > normStart {
                inWindow = minute >= normStart && minute <= normEnd
            } else {
                inWindow = minute >= normStart || minute <= normEnd
            }
            if !inWindow {
                skipped.insert(slot)
            }
        }
        return skipped
    }

    static func estimateDailyTarget(weightKg: Double, goal: DietGoal) -> NutritionSnapshot {
        let clampedWeight = max(35, min(180, weightKg))
        let multiplier: Double
        let proteinPerKg: Double
        let fatRatio: Double

        switch goal {
        case .fatLoss:
            multiplier = 24
            proteinPerKg = 1.6
            fatRatio = 0.25
        case .balanced:
            multiplier = 29
            proteinPerKg = 1.3
            fatRatio = 0.28
        case .indulgent:
            multiplier = 33
            proteinPerKg = 1.2
            fatRatio = 0.30
        }

        let kcal = (clampedWeight * multiplier / 50).rounded() * 50
        let protein = (clampedWeight * proteinPerKg).rounded()
        let fat = ((kcal * fatRatio) / 9.0).rounded()
        let carbs = max(50, ((kcal - protein * 4.0 - fat * 9.0) / 4.0).rounded())
        return NutritionSnapshot(kcal: kcal, proteinG: protein, carbsG: carbs, fatG: fat)
    }
}
