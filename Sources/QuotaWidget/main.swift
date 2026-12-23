import AppKit
import QuotaCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settings = Settings()
    private var refresher: Refresher?
    private var panel: OverlayPanel?
    private var menu: StatusMenu?
    private var notifier: Notifier?
    private var quitSignal: (any DispatchSourceSignal)?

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

        // `pkill` hoặc tắt máy cũng phải thoát đàng hoàng. Dùng hàm rỗng thay vì SIG_IGN để công cụ con không thừa hưởng.
        signal(SIGTERM) { _ in }
        let quitSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        quitSignal.setEventHandler { NSApp.terminate(nil) }
        quitSignal.resume()
        self.quitSignal = quitSignal
    }

    func applicationWillTerminate(_ notification: Notification) {
        ToolRegistry.shared.stopAll()
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
