import AppKit
import QuotaCore
import UserNotifications

/// Gửi thông báo macOS khi quota chạm mức đỏ và khi đã hồi.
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

    /// Lần đầu mở app thì xin quyền; những lần sau không hỏi lại.
    func start() async {
        guard settings.alerts, await Self.permission() == .notDetermined else { return }
        await turnOn()
    }

    /// Xin quyền nếu cần và gửi một thông báo xác nhận, để người dùng thấy ngay là nó hoạt động.
    /// Trả về false nếu macOS đang chặn.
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

    // Swift 6.1 với SDK macOS 15 không cho chuyển các đối tượng thông báo qua lại main actor,
    // nên hai hàm này chạy hẳn bên ngoài và chỉ trả về giá trị đơn giản.
    private nonisolated static func permission() async -> UNAuthorizationStatus {
        await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
    }

    private nonisolated static func askPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) == true
    }

    /// Luôn ghi nhớ trạng thái, kể cả khi đang tắt, để lúc bật lại không báo dồn chuyện cũ.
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

    /// Vẫn hiện thông báo khi chính app này đang ở phía trước, ví dụ lúc đang mở menu.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
