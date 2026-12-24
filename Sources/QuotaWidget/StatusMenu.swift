import AppKit
import QuotaCore
import ServiceManagement

/// The menu bar icon and all of the widget's settings.
@MainActor final class StatusMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let settings: Settings
    private let refresher: Refresher
    private let notifier: Notifier

    private func text(vi: String, en: String) -> String { settings.language.text(vi: vi, en: en) }

    init(settings: Settings, refresher: Refresher, notifier: Notifier) {
        self.settings = settings
        self.refresher = refresher
        self.notifier = notifier
        super.init()
        item.button?.image = NSImage(systemSymbolName: "gauge.with.dots.needle.33percent", accessibilityDescription: "Quota AI")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
    }

    /// Rebuilt every time it opens, so the checkmarks always match the real state.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        add(menu, settings.visible ? text(vi: "Ẩn widget", en: "Hide widget") : text(vi: "Hiện widget", en: "Show widget"), #selector(toggleVisible))
        add(menu, text(vi: "Làm mới ngay", en: "Refresh now"), #selector(refresh))
        let hint = NSMenuItem(title: text(vi: "Giữ ⌥ trên widget rồi kéo để di chuyển", en: "Hold ⌥ over the widget and drag to move it"), action: nil, keyEquivalent: "")
        hint.isEnabled = false
        menu.addItem(hint)
        menu.addItem(.separator())
        for id in ProviderID.allCases {
            let entry = add(menu, id.title, #selector(toggleProvider))
            entry.representedObject = id.rawValue
            entry.state = settings.enabled.contains(id) ? .on : .off
        }
        menu.addItem(.separator())
        add(menu, text(vi: "Thông tin máy (CPU, GPU, RAM, ổ đĩa)", en: "This Mac (CPU, GPU, RAM, disk)"), #selector(toggleSystem)).state = settings.showSystem ? .on : .off
        menu.addItem(.separator())
        menu.addItem(opacityItem())
        add(menu, text(vi: "Báo khi sắp hết quota", en: "Alert when quota runs low"), #selector(toggleAlerts)).state = settings.alerts ? .on : .off
        add(menu, text(vi: "Mở khi bật máy", en: "Open at login"), #selector(toggleLaunchAtLogin)).state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(languageItem())
        menu.addItem(.separator())
        add(menu, text(vi: "Thoát", en: "Quit"), #selector(quit))
    }

    @discardableResult private func add(_ menu: NSMenu, _ title: String, _ action: Selector) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        menu.addItem(entry)
        return entry
    }

    private func opacityItem() -> NSMenuItem {
        let label = NSTextField(labelWithString: text(vi: "Độ đậm nền", en: "Background"))
        label.font = .menuFont(ofSize: 0)
        let slider = NSSlider(value: settings.opacity, minValue: 0, maxValue: 0.8, target: self, action: #selector(opacityChanged))
        slider.setAccessibilityLabel(label.stringValue)
        let row = NSStackView(views: [label, slider])
        row.edgeInsets = NSEdgeInsets(top: 4, left: 14, bottom: 4, right: 14)
        row.frame = CGRect(x: 0, y: 0, width: 260, height: 28)
        let entry = NSMenuItem()
        entry.view = row
        return entry
    }

    private func languageItem() -> NSMenuItem {
        let choices = NSMenu()
        for (language, title) in [(Language.en, "English"), (.vi, "Tiếng Việt")] {
            let entry = add(choices, title, #selector(chooseLanguage))
            entry.representedObject = language.rawValue
            entry.state = settings.language == language ? .on : .off
        }
        let entry = NSMenuItem(title: text(vi: "Ngôn ngữ (Language)", en: "Language"), action: nil, keyEquivalent: "")
        entry.submenu = choices
        return entry
    }

    @objc private func chooseLanguage(_ sender: NSMenuItem) {
        guard let language = (sender.representedObject as? String).flatMap(Language.init) else { return }
        settings.language = language
    }

    @objc private func toggleVisible() { settings.visible.toggle() }
    @objc private func toggleSystem() { settings.showSystem.toggle() }
    @objc private func refresh() { refresher.refreshNow() }
    @objc private func opacityChanged(_ sender: NSSlider) { settings.opacity = sender.doubleValue }
    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func toggleProvider(_ sender: NSMenuItem) {
        guard let id = (sender.representedObject as? String).flatMap(ProviderID.init) else { return }
        if settings.enabled.remove(id) == nil {
            settings.enabled.insert(id)
            refresher.refreshNow()
        }
    }

    /// If macOS is blocking notifications, say where to allow them instead of showing a checkmark that does nothing.
    @objc private func toggleAlerts() {
        Task {
            if settings.alerts, await !notifier.blocked {
                settings.alerts = false
            } else if await !notifier.turnOn() {
                warn(
                    text(vi: "macOS đang chặn thông báo của Quota Widget", en: "macOS is blocking Quota Widget notifications"),
                    text(vi: "Mở Cài đặt hệ thống > Thông báo > Quota Widget rồi bật Cho phép thông báo.",
                        en: "Open System Settings > Notifications > Quota Widget and turn on Allow notifications."))
            }
        }
    }

    private func warn(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate()
        alert.runModal()
    }

    @objc private func toggleLaunchAtLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            warn(text(vi: "Không đổi được \"Mở khi bật máy\"", en: "Couldn't change \"Open at login\""), error.localizedDescription)
        }
    }
}
