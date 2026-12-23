import AppKit

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = Settings()
    private var refresher: Refresher?
    private var panel: OverlayPanel?
    private var menu: StatusMenu?
    private var notifier: Notifier?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let refresher = Refresher(settings: settings)
        self.refresher = refresher
        panel = OverlayPanel(refresher: refresher, settings: settings)
        let notifier = Notifier(settings: settings)
        self.notifier = notifier
        menu = StatusMenu(settings: settings, refresher: refresher, notifier: notifier)
        refresher.onSuccess = { notifier.check($0, $1) }
        refresher.start()
        Task { await notifier.start() }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
