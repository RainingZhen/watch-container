import Foundation
import UserNotifications

/// 计时结束时仍停留在 App 内也要收到系统提示。
final class WatchNotificationPresenter: NSObject, UNUserNotificationCenterDelegate {
    static let shared = WatchNotificationPresenter()

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}

@MainActor
enum RailReminders {
    struct Pending {
        let date: Date
        let alertsAllowed: Bool
    }

    enum Failure: LocalizedError {
        case disabled, expired, notConfirmed

        var errorDescription: String? {
            switch self {
            case .disabled: return "请先在通知设置中允许 Assistant 发送提醒。"
            case .expired: return "提醒时间已过或开售时间有变化，请重新设置。"
            case .notConfirmed: return "未能确认系统提醒状态，请重新查看。"
            }
        }
    }

    private static let prefix = "assistant.rail."
    private static var validIDs: Set<String>?

    private static func identifier(_ page: PageConfig) -> String? {
        guard let target = page.parsedTargetDate else { return nil }
        return "\(prefix)\(page.id).\(target.timeIntervalSince1970)"
    }

    /// 更换日期或删页后只取消失效的抢票通知，保留其他页面和做饭计时。
    static func reconcile(pages: [PageConfig]) async {
        guard !Task.isCancelled else { return }
        let ids = Set(pages.filter { $0.type == "countdown" }.compactMap { identifier($0) })
        validIDs = ids
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        guard !Task.isCancelled, validIDs == ids else { return }
        let stale = pending.map(\.identifier).filter { $0.hasPrefix(prefix) && !ids.contains($0) }
        if !stale.isEmpty { center.removePendingNotificationRequests(withIdentifiers: stale) }
    }

    private static func allowed() async -> Bool {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        return settings.authorizationStatus == .authorized && settings.alertSetting != .disabled
    }

    static func pending(for page: PageConfig) async -> Pending? {
        guard let id = identifier(page) else { return nil }
        let requests = await UNUserNotificationCenter.current().pendingNotificationRequests()
        guard let trigger = requests.first(where: { $0.identifier == id })?.trigger as? UNCalendarNotificationTrigger,
              let date = trigger.nextTriggerDate() else { return nil }
        return Pending(date: date, alertsAllowed: await allowed())
    }

    static func schedule(_ page: PageConfig, at date: Date) async throws -> Pending {
        guard let id = identifier(page), let target = page.parsedTargetDate else { throw Failure.expired }
        let center = UNUserNotificationCenter.current()
        guard try await center.requestAuthorization(options: [.alert, .sound]),
              await allowed() else { throw Failure.disabled }
        guard validIDs?.contains(id) != false, date > .now, date <= target else { throw Failure.expired }

        let content = UNMutableNotificationContent()
        content.title = page.title
        content.body = date < target ? "还有 5 分钟开售，请准备购票。" : "已到开售时间，请及时购票。"
        content.sound = .default
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = .gmt
        let components = utc.dateComponents(
            [.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: date)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        guard trigger.nextTriggerDate() != nil else { throw Failure.expired }
        // 同页同一次开售只占一个请求，重复安排会替换旧请求。
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        let scheduled = await pending(for: page)
        guard validIDs?.contains(id) != false else {
            center.removePendingNotificationRequests(withIdentifiers: [id])
            throw Failure.expired
        }
        guard let scheduled,
              abs(scheduled.date.timeIntervalSince(date)) < 1 else { throw Failure.notConfirmed }
        guard scheduled.alertsAllowed else { throw Failure.disabled }
        return scheduled
    }

    static func cancel(_ page: PageConfig) async throws {
        guard let id = identifier(page) else { throw Failure.expired }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [id])
        guard await pending(for: page) == nil else { throw Failure.notConfirmed }
    }
}
