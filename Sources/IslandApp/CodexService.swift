import Foundation

struct CodexTask: Identifiable, Equatable {
    let id: String
    let title: String
}

struct CodexSnapshot {
    var tasks: [CodexTask] = []
    var status = "Нет данных"
}

enum CodexService {
    private struct SessionState {
        let size: UInt64
        let id: String
        let event: String?
    }

    // Codex session files are append-only. Cache the last known event so a long
    // running turn does not require scanning its entire history every refresh.
    private static let lock = NSLock()
    private static var cache: [URL: SessionState] = [:]
    private static let markers = ["task_started", "task_complete", "turn_aborted"].map { Data($0.utf8) }

    private static func latestEvent(_ handle: FileHandle, size: UInt64, floor: UInt64) -> String? {
        var position = size
        var partial = Data()
        while position > floor {
            let start = max(floor, position > 262_144 ? position - 262_144 : 0)
            do {
                try handle.seek(toOffset: start)
                guard var chunk = try handle.read(upToCount: Int(position - start)) else { return nil }
                chunk.append(partial)
                let lines = chunk.split(separator: 0x0A, omittingEmptySubsequences: false)
                let firstToCheck = start > 0 ? 1 : 0
                if lines.count > firstToCheck {
                    for line in lines.dropFirst(firstToCheck).reversed() {
                        let data = Data(line)
                        guard markers.contains(where: { data.range(of: $0) != nil }),
                              let row = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                              row["type"] as? String == "event_msg",
                              let event = row["payload"] as? [String: Any],
                              let type = event["type"] as? String,
                              ["task_started", "task_complete", "turn_aborted"].contains(type) else { continue }
                        return type
                    }
                }
                partial = start > 0 ? Data(lines.first ?? Data.SubSequence()) : Data()
                position = start
            } catch { return nil }
        }
        return nil
    }

    static func snapshot() -> CodexSnapshot {
        lock.lock()
        defer { lock.unlock() }
        let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
        let root = home.appendingPathComponent("sessions", isDirectory: true)
        guard let files = FileManager.default.enumerator(at: root,
            includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey],
            options: [.skipsHiddenFiles]) else { return CodexSnapshot() }
        var names: [String: String] = [:]
        if let index = try? Data(contentsOf: home.appendingPathComponent("session_index.jsonl")) {
            for line in index.split(separator: 0x0A) {
                guard let row = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                      let id = row["id"] as? String, let name = row["thread_name"] as? String else { continue }
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { names[id] = trimmed }
            }
        }
        let cutoff = Date().addingTimeInterval(-3600)
        var recent: [(URL, Date)] = []
        for case let file as URL in files where file.pathExtension == "jsonl" {
            guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
                  date > cutoff else { continue }
            recent.append((file, date))
        }
        recent.sort { $0.1 > $1.1 }
        var tasks: [CodexTask] = []
        var foundEvents = false
        var seen = Set<String>()
        var nextCache: [URL: SessionState] = [:]
        for (file, _) in recent.prefix(50) {
            guard let handle = try? FileHandle(forReadingFrom: file) else { continue }
            defer { try? handle.close() }
            guard let size = try? handle.seekToEnd() else { continue }
            let previous = cache[file]
            let state: SessionState
            if let previous, previous.size == size {
                state = previous
            } else {
                let id: String
                if let previous, previous.size <= size {
                    id = previous.id
                } else {
                    try? handle.seek(toOffset: 0)
                    let prefix = (try? handle.read(upToCount: 1_048_576)) ?? Data()
                    guard let first = prefix.split(separator: 0x0A, maxSplits: 1).first,
                          let meta = try? JSONSerialization.jsonObject(with: Data(first)) as? [String: Any],
                          meta["type"] as? String == "session_meta",
                          let payload = meta["payload"] as? [String: Any],
                          let value = payload["id"] as? String else { continue }
                    id = value
                }
                let canReuse = previous.map { $0.size <= size } ?? false
                // Re-read a small overlap in case the previous write ended mid-line.
                let floor = canReuse ? (previous!.size > 8192 ? previous!.size - 8192 : 0) : 0
                let event = latestEvent(handle, size: size, floor: floor)
                    ?? (canReuse ? previous?.event : nil)
                state = SessionState(size: size, id: id, event: event)
            }
            nextCache[file] = state
            guard seen.insert(state.id).inserted, let event = state.event else { continue }
            foundEvents = true
            if event == "task_started", let name = names[state.id] {
                tasks.append(CodexTask(id: state.id, title: name))
            }
        }
        cache = nextCache
        return CodexSnapshot(tasks: tasks, status: tasks.isEmpty
            ? (foundEvents ? "Нет активных задач" : "Нет свежих данных")
            : "В работе · \(tasks.count)")
    }
}
