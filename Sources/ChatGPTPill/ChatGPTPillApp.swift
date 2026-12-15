import AppKit
import SwiftUI

@main
enum ChatGPTPillMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: PillPanel!
    private let model = PillModel()
    private var keyMonitor: Any?
    private var outsideClickMonitors: [Any] = []
    private var passThroughTimer: Timer?
    private var dragStart: (cursor: CGPoint, pill: CGPoint)?
    private var preferredAnchor = CGPoint.zero
    private let positionDefaultsKey = "ChatGPTPillTopLeft"

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        FontLoader.registerBundledFonts()
        Task { await OrbClip.shared.prepare() }
        DispatchQueue.global(qos: .userInitiated).async { _ = MetalEngine.shared }
        panel = PillPanel(
            contentRect: NSRect(origin: .zero, size: PillMetrics.canvasSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false
        )
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = false
        panel.acceptsMouseMovedEvents = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.worksWhenModal = true
        panel.contentView = PillHostingView(rootView: PillView(model: model))

        model.onModeChange = { [weak self] in
            guard let self else { return }
            if self.model.mode.hasField || self.model.mode.isOverlay {
                self.panel.makeKeyAndOrderFront(nil)
            }
            self.updatePassThrough()
        }
        model.drag = { [weak self] finished in self?.drag(finished: finished) }
        restorePosition()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            if event.keyCode == 53 && self.model.mode != .collapsed {
                self.model.dismiss()
                return nil
            }
            if self.model.mode == .controls && [125, 126].contains(event.keyCode) {
                self.model.choose(Reasoning.at(self.model.reasoning.index + (event.keyCode == 125 ? 1 : -1)))
                return nil
            }
            return event
        }
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] _ in
            self?.closeResponseIfOutside(at: NSEvent.mouseLocation)
        }) {
            outsideClickMonitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            if let window = event.window {
                self?.closeResponseIfOutside(at: window.convertPoint(toScreen: event.locationInWindow))
            }
            return event
        }) {
            outsideClickMonitors.append(local)
        }
        // A borderless panel must explicitly let events in the transparent area
        // reach other apps. Never change that decision in the middle of a drag.
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updatePassThrough() }
        }
        RunLoop.main.add(timer, forMode: .common)
        passThroughTimer = timer
        updatePassThrough()
        panel.orderFrontRegardless()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        guard panel != nil else { return }
        restorePosition()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        outsideClickMonitors.forEach(NSEvent.removeMonitor)
        passThroughTimer?.invalidate()
    }

    private func restorePosition() {
        if let saved = UserDefaults.standard.dictionary(forKey: positionDefaultsKey),
           let x = saved["x"] as? Double, let y = saved["top"] as? Double,
           let screen = NSScreen.screens.first(where: { $0.frame.insetBy(dx: -1, dy: -1).contains(CGPoint(x: x, y: y)) }) {
            place(at: CGPoint(x: x, y: y), on: screen)
        } else if let screen = NSScreen.main {
            let frame = screen.visibleFrame
            place(at: CGPoint(x: frame.midX - PillMetrics.collapsedWidth / 2, y: frame.maxY - 64), on: screen)
        }
    }

    private func place(at desired: CGPoint, on screen: NSScreen) {
        let frame = screen.visibleFrame
        let size = PillMetrics.canvasSize
        let x = min(max(frame.minX, desired.x), frame.maxX - PillMetrics.collapsedWidth)
        let top = min(max(frame.minY + PillMetrics.height, desired.y), frame.maxY)
        preferredAnchor = CGPoint(x: x, y: top)
        let origin = CGPoint(x: min(x, frame.maxX - size.width), y: max(top - size.height, frame.minY))
        panel.setFrameOrigin(origin)
        let anchor = CGPoint(x: x - origin.x, y: origin.y + size.height - top)
        if model.anchor != anchor { model.anchor = anchor }
    }

    private func drag(finished: Bool) {
        if finished {
            guard dragStart != nil else { return }
            dragStart = nil
            UserDefaults.standard.set(["x": preferredAnchor.x, "top": preferredAnchor.y], forKey: positionDefaultsKey)
            return
        }
        let cursor = NSEvent.mouseLocation
        if dragStart == nil {
            dragStart = (cursor, CGPoint(x: panel.frame.minX + model.offset.x, y: panel.frame.maxY - model.offset.y))
        }
        guard let start = dragStart, let screen = NSScreen.screens.first(where: { $0.frame.contains(cursor) }) else { return }
        place(at: CGPoint(x: start.pill.x + cursor.x - start.cursor.x,
                          y: start.pill.y + cursor.y - start.cursor.y), on: screen)
    }

    private func localPoint(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x - model.offset.x, y: panel.frame.height - point.y - model.offset.y)
    }

    private func closeResponseIfOutside(at point: CGPoint) {
        guard model.mode == .response else { return }
        let local = localPoint(panel.convertPoint(fromScreen: point))
        if !PillMetrics.contains(local, in: .response, responseHeight: model.responseHeight) {
            model.closeResponse()
        }
    }

    private func updatePassThrough() {
        guard NSEvent.pressedMouseButtons == 0 else { return }
        let point = panel.convertPoint(fromScreen: NSEvent.mouseLocation)
        let local = localPoint(point)
        let ignore = !PillMetrics.contains(local, in: model.mode, responseHeight: model.responseHeight)
        let overPill = local.y < PillMetrics.height || model.mode == .controls || model.mode == .avatarStudio
        let pointer = !ignore && overPill ? point : nil
        if pointer != model.avatarPointer.value { model.avatarPointer.send(pointer) }
        if panel.ignoresMouseEvents != ignore { panel.ignoresMouseEvents = ignore }
    }
}
