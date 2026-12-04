import Foundation
import UserNotifications

actor NotificationService {
    static let shared = NotificationService()

    private let expiryPrefix = "freshgrid.expiry."
    private let consumablePrefix = "freshgrid.consumable."
    private let fastingOpenId = "freshgrid.fasting.open"
    private let fastingCloseId = "freshgrid.fasting.close"

    func requestAuthorization() async -> Bool {
        let center = UNUserNotificationCenter.current()
        do {
            return try await center.requestAuthorization(options: [.alert, .sound, .badge])
        } catch {
            return false
        }
    }

    func rescheduleExpiryReminders(
        items: [InventoryItemSnapshot],
        leadDays: [Int],
        hour: Int,
        minute: Int,
        enabled: Bool
    ) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let oldIds = pending.map(\.identifier).filter { $0.hasPrefix(expiryPrefix) }
        if !oldIds.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: oldIds)
        }

        guard enabled else { return }

        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return
        }

        let calendar = Calendar.current
        let now = Date()
        var scheduledCount = 0
        // Reserve budget under iOS 64 pending local notifications limit
        let maxExpiryNotifications = 48

        let sortedItems = items
            .filter { $0.expiryAt != nil }
            .sorted { ($0.expiryAt ?? .distantFuture) < ($1.expiryAt ?? .distantFuture) }

        for item in sortedItems {
            guard let expiryDate = item.expiryAt else { continue }
            for lead in leadDays.sorted() {
                guard scheduledCount < maxExpiryNotifications else { return }
                guard let fireDay = calendar.date(byAdding: .day, value: -lead, to: calendar.startOfDay(for: expiryDate)) else {
                    continue
                }
                var comps = calendar.dateComponents([.year, .month, .day], from: fireDay)
                comps.hour = hour
                comps.minute = minute
                guard let fireDate = calendar.date(from: comps), fireDate > now else { continue }

                let content = UNMutableNotificationContent()
                if lead == 0 {
                    content.title = "食材今日到期"
                    content.body = "\(item.zoneName) 中的「\(item.name)」今天到期，建议优先烹饪。"
                } else {
                    content.title = "食材临期提醒"
                    content.body = "\(item.zoneName) 中的「\(item.name)」还有 \(lead) 天到期。"
                }
                content.sound = .default

                let id = "\(expiryPrefix)\(item.id.uuidString).\(lead)"
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                let request = UNNotificationRequest(identifier: id, content: content, trigger: trigger)
                try? await center.add(request)
                scheduledCount += 1
            }
        }
    }

    func rescheduleFastingReminders(
        mode: FastingMode,
        startMinute: Int,
        endMinute: Int,
        enabled: Bool
    ) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [fastingOpenId, fastingCloseId])

        guard enabled, mode != .none else { return }

        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return
        }

        let normStart = ((startMinute % 1440) + 1440) % 1440
        let normEnd = ((endMinute % 1440) + 1440) % 1440

        var startComps = DateComponents()
        startComps.hour = normStart / 60
        startComps.minute = normStart % 60
        let openContent = UNMutableNotificationContent()
        openContent.title = "进食窗口已开启"
        openContent.body = "\(mode.title) 窗口开始，可按今日餐次预算安排饮食。"
        openContent.sound = .default
        try? await center.add(
            UNNotificationRequest(
                identifier: fastingOpenId,
                content: openContent,
                trigger: UNCalendarNotificationTrigger(dateMatching: startComps, repeats: true)
            )
        )

        var endComps = DateComponents()
        endComps.hour = normEnd / 60
        endComps.minute = normEnd % 60
        let closeContent = UNMutableNotificationContent()
        closeContent.title = "进食窗口即将结束"
        closeContent.body = "已到达 \(DateKeyFormatter.minuteText(normEnd))，即将进入断食阶段。"
        closeContent.sound = .default
        try? await center.add(
            UNNotificationRequest(
                identifier: fastingCloseId,
                content: closeContent,
                trigger: UNCalendarNotificationTrigger(dateMatching: endComps, repeats: true)
            )
        )
    }

    func rescheduleConsumableReminders(
        items: [ConsumableCountdown],
        hour: Int,
        minute: Int,
        enabled: Bool
    ) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let oldIds = pending.map(\.identifier).filter { $0.hasPrefix(consumablePrefix) }
        if !oldIds.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: oldIds)
        }

        guard enabled else { return }

        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else {
            return
        }

        let calendar = Calendar.current
        let now = Date()
        var scheduledCount = 0
        // Keep within iOS 64 pending local notifications budget (48 expiry + 12 consumable + 2 fasting)
        let maxConsumableNotifications = 12

        let active = items
            .filter(\.reminderEnabled)
            .sorted { $0.dueDate(calendar: calendar) < $1.dueDate(calendar: calendar) }

        for item in active {
            let due = item.dueDate(calendar: calendar)
            let leads = item.remindLeadDays > 0 ? [item.remindLeadDays, 0] : [0]
            for lead in leads {
                guard scheduledCount < maxConsumableNotifications else { return }
                guard let fireDay = calendar.date(byAdding: .day, value: -lead, to: due) else { continue }
                var comps = calendar.dateComponents([.year, .month, .day], from: fireDay)
                comps.hour = hour
                comps.minute = minute
                guard let fireDate = calendar.date(from: comps), fireDate > now else { continue }

                let content = UNMutableNotificationContent()
                if lead == 0 {
                    content.title = "耗材今日需更换"
                    content.body = "「\(item.name)」已到达 \(item.cycleDays) 天更换周期。"
                } else {
                    content.title = "耗材更换提醒"
                    content.body = "「\(item.name)」还有 \(lead) 天到达更换周期。"
                }
                content.sound = .default

                let id = "\(consumablePrefix)\(item.id.uuidString).\(lead)"
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                scheduledCount += 1
            }
        }
    }
}
