import AppKit
import UserNotifications

/// Posts and schedules notifications. Task reminders are handed to macOS in advance,
/// so they arrive even when LeafPlan is not running.
@MainActor
final class Notifier: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    @Published private(set) var denied = false

    private let center = UNUserNotificationCenter.current()
    private var generation = 0
    private nonisolated static let startCategory = "task.start"
    private nonisolated static let lockAction = "lock"

    func setUp() {
        center.delegate = self
        let lock = UNNotificationAction(identifier: Self.lockAction, title: "Lock", options: [.foreground])
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.startCategory, actions: [lock], intentIdentifiers: []),
        ])
        refresh()
    }

    func refresh() {
        Task { denied = await center.notificationSettings().authorizationStatus == .denied }
    }

    /// Asks the first time something needs a notification, not at launch.
    func requestAccess() {
        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            refresh()
            schedule(Planner.shared.upcoming())
        }
    }

    func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(LP.appBundleID)")!)
    }

    func post(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func schedule(_ upcoming: [Occurrence]) {
        generation += 1
        let current = generation
        var requests: [(Date, UNNotificationRequest)] = []
        func add(_ id: String, _ o: Occurrence, at date: Date, body: String, category: String = "") {
            guard date > Date() else { return }
            let content = UNMutableNotificationContent()
            content.title = o.task.title
            content.body = body
            content.sound = .default
            content.categoryIdentifier = category
            content.userInfo = ["occurrence": o.id]
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
            requests.append((date, UNNotificationRequest(identifier: id + o.id, content: content,
                                                         trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))))
        }
        for o in upcoming {
            if let notice = o.task.remind, notice > 0 {
                add("soon|", o, at: o.start.addingTimeInterval(Double(-notice * 60)), body: "Starts at \(Fmt.time(o.start))")
            }
            add("start|", o, at: o.start, body: "Starting now. Lock apps and websites?", category: Self.startCategory)
        }
        // macOS keeps at most 64 pending notifications per app.
        let next = requests.sorted { $0.0 < $1.0 }.prefix(60).map(\.1)
        center.removeAllPendingNotificationRequests()
        Task {
            for request in next where current == generation { try? await center.add(request) }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async
        -> UNNotificationPresentationOptions { [.banner, .sound] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let content = response.notification.request.content
        let isStart = content.categoryIdentifier == Self.startCategory
        let lock = response.actionIdentifier == Self.lockAction
        guard let id = content.userInfo["occurrence"] as? String else { return }
        await MainActor.run {
            guard let o = Planner.shared.occurrence(id: id), isStart, o.end > Date() else {
                Navigator.shared.show(.plan)
                return
            }
            if lock && AppModel.shared.canLock {
                Panels.shared.closePrompt()
                AppModel.shared.startLock(seconds: o.end.timeIntervalSinceNow)
                Navigator.shared.show(.block)
            } else {
                Panels.shared.askToLock(for: o)
            }
        }
    }
}
