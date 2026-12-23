import AppKit
import Foundation

struct MusicSnapshot: Codable {
    var title: String = ""
    var artist: String = ""
    var playing: Bool = false
    var controls: [String] = []
}

enum MusicService {
    private static let browsers = [
        "ru.yandex.desktop.yandex-browser", "com.yandex.desktop.yandex-browser",
        "com.google.Chrome", "com.microsoft.edgemac", "com.brave.Browser"
    ]

    static func fetch(action: String = "") -> (MusicSnapshot?, String?) {
        for browser in browsers where !NSRunningApplication.runningApplications(withBundleIdentifier: browser).isEmpty {
            let result = fetch(browser: browser, action: action)
            if result.0 != nil || result.1 != nil { return result }
        }
        return (nil, nil)
    }

    private static func fetch(browser: String, action: String) -> (MusicSnapshot?, String?) {
        let js = """
        (()=>{const action='\(action)';const labels={play:/^(пауза|воспроизвести|play|pause)$/i,next:/^(следующий трек|следующий|next track|next)$/i,prev:/^(предыдущий трек|предыдущий|previous track|previous)$/i,like:/^(нравится|добавить в любимые|лайк|like|add to liked tracks)$/i,dislike:/^(не нравится|дизлайк|dislike)$/i};const buttons=[...document.querySelectorAll('button,[role=button]')];const find=k=>buttons.find(b=>{const l=(b.getAttribute('aria-label')||b.getAttribute('title')||'').trim();return labels[k].test(l)&&b.getBoundingClientRect().width>0});if(action){const b=find(action);if(b)b.click()}const m=navigator.mediaSession?.metadata;const a=[...document.querySelectorAll('audio')].find(x=>!x.paused);return JSON.stringify({title:m?.title||'',artist:m?.artist||'',playing:!!a||navigator.mediaSession?.playbackState==='playing',controls:Object.keys(labels).filter(k=>!!find(k))})})()
        """
        let escaped = js.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"").replacingOccurrences(of: "\n", with: " ")
        let script = """
        tell application id "\(browser)"
          repeat with w in windows
            repeat with t in tabs of w
              set u to URL of t
              if u starts with "https://music.yandex." then
                try
                  return execute t javascript "\(escaped)"
                on error
                  return "blocked"
                end try
              end if
            end repeat
          end repeat
        end tell
        return "none"
        """
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            let result = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if result == "none" { return (nil, nil) }
            if result == "blocked" || process.terminationStatus != 0 { return (nil, "Разрешите управление браузером и JavaScript через Apple Events") }
            return (try? JSONDecoder().decode(MusicSnapshot.self, from: data), nil)
        } catch { return (nil, "Не удалось подключиться к браузеру") }
    }
}
