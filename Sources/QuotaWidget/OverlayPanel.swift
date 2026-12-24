import AppKit
import Combine
import QuotaCore
import SwiftUI

/// A transparent panel above every window. Clicks pass through, except while ⌥ is held over the widget to drag it.
@MainActor final class OverlayPanel: NSPanel {
    private let settings: Settings
    private let drag = DragState()
    private let hosting: NSHostingView<QuotaView>
    private var dragOffset: CGPoint?
    private var hoverTimer: Timer?
    private var targetAlpha: CGFloat = 1
    private var watchers: Set<AnyCancellable> = []

    init(refresher: Refresher, settings: Settings, system: SystemMonitor) {
        self.settings = settings
        hosting = NSHostingView(rootView: QuotaView(refresher: refresher, settings: settings, drag: drag, system: system))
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

        // When the content changes, resize after SwiftUI has drawn it.
        refresher.objectWillChange.merge(with: settings.objectWillChange)
            .receive(on: RunLoop.main).sink { [weak self] in self?.place() }.store(in: &watchers)
        // Only a missing GPU changes the height; the numbers themselves do not.
        system.$stats.map { $0 != nil && $0?.gpu == nil }.removeDuplicates()
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.place() }.store(in: &watchers)
        settings.$visible.receive(on: RunLoop.main).sink { [weak self] in self?.show($0) }.store(in: &watchers)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main).sink { [weak self] _ in self?.place() }.store(in: &watchers)

        // Watching pointer movement does not need the Accessibility permission.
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

    // MARK: Dragging with ⌥

    /// ⌥ only matters while the pointer is over the widget, so this normally costs nothing.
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
            // Locking the screen mid-drag sends no mouse-up; end the drag here so the widget does not block clicks forever.
            guard NSEvent.pressedMouseButtons & 1 == 0 else { return }
            endDrag()
        }
        let hovering = isVisible && frame.contains(NSEvent.mouseLocation)
        let ready = hovering && NSEvent.modifierFlags.contains(.option)
        if drag.ready != ready { drag.ready = ready }
        // Fades out when the pointer enters, to show what is underneath; holding ⌥ to drag brings it back.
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
