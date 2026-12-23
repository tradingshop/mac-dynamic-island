import AppKit
import SwiftUI

final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = IslandModel()
    var panel: IslandPanel!
    var statusItem: NSStatusItem!
    var monitor: Timer?
    var expanded = false
    var outsideSince: Date?

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = IslandPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        updatePanel()
        panel.orderFrontRegardless()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "capsule", accessibilityDescription: "Dynamic Island")
        let menu = NSMenu()
        for minutes in [5, 15, 25, 45, 60] {
            let item = NSMenuItem(title: "Таймер · \(minutes) мин", action: #selector(startTimer(_:)), keyEquivalent: "")
            item.target = self
            item.tag = minutes
            menu.addItem(item)
        }
        let stop = NSMenuItem(title: "Остановить таймер", action: #selector(stopTimer), keyEquivalent: "")
        stop.target = self
        menu.addItem(stop)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Выйти", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
        statusItem.menu = menu
        monitor = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] _ in self?.checkHover() }
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc func startTimer(_ item: NSMenuItem) { model.startTimer(minutes: item.tag) }
    @objc func stopTimer() { model.stopTimer() }
    @objc func screenChanged() { updatePanel() }

    func updatePanel() {
        guard let screen = NSScreen.screens.first else { return }
        let size = expanded ? NSSize(width: 420, height: min(590, screen.visibleFrame.height - 30)) : NSSize(width: 240, height: 31)
        let rect = NSRect(x: screen.frame.midX - size.width / 2, y: screen.frame.maxY - size.height,
                          width: size.width, height: size.height)
        panel.setFrame(rect, display: true)
        panel.contentView = NSHostingView(rootView: IslandView(model: model, expanded: expanded))
    }

    func checkHover() {
        let inside = panel.frame.insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
        if inside {
            outsideSince = nil
            if !expanded { expanded = true; updatePanel() }
        } else if expanded {
            if outsideSince == nil { outsideSince = Date() }
            if let since = outsideSince, Date().timeIntervalSince(since) > 0.6 {
                expanded = false
                outsideSince = nil
                updatePanel()
            }
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
