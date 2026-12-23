import Foundation

enum CodexService {
    // Read only event types from recent local session tails. Conversation content is never exposed.
    static func status() -> String {
        let root = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/sessions", isDirectory: true)
        guard let files = FileManager.default.enumerator(at: root,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]) else { return "Нет данных" }
        let cutoff = Date().addingTimeInterval(-3600)
        var recent: [(URL, Date)] = []
        for case let file as URL in files where file.pathExtension == "jsonl" {
            guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  date > cutoff else { continue }
            recent.append((file, date))
        }
        recent.sort { $0.1 > $1.1 }
        var running = 0
        var lastStatus: String?
        for (file, _) in recent.prefix(30) {
            guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
            defer { try? handle.close() }
            let end = (try? handle.seekToEnd()) ?? 0
            try? handle.seek(toOffset: end > 131_072 ? end - 131_072 : 0)
            guard let data = try? handle.readToEnd(), let tail = String(data: data, encoding: .utf8) else { continue }
            var state: String?
            for line in tail.split(separator: "\n").reversed() {
                guard let json = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                      json["type"] as? String == "event_msg",
                      let payload = json["payload"] as? [String: Any],
                      let type = payload["type"] as? String else { continue }
                if type == "task_started" { state = "Работает"; break }
                if type == "task_complete" { state = "Завершено"; break }
                if type == "turn_aborted" { state = "Прервано"; break }
            }
            if state == "Работает" { running += 1 }
            if lastStatus == nil { lastStatus = state }
        }
        if running > 0 { return running == 1 ? "Работает" : "Работает · \(running)" }
        return lastStatus ?? "Нет активных задач"
    }
}
