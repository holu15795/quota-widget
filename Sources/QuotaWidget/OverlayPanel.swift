import AppKit
import Combine
import QuotaCore
import SwiftUI

/// Khung trong suốt nằm trên mọi cửa sổ. Chuột bấm xuyên qua, trừ khi giữ ⌥ trên widget để kéo.
@MainActor final class OverlayPanel: NSPanel {
    private let settings: Settings
    private let drag = DragState()
    private let hosting: NSHostingView<QuotaView>
    private var dragOffset: CGPoint?
    private var hoverTimer: Timer?
    private var targetAlpha: CGFloat = 1
    private var watchers: Set<AnyCancellable> = []

    init(refresher: Refresher, settings: Settings) {
        self.settings = settings
        hosting = NSHostingView(rootView: QuotaView(refresher: refresher, settings: settings, drag: drag))
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        contentView = hosting
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false

        // Nội dung đổi thì tính lại kích thước sau khi SwiftUI vẽ xong.
        refresher.objectWillChange.merge(with: settings.objectWillChange)
            .receive(on: RunLoop.main).sink { [weak self] in self?.place() }.store(in: &watchers)
        settings.$visible.receive(on: RunLoop.main).sink { [weak self] in self?.show($0) }.store(in: &watchers)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.place() }.store(in: &watchers)

        // Theo dõi di chuyển chuột không cần quyền Trợ năng.
        NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved]) { _ in
            MainActor.assumeIsolated { self.pointerMoved() }
        }
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private func show(_ visible: Bool) {
        if visible {
            place()
            orderFrontRegardless()
        } else {
            orderOut(nil)
        }
    }

    private func place() {
        guard dragOffset == nil, let primary = NSScreen.screens.first else { return }
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let origin = placement(
            savedTopLeft: settings.topLeft, size: size,
            screens: NSScreen.screens.map(\.visibleFrame), primary: primary.visibleFrame)
        setFrame(CGRect(origin: origin, size: size), display: true)
    }

    // MARK: Kéo bằng ⌥

    /// Chỉ khi chuột ở trên widget mới cần xem phím ⌥, nên bình thường không tốn gì.
    private func pointerMoved() {
        guard isVisible, hoverTimer == nil, frame.contains(NSEvent.mouseLocation) else { return }
        updateDragReady()
        let timer = Timer(timeInterval: 0.1, repeats: true) { _ in
            MainActor.assumeIsolated { self.updateDragReady() }
        }
        timer.tolerance = 0.05
        RunLoop.main.add(timer, forMode: .common)
        hoverTimer = timer
    }

    private func updateDragReady() {
        if dragOffset != nil {
            // Khóa màn hình giữa lúc kéo thì không có sự kiện nhả chuột; tự kết thúc để không chặn chuột mãi.
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            endDrag()
        }
        let hovering = isVisible && frame.contains(NSEvent.mouseLocation)
        let ready = hovering && NSEvent.modifierFlags.contains(.option)
        if drag.ready != ready { drag.ready = ready }
        // Chuột đi vào thì mờ hẳn để đọc phần bên dưới; giữ ⌥ để kéo thì hiện rõ lại.
        fade(to: hovering && !ready ? 0.12 : 1)
        ignoresMouseEvents = !ready
        if !hovering {
            hoverTimer?.invalidate()
            hoverTimer = nil
        }
    }

    private func fade(to alpha: CGFloat) {
        guard targetAlpha != alpha else { return }
        targetAlpha = alpha
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            animator().alphaValue = alpha
        }
    }

    private func endDrag() {
        dragOffset = nil
        settings.topLeft = CGPoint(x: frame.minX, y: frame.maxY)
        place()
    }

    override func sendEvent(_ event: NSEvent) {
        let mouse = NSEvent.mouseLocation
        switch event.type {
        case .leftMouseDown where drag.ready:
            dragOffset = CGPoint(x: mouse.x - frame.minX, y: mouse.y - frame.minY)
        case .leftMouseDragged:
            guard let offset = dragOffset else { return }
            setFrameOrigin(CGPoint(x: mouse.x - offset.x, y: mouse.y - offset.y))
        case .leftMouseUp:
            guard dragOffset != nil else { return }
            endDrag()
            updateDragReady()
        default:
            super.sendEvent(event)
        }
    }
}
