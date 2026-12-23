import AppKit
import ApplicationServices
import Darwin

enum NativeMusicService {
    static let bundleID = "ru.yandex.desktop.music"
    static let sourceID = "native:ru.yandex.desktop.music"
    // Accessed only from the serial media discovery job.
    private static var cachedPlayer: (pid_t, AXUIElement)?

    // The target-specific key was introduced in macOS 27.3. Resolve it at
    // runtime so builds made with an older SDK can still use it on newer Macs.
    // dlsym returns the address of the exported CFStringRef variable.
    private static let targetBundleIdentifierKey: String? = {
        guard #available(macOS 27.3, *),
              let address = dlsym(UnsafeMutableRawPointer(bitPattern: -2),
                                  "kAXTrustedCheckOptionTargetBundleIdentifier") else { return nil }
        return address.assumingMemoryBound(to: CFString?.self).pointee as String?
    }()

    static var running: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    static var trusted: Bool {
        if let key = targetBundleIdentifierKey {
            // Access may be limited to one target even when global trust is absent.
            let options = [key: bundleID] as CFDictionary
            return AXIsProcessTrustedWithOptions(options)
        }
        return AXIsProcessTrusted()
    }

    static var accessSettingsHint: String {
        if #available(macOS 27.3, *) {
            return "В «Конфиденциальность и безопасность» → System & App Protection Override нажми +, выбери Mac Dynamic Island → Choose Apps → Яндекс Музыка → Ask First. Затем вернись и запроси доступ."
        }
        return "Открой «Конфиденциальность и безопасность» → «Универсальный доступ» и включи Mac Dynamic Island."
    }

    static func requestAccess() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        if let key = targetBundleIdentifierKey {
            // Request only the music application. The system can require the
            // user to add this app and target manually in Privacy & Security.
            let options: [String: Any] = [
                prompt: true,
                key: bundleID
            ]
            _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
        } else {
            _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
        }
    }

    static func openAccessSettings() {
        // On 27.3 this legacy anchor opens System & App Protection Override.
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
        }
    }

    private static func value(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success ? result : nil
    }

    private static func label(_ element: AXUIElement) -> String {
        (value(element, kAXDescriptionAttribute) as? String
            ?? value(element, kAXTitleAttribute) as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func player() -> AXUIElement? {
        guard trusted, let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else {
            return nil
        }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.2)
        if let (pid, cached) = cachedPlayer, pid == app.processIdentifier,
           ["Плеер", "Player"].contains(label(cached)) {
            return cached
        }
        cachedPlayer = nil
        // Electron exposes the web accessibility tree when requested by an assistive client.
        _ = AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        let deadline = Date().addingTimeInterval(1.5)
        var count = 0
        func search(_ element: AXUIElement, depth: Int) -> AXUIElement? {
            guard depth < 24, count < 2200, Date() < deadline else { return nil }
            count += 1
            let role = value(element, kAXRoleAttribute) as? String
            if role == kAXGroupRole, ["Плеер", "Player"].contains(label(element)) { return element }
            for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                if let found = search(child, depth: depth + 1) { return found }
            }
            return nil
        }
        guard let found = search(root, depth: 0) else { return nil }
        cachedPlayer = (app.processIdentifier, found)
        return found
    }

    private static func elements(in player: AXUIElement) -> [AXUIElement] {
        var result: [AXUIElement] = []
        let deadline = Date().addingTimeInterval(0.7)
        func visit(_ element: AXUIElement, depth: Int) {
            guard depth < 10, result.count < 150, Date() < deadline else { return }
            result.append(element)
            for child in value(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] {
                visit(child, depth: depth + 1)
            }
        }
        visit(player, depth: 0)
        return result
    }

    private static func actionName(_ text: String) -> String? {
        switch text.lowercased() {
        case "предыдущая песня", "previous track": return "prev"
        case "следующая песня", "next track": return "next"
        case "воспроизведение", "пауза", "play", "pause": return "play"
        case "нравится", "like": return "like"
        case "не нравится", "dislike": return "dislike"
        default: return nil
        }
    }

    static func snapshot() -> MusicSnapshot? {
        guard let player = player() else { return nil }
        let nodes = elements(in: player)
        var title = ""
        var controls: [String] = []
        var playing = false
        let deadline = Date().addingTimeInterval(1.0)
        for node in nodes {
            guard Date() < deadline else { break }
            let role = value(node, kAXRoleAttribute) as? String ?? ""
            let text = label(node)
            if role == "AXLink", title.isEmpty {
                for prefix in ["Сингл ", "Трек ", "Single ", "Track "] where text.hasPrefix(prefix) {
                    title = String(text.dropFirst(prefix.count))
                }
            }
            if [kAXButtonRole, kAXCheckBoxRole].contains(role), let action = actionName(text) {
                if !controls.contains(action) { controls.append(action) }
                if action == "play" { playing = ["пауза", "pause"].contains(text.lowercased()) }
            }
        }
        guard !title.isEmpty else { return nil }
        return MusicSnapshot(id: sourceID, source: "Яндекс Музыка · приложение", title: title,
                             artist: "", playing: playing, controls: controls)
    }

    static func perform(_ action: String) {
        guard let player = player() else { return }
        let deadline = Date().addingTimeInterval(1.0)
        for node in elements(in: player) {
            guard Date() < deadline else { break }
            let role = value(node, kAXRoleAttribute) as? String ?? ""
            if [kAXButtonRole, kAXCheckBoxRole].contains(role), actionName(label(node)) == action {
                _ = AXUIElementPerformAction(node, kAXPressAction as CFString)
                return
            }
        }
    }
}
