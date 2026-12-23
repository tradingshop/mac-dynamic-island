import AppKit
import Combine
import CoreAudio
import Foundation

final class IslandModel: ObservableObject {
    @Published var today: [CalendarEntry] = []
    @Published var upcoming: [CalendarEntry] = []
    @Published var calendarAllowed = false
    @Published var inputs: [AudioDevice] = []
    @Published var outputs: [AudioDevice] = []
    @Published var input: AudioDeviceID = 0
    @Published var output: AudioDeviceID = 0
    @Published var volume = 0.0
    @Published var volumeWritable = false
    @Published var system = SystemSnapshot()
    @Published var mediaSources: [MusicSnapshot] = []
    @Published var selectedMediaID: String?
    @Published var mediaNeedsAccessibility = false
    @Published var nativeMediaStatus: String?
    private var waitingForAccessibility = false
    @Published var musicError: String?
    @Published var musicEnabled = false

    var music: MusicSnapshot? {
        guard musicEnabled else { return nil }
        return mediaSources.first(where: { $0.id == selectedMediaID })
            ?? mediaSources.first(where: { $0.playing }) ?? mediaSources.first
    }
    @Published var codex = CodexSnapshot(status: "Проверка…")
    @Published var timerEnd: Date?
    @Published var remaining = 0
    @Published var audioError: String?
    let calendar = CalendarService()
    let systemService = SystemService()
    private var tick = 0
    private var timer: Timer?
    private var musicBusy = false
    private var pendingMediaAction: (String, String)?
    private var codexBusy = false

    init() {
        timerEnd = UserDefaults.standard.object(forKey: "timerEnd") as? Date
        musicEnabled = UserDefaults.standard.bool(forKey: "musicEnabled")
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func refresh() {
        tick += 1
        if let end = timerEnd {
            remaining = max(0, Int(ceil(end.timeIntervalSinceNow)))
            if remaining == 0 {
                stopTimer()
                NSSound.beep()
            }
        }
        if tick % 3 == 1 {
            inputs = AudioService.devices(.input)
            outputs = AudioService.devices(.output)
            input = AudioService.defaultDevice(.input) ?? 0
            output = AudioService.defaultDevice(.output) ?? 0
            volume = AudioService.volume(output, direction: .output) ?? 0
            volumeWritable = AudioService.canSetVolume(output, direction: .output)
        }
        if tick % 10 == 1 { system = systemService.snapshot() }
        if tick % 60 == 1 {
            calendarAllowed = calendar.hasAccess
            let entries = calendar.entries()
            today = entries.today
            upcoming = entries.upcoming
        }
        if tick % 10 == 1 && !codexBusy {
            codexBusy = true
            DispatchQueue.global(qos: .utility).async {
                let result = CodexService.snapshot()
                DispatchQueue.main.async { self.codex = result; self.codexBusy = false }
            }
        }
        let accessGranted = waitingForAccessibility && NativeMusicService.trusted
        if accessGranted { waitingForAccessibility = false }
        if musicEnabled && (tick % 8 == 1 || accessGranted) { fetchMusic() }
    }

    func requestCalendar() {
        calendar.requestAccess { granted in
            self.calendarAllowed = granted
            let entries = self.calendar.entries()
            self.today = entries.today
            self.upcoming = entries.upcoming
        }
    }

    func selectAudio(_ id: AudioDeviceID, direction: AudioDirection) {
        guard AudioService.select(id, direction: direction) else {
            audioError = "Не удалось изменить устройство"
            return
        }
        audioError = nil
        if direction == .input { input = id } else { output = id }
        refresh()
    }

    func setVolume(_ value: Double) {
        volume = value
        AudioService.setVolume(value, device: output, direction: .output)
    }

    func fetchMusic(_ action: String = "") {
        let target = music?.id
        if musicBusy {
            if !action.isEmpty, let target { pendingMediaAction = (action, target) }
            return
        }
        runMedia(action: action, target: target)
    }

    private func runMedia(action: String, target: String?) {
        musicBusy = true
        musicEnabled = true
        UserDefaults.standard.set(true, forKey: "musicEnabled")
        DispatchQueue.global(qos: .utility).async {
            let discovery = MusicService.fetch(action: action, target: target)
            DispatchQueue.main.async {
                self.musicBusy = false
                guard self.musicEnabled else { return }
                self.mediaSources = discovery.sources
                self.musicError = discovery.error
                self.mediaNeedsAccessibility = discovery.needsAccessibility
                self.nativeMediaStatus = discovery.nativeStatus
                if let pending = self.pendingMediaAction {
                    self.pendingMediaAction = nil
                    self.runMedia(action: pending.0, target: pending.1)
                }
            }
        }
    }

    func selectMedia(_ id: String?) {
        selectedMediaID = id
    }

    func requestMediaAccessibility() {
        waitingForAccessibility = true
        NativeMusicService.requestAccess()
    }

    func openMediaAccessSettings() {
        NativeMusicService.openAccessSettings()
    }

    func disconnectMusic() {
        musicEnabled = false
        mediaSources = []
        selectedMediaID = nil
        mediaNeedsAccessibility = false
        nativeMediaStatus = nil
        waitingForAccessibility = false
        musicError = nil
        pendingMediaAction = nil
        UserDefaults.standard.set(false, forKey: "musicEnabled")
    }

    func startTimer(minutes: Int) {
        let end = Date().addingTimeInterval(Double(minutes * 60))
        timerEnd = end
        remaining = minutes * 60
        UserDefaults.standard.set(end, forKey: "timerEnd")
    }

    func stopTimer() {
        timerEnd = nil
        remaining = 0
        UserDefaults.standard.removeObject(forKey: "timerEnd")
    }

    var timerText: String {
        String(format: "%02d:%02d", remaining / 60, remaining % 60)
    }

    var compactText: String {
        if timerEnd != nil { return "Таймер · \(timerText)" }
        if let music, !music.title.isEmpty { return music.title }
        if let next = upcoming.first { return next.title }
        return "Dynamic Island"
    }
}
