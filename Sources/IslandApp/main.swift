import AppKit
import SwiftUI

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

enum IslandPopover { case input, output, system, timer, media }

final class IslandPresentation: ObservableObject {
    @Published var activePopover: IslandPopover?
    @Published var expanded = false
    @Published var interactionOpen = false
    @Published var notchWidth: CGFloat = 0
    @Published var notchHeight: CGFloat = 0
    @Published var expandedWidth: CGFloat = 850
    @Published var expandedHeight: CGFloat = 270

    var hasNotch: Bool { notchWidth > 0 && notchHeight > 0 }
    var compactWidth: CGFloat { 250 }
    var compactHeight: CGFloat { 30 }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = IslandModel()
    let presentation = IslandPresentation()
    var panel: IslandPanel!
    var quitAlert: NSAlert?
    var quitKeyMonitor: Any?
    var closing = false
    var monitor: Timer?
    var activeScreen: NSScreen?
    var outsideSince: Date?
    private let activationDelay: TimeInterval = 3
    var activationSince: TimeInterval?
    var activationScreenFrame: NSRect?
    var lastTopAnchor: CGFloat = 0
    var eventMonitors: [Any] = []

    // The safe top inset can also exist for reasons other than a camera housing.
    // The gap between the two auxiliary areas identifies the actual housing.
    func notch(on screen: NSScreen) -> (center: CGFloat, width: CGFloat, height: CGFloat) {
        if screen.safeAreaInsets.top > 0,
           let left = screen.auxiliaryTopLeftArea,
           let right = screen.auxiliaryTopRightArea,
           right.minX > left.maxX {
            return ((left.maxX + right.minX) / 2, right.minX - left.maxX, screen.safeAreaInsets.top)
        }
        return (screen.frame.midX, 0, 0)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        let hosting = NSHostingView(rootView: IslandView(model: model, presentation: presentation,
            onQuit: { [weak self] in self?.confirmQuit() }))
        hosting.sizingOptions = []
        panel.contentView = hosting
        activeScreen = NSScreen.screens.first(where: { notch(on: $0).width > 0 }) ?? NSScreen.screens.first
        updateGeometry()
        panel.orderOut(nil)
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.checkHover() }
        RunLoop.main.add(timer, forMode: .common)
        monitor = timer
        let movement: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]
        if let global = NSEvent.addGlobalMonitorForEvents(matching: movement, handler: { [weak self] _ in
            self?.checkHover()
        }) { eventMonitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: movement, handler: { [weak self] event in
            self?.checkHover()
            return event
        }) { eventMonitors.append(local) }
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func confirmQuit() {
        guard quitAlert == nil else { return }
        NSApplication.shared.terminate(nil)
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // All normal quit requests, including Cmd+Q, share the same sheet.
        guard quitAlert == nil else { return .terminateLater }
        guard let panel, activeScreen != nil else { return .terminateCancel }

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Выйти из Mac Dynamic Island?"
        alert.informativeText = "Работа приложения и панели будет остановлена."
        let cancel = alert.addButton(withTitle: "Отмена")
        cancel.keyEquivalent = "\r"
        let quit = alert.addButton(withTitle: "Выйти")
        quit.keyEquivalent = ""
        quitAlert = alert
        presentation.interactionOpen = true
        outsideSince = nil
        if #available(macOS 14.0, *) {
            sender.activate()
        } else {
            sender.activate(ignoringOtherApps: true)
        }
        if !presentation.expanded { setExpanded(true) }
        panel.makeKeyAndOrderFront(nil)
        // The default button uses Return. Handle Escape explicitly as well.
        quitKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53, alert.window.isKeyWindow {
                panel.endSheet(alert.window, returnCode: .alertFirstButtonReturn)
                return nil
            }
            return event
        }
        alert.beginSheetModal(for: panel) { [weak self] response in
            guard let self else {
                sender.reply(toApplicationShouldTerminate: false)
                return
            }
            if let monitor = self.quitKeyMonitor {
                NSEvent.removeMonitor(monitor)
                self.quitKeyMonitor = nil
            }
            self.quitAlert = nil
            self.presentation.interactionOpen = self.presentation.activePopover != nil
            self.outsideSince = nil
            sender.reply(toApplicationShouldTerminate: response == .alertSecondButtonReturn)
        }
        return .terminateLater
    }

    @objc func startTimer(_ item: NSMenuItem) { model.startTimer(minutes: item.tag) }
    @objc func stopTimer() { model.stopTimer() }
    @objc func screenChanged() {
        activeScreen = NSScreen.screens.first(where: { notch(on: $0).width > 0 }) ?? NSScreen.screens.first
        if quitAlert != nil {
            updateGeometry()
            panel.orderFrontRegardless()
            return
        }
        presentation.expanded = false
        closing = false
        panel.orderOut(nil)
        outsideSince = nil
        activationSince = nil
        activationScreenFrame = nil
        updateGeometry()
    }

    func topAnchor(on screen: NSScreen) -> CGFloat {
        min(screen.visibleFrame.maxY, screen.frame.maxY - screen.safeAreaInsets.top)
    }

    // Only the horizontal span of the camera housing activates the island.
    // On an external display, use a small centered area below its menu bar.
    func activationRect(on screen: NSScreen) -> NSRect {
        let n = notch(on: screen)
        let width = n.width > 0 ? n.width : min(185, screen.frame.width - 20)
        let bottom = topAnchor(on: screen) - (n.width > 0 ? 4 : 32)
        let top = n.width > 0 ? screen.frame.maxY : topAnchor(on: screen)
        return NSRect(x: n.center - width / 2, y: bottom,
                      width: width, height: top - bottom)
    }

    func expandedRect(on screen: NSScreen) -> NSRect {
        let n = notch(on: screen)
        let width = min(850, screen.frame.width - 20)
        let height = min(270, max(120, topAnchor(on: screen) - screen.visibleFrame.minY - 10))
        let x = min(max(n.center - width / 2, screen.frame.minX + 10), screen.frame.maxX - width - 10)
        return NSRect(x: x, y: topAnchor(on: screen) - height, width: width, height: height)
    }

    func updateGeometry() {
        guard let screen = activeScreen else { return }
        let n = notch(on: screen)
        let expanded = expandedRect(on: screen)
        presentation.notchWidth = n.width
        presentation.notchHeight = n.height
        presentation.expandedWidth = expanded.width
        presentation.expandedHeight = expanded.height
        lastTopAnchor = topAnchor(on: screen)
        panel.setFrame(expanded, display: true)
        panel.invalidateShadow()
    }

    func setExpanded(_ expanded: Bool) {
        guard let screen = activeScreen else { return }
        if expanded {
            if closing {
                closing = false
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.12
                    panel.animator().alphaValue = 1
                }
                return
            }
            guard !presentation.expanded else { return }
            presentation.expanded = true
            let target = expandedRect(on: screen)
            panel.setFrame(target, display: true)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            } completionHandler: { [weak self] in self?.panel.invalidateShadow() }
        } else {
            guard presentation.expanded, !closing else { return }
            closing = true
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.16
                panel.animator().alphaValue = 0
            } completionHandler: { [weak self] in
                guard let self, self.closing else { return }
                self.panel.orderOut(nil)
                self.presentation.expanded = false
                self.closing = false
                self.panel.alphaValue = 1
            }
        }
    }

    // Keep an open panel visible while the pointer crosses the menu bar or
    // camera housing directly above it. This is a hit-test region only.
    func retentionRect(on screen: NSScreen) -> NSRect {
        let frame = panel.frame
        let bottom = max(screen.frame.minY, frame.minY - 2)
        return NSRect(x: frame.minX - 2, y: bottom,
                      width: frame.width + 4, height: screen.frame.maxY - bottom)
    }

    func checkHover() {
        if let screen = activeScreen, abs(lastTopAnchor - topAnchor(on: screen)) > 0.5 {
            updateGeometry()
        }
        if presentation.interactionOpen || quitAlert != nil {
            outsideSince = nil
            activationSince = nil
            activationScreenFrame = nil
            return
        }

        let pointer = NSEvent.mouseLocation
        let retained = presentation.expanded && activeScreen.map {
            retentionRect(on: $0).contains(pointer)
        } == true
        if retained {
            activationSince = nil
            activationScreenFrame = nil
            outsideSince = nil
            if closing { setExpanded(true) }
            return
        }

        // Check the current location on every event and timer tick. Passing
        // through the activation region briefly must not open the panel.
        if let target = NSScreen.screens.first(where: { activationRect(on: $0).contains(pointer) }) {
            let now = ProcessInfo.processInfo.systemUptime
            if activationScreenFrame != target.frame || activationSince == nil {
                activationScreenFrame = target.frame
                activationSince = now
            }
            if let since = activationSince, now - since >= activationDelay {
                activationSince = nil
                activationScreenFrame = nil
                outsideSince = nil
                if activeScreen?.frame != target.frame {
                    closing = false
                    panel.orderOut(nil)
                    panel.alphaValue = 1
                    presentation.expanded = false
                    activeScreen = target
                    updateGeometry()
                }
                setExpanded(true)
                return
            }
        } else {
            activationSince = nil
            activationScreenFrame = nil
        }

        if presentation.expanded {
            if outsideSince == nil { outsideSince = Date() }
            if let since = outsideSince, Date().timeIntervalSince(since) > 0.65 {
                outsideSince = nil
                setExpanded(false)
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
