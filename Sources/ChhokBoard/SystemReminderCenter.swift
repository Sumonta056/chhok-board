import AppKit
import ChhokBoardKit
import UserNotifications

final class SystemReminderCenter: NSObject, ReminderCenter, UNUserNotificationCenterDelegate {
    var open: (String) -> Void = { _ in }

    private let center = UNUserNotificationCenter.current()

    override init() {
        super.init()
        center.delegate = self
    }

    static func openSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        let link = "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(id)"
        if let url = URL(string: link) { NSWorkspace.shared.open(url) }
    }

    func pending() async -> [String: Reminder?] {
        let requests = await center.pendingNotificationRequests()
        return Dictionary(requests.map { ($0.identifier, Self.reminder(of: $0)) }) { first, _ in first }
    }

    func change(removing ids: [String], adding reminders: [Reminder]) async {
        center.removePendingNotificationRequests(withIdentifiers: ids)
        for request in reminders.map({ Self.request(for: $0) }) {
            guard let trigger = request.trigger as? UNCalendarNotificationTrigger, trigger.nextTriggerDate() != nil else { continue }
            try? await center.add(request)
        }
        await waitForRemoval(of: ids)
    }

    private func waitForRemoval(of ids: [String]) async {
        guard !ids.isEmpty else { return }
        for _ in 0..<20 {
            let requests = await center.pendingNotificationRequests()
            if Set(requests.map(\.identifier)).isDisjoint(with: ids) { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    func askForPermission() async {
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
    }

    func permission() async -> ReminderPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notAsked
        case .denied: .off
        default: .on
        }
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler finish: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        finish([.banner, .list, .sound])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler finish: @escaping () -> Void
    ) {
        let id = response.notification.request.identifier
        Task { @MainActor in open(id) }
        finish()
    }

    static func request(for reminder: Reminder, in timeZone: TimeZone = .current) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.project
        content.sound = .default
        content.userInfo = ["date": reminder.date]
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
        parts.calendar = calendar
        parts.timeZone = timeZone
        return UNNotificationRequest(
            identifier: reminder.id, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        )
    }

    static func reminder(of request: UNNotificationRequest) -> Reminder? {
        guard let key = Reminder.key(of: request.identifier), let date = request.content.userInfo["date"] as? Date else { return nil }
        return Reminder(key: key, title: request.content.title, project: request.content.body, date: date)
    }
}
