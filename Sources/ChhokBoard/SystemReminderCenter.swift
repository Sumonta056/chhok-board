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

    func replaceAll(with reminders: [Reminder]) async {
        let requests = await center.pendingNotificationRequests()
        let pending = Dictionary(requests.map { ($0.identifier, Self.reminder(of: $0)) }) { first, _ in first }
        let changes = ReminderPlan.changes(from: pending, to: reminders, now: .now)
        center.removePendingNotificationRequests(withIdentifiers: changes.removed)
        for reminder in changes.added { try? await center.add(Self.request(for: reminder)) }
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
        Task { @MainActor in
            open(id)
            NSApp.activate()
            let window = NSApp.windows.first { $0.identifier?.rawValue == "main" }
            window?.deminiaturize(nil)
            window?.makeKeyAndOrderFront(nil)
        }
        finish()
    }

    private static func request(for reminder: Reminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.project
        content.sound = .default
        content.userInfo = ["date": reminder.date]
        let calendar = Calendar(identifier: .gregorian)
        var parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.date)
        parts.calendar = calendar
        return UNNotificationRequest(
            identifier: reminder.id, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
        )
    }

    private static func reminder(of request: UNNotificationRequest) -> Reminder? {
        guard let key = Reminder.key(of: request.identifier), let date = request.content.userInfo["date"] as? Date else { return nil }
        return Reminder(key: key, title: request.content.title, project: request.content.body, date: date)
    }
}
