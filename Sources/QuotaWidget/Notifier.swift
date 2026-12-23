import AppKit
import QuotaCore
import UserNotifications

/// Sends macOS notifications when a limit turns red and when it recovers.
@MainActor final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    private let settings: Settings
    private var tracker: AlertTracker
    private var center: UNUserNotificationCenter { .current() }

    init(settings: Settings) {
        self.settings = settings
        tracker = UserDefaults.standard.data(forKey: "alerts").flatMap { try? JSONDecoder().decode(AlertTracker.self, from: $0) } ?? AlertTracker()
        super.init()
        center.delegate = self
    }

    /// Asks for permission the first time the app opens, and never again after that.
    func start() async {
        guard settings.alerts, await Self.permission() == .notDetermined else { return }
        await turnOn()
    }

    /// Asks for permission if needed and sends a confirmation, so it is clear right away that it works.
    /// Returns false if macOS is blocking notifications.
    @discardableResult func turnOn() async -> Bool {
        settings.alerts = true
        guard await Self.askPermission() else { return false }
        post(
            title: settings.language.text(vi: "Đã bật báo quota", en: "Quota alerts are on"),
            body: settings.language.text(
                vi: "Bạn sẽ được báo khi một agent dùng tới 90% và khi quota đã hồi.",
                en: "You'll be told when an agent reaches 90% and when its quota is back."))
        return true
    }

    var blocked: Bool {
        get async { await Self.permission() == .denied }
    }

    // With the macOS 15 SDK, Swift 6.1 does not let notification objects cross the main actor,
    // so these two run entirely outside it and return only simple values.
    private nonisolated static func permission() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private nonisolated static func askPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true
    }

    /// Keeps track even while alerts are off, so turning them on does not report old news.
    func check(_ id: ProviderID, _ windows: [QuotaWindow]) {
        let alerts = tracker.update(id, windows)
        guard !alerts.isEmpty else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(tracker), forKey: "alerts")
        guard settings.alerts else { return }
        for alert in alerts {
            let text = alertText(alert, name: id.title, language: settings.language, now: Date())
            post(title: text.title, body: text.body)
        }
    }

    private func post(title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    /// Shows notifications even when this app is in front, for example while its menu is open.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
