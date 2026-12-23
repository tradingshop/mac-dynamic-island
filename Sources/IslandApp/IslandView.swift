import SwiftUI
import CoreAudio

private struct IslandOutline: Shape {
    var top: CGFloat
    var bottom: CGFloat

    func path(in rect: CGRect) -> Path {
        let t = min(top, rect.height / 2)
        let b = min(bottom, rect.height / 2)
        return Path { p in
            p.move(to: CGPoint(x: rect.minX + t, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX - t, y: rect.minY))
            p.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + t),
                           control: CGPoint(x: rect.maxX, y: rect.minY))
            p.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - b))
            p.addQuadCurve(to: CGPoint(x: rect.maxX - b, y: rect.maxY),
                           control: CGPoint(x: rect.maxX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX + b, y: rect.maxY))
            p.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - b),
                           control: CGPoint(x: rect.minX, y: rect.maxY))
            p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + t))
            p.addQuadCurve(to: CGPoint(x: rect.minX + t, y: rect.minY),
                           control: CGPoint(x: rect.minX, y: rect.minY))
            p.closeSubpath()
        }
    }
}

struct IslandView: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var presentation: IslandPresentation
    let onQuit: () -> Void
    private func popoverBinding(_ item: IslandPopover) -> Binding<Bool> {
        Binding(get: { presentation.activePopover == item }, set: { shown in
            presentation.activePopover = shown ? item : nil
            presentation.interactionOpen = shown
        })
    }

    private func closePopover() {
        presentation.activePopover = nil
        presentation.interactionOpen = false
    }

    private func popoverRow(_ title: String, icon: String? = nil, selected: Bool = false,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let icon { Image(systemName: icon).foregroundStyle(teal) }
                Text(title).lineLimit(2)
                Spacer(minLength: 8)
                if selected { Image(systemName: "checkmark").foregroundStyle(teal) }
            }
            .font(.system(size: 12, weight: .medium))
            .padding(.horizontal, 10).padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private let blue = Color(red: 0.40, green: 0.69, blue: 1.0)
    private let teal = Color(red: 0.34, green: 0.84, blue: 0.73)
    private let pink = Color(red: 0.97, green: 0.43, blue: 0.59)
    private let violet = Color(red: 0.70, green: 0.59, blue: 1.0)
    private let muted = Color.white.opacity(0.55)

    private var activityColor: Color {
        if model.timerEnd != nil { return .orange }
        if model.music?.title.isEmpty == false { return pink }
        if !model.codex.tasks.isEmpty { return violet }
        return teal
    }

    private var activityIcon: String {
        if model.timerEnd != nil { return "timer" }
        if model.music?.title.isEmpty == false { return "waveform" }
        if !model.codex.tasks.isEmpty { return "terminal" }
        return "capsule.fill"
    }

    private func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    private func event(_ item: CalendarEntry, showDate: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(item.allDay ? "Весь день" : (showDate
                ? item.start.formatted(date: .abbreviated, time: .shortened) : time(item.start)))
                .font(.system(size: 10, weight: .medium, design: .monospaced))
                .foregroundStyle(blue)
                .fixedSize(horizontal: true, vertical: false)
            Text(item.title)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
    }

    private func card<Content: View>(_ title: String, icon: String, tint: Color,
                                     @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 23, height: 23)
                    .background(tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 7))
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 0)
            }
            content()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(11)
        .background {
            RoundedRectangle(cornerRadius: 15)
                .fill(Color.white.opacity(0.055))
                .overlay {
                    RoundedRectangle(cornerRadius: 15)
                        .strokeBorder(Color.white.opacity(0.075), lineWidth: 1)
                }
        }
    }

    private func deviceMenu(_ label: String, icon: String, direction: AudioDirection) -> some View {
        let devices = direction == .input ? model.inputs : model.outputs
        let selected = direction == .input ? model.input : model.output
        let name = devices.first(where: { $0.id == selected })?.name ?? "Нет устройства"
        let item: IslandPopover = direction == .input ? .input : .output
        return Button {
            presentation.activePopover = item
            presentation.interactionOpen = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(teal)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.system(size: 9, weight: .medium)).foregroundStyle(muted)
                    Text(name).font(.system(size: 11, weight: .medium)).lineLimit(1)
                }
                Spacer(minLength: 1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8, weight: .semibold)).foregroundStyle(muted)
            }
            .padding(.horizontal, 8).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(devices.isEmpty)
        .popover(isPresented: popoverBinding(item), arrowEdge: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    Text(label + " · устройства").font(.caption.weight(.semibold))
                        .foregroundStyle(muted).padding(.horizontal, 10).padding(.top, 8)
                    ForEach(devices) { device in
                        popoverRow(device.name, selected: device.id == selected) {
                            model.selectAudio(device.id, direction: direction)
                            closePopover()
                        }
                    }
                }
                .padding(5)
            }
            .frame(width: 245, height: min(250, max(64, CGFloat(devices.count) * 35 + 38)))
            .preferredColorScheme(.dark)
        }
    }

    private var calendarCard: some View {
        card("Календарь", icon: "calendar", tint: blue) {
            if !model.calendarAllowed {
                Text("Разреши доступ к встречам")
                    .font(.system(size: 11)).foregroundStyle(muted)
                Button("Разрешить", action: model.requestCalendar)
                    .buttonStyle(.borderedProminent).tint(blue.opacity(0.75))
                    .controlSize(.small)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("СЕГОДНЯ").font(.system(size: 9, weight: .semibold))
                            .tracking(0.7).foregroundStyle(muted)
                        if model.today.isEmpty {
                            Text("Встреч нет").font(.system(size: 12)).foregroundStyle(muted)
                        } else {
                            ForEach(model.today) { event($0) }
                        }
                        let later = model.upcoming.filter { !Calendar.current.isDateInToday($0.start) }
                        if !later.isEmpty {
                            Text("БЛИЖАЙШИЕ").font(.system(size: 9, weight: .semibold))
                                .tracking(0.7).foregroundStyle(muted).padding(.top, 5)
                            ForEach(later) { event($0, showDate: true) }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.automatic)
            }
        }
    }

    private var audioCard: some View {
        card("Звук", icon: "speaker.wave.2.fill", tint: teal) {
            HStack(spacing: 7) {
                Image(systemName: "speaker.fill").font(.system(size: 10)).foregroundStyle(muted)
                Slider(value: Binding(get: { model.volume }, set: model.setVolume), in: 0...1)
                    .tint(teal).disabled(!model.volumeWritable)
                Text("\(Int(model.volume * 100))%")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(muted).frame(width: 34, alignment: .trailing)
            }
            if !model.volumeWritable {
                Text("Громкость регулируется устройством")
                    .font(.system(size: 10)).foregroundStyle(muted)
            }
            deviceMenu("Ввод", icon: "mic.fill", direction: .input)
            deviceMenu("Вывод", icon: "headphones", direction: .output)
            if let error = model.audioError {
                Text(error).font(.system(size: 10)).foregroundStyle(.orange).lineLimit(1)
            }
        }
    }

    private var mediaSourceButton: some View {
        Button {
            presentation.activePopover = .media
            presentation.interactionOpen = true
        } label: {
            HStack(spacing: 5) {
                Image(systemName: "play.rectangle.fill").foregroundStyle(pink)
                Text(model.music?.source ?? "Источник")
                    .font(.system(size: 11, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 2)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 8)).foregroundStyle(muted)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: popoverBinding(.media), arrowEdge: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Источник медиа").font(.caption.weight(.semibold))
                        .foregroundStyle(muted).padding(.horizontal, 10).padding(.top, 8)
                    popoverRow("Автоматически", selected: model.selectedMediaID == nil) {
                        model.selectMedia(nil)
                        closePopover()
                    }
                    ForEach(model.mediaSources) { source in
                        popoverRow(source.source + "\n" + source.title,
                                   selected: model.selectedMediaID == source.id) {
                            model.selectMedia(source.id)
                            closePopover()
                        }
                    }
                    if let error = model.musicError {
                        Text(error).font(.system(size: 10)).foregroundStyle(.orange)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                    }
                    if model.mediaNeedsAccessibility {
                        Text(NativeMusicService.accessSettingsHint + " После пересборки может понадобиться добавить текущую сборку заново.")
                            .font(.system(size: 10)).foregroundStyle(muted)
                            .padding(.horizontal, 10).padding(.vertical, 4)
                        popoverRow("Запросить доступ к Яндекс Музыке", icon: "lock.shield") {
                            model.requestMediaAccessibility()
                            closePopover()
                        }
                        popoverRow("Открыть настройки доступа", icon: "gearshape") {
                            model.openMediaAccessSettings()
                            closePopover()
                        }
                    }
                    popoverRow("Отключить медиа", icon: "xmark.circle") {
                        model.disconnectMusic()
                        closePopover()
                    }
                }
                .padding(5)
            }
            .frame(width: 275, height: min(250, max(120, CGFloat(model.mediaSources.count) * 55 + 90)))
            .preferredColorScheme(.dark)
        }
    }

    private var activityCard: some View {
        card("Активность", icon: "waveform.path", tint: violet) {
            if let music = model.music {
                mediaSourceButton
                Text(music.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                if !music.artist.isEmpty {
                    Text(music.artist).font(.system(size: 10)).foregroundStyle(muted).lineLimit(1)
                }
                if music.metadataOnly {
                    Text("Только название вкладки. Для управления включи «Вид» → «Разработчикам» → «Разрешить JavaScript из событий Apple».")
                        .font(.system(size: 10)).foregroundStyle(muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 12) {
                    ForEach([("prev", "backward.end.fill"), ("play", music.playing ? "pause.fill" : "play.fill"),
                             ("next", "forward.end.fill"), ("like", "heart"), ("dislike", "hand.thumbsdown")]
                                .filter { music.controls.contains($0.0) }, id: \.0) { action, icon in
                        Button { model.fetchMusic(action) } label: { Image(systemName: icon) }
                    }
                }
                .buttonStyle(.borderless).font(.system(size: 12))
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "play.rectangle.fill").foregroundStyle(pink)
                    Text("Медиа").font(.system(size: 11, weight: .semibold))
                }
                Text(model.musicError ?? model.nativeMediaStatus ?? (model.musicEnabled ? "Нет активного источника" : "Подключи доступные источники"))
                    .font(.system(size: 10)).foregroundStyle(muted).lineLimit(5)
                if model.mediaNeedsAccessibility {
                    HStack(spacing: 10) {
                        Button("Запросить доступ", action: model.requestMediaAccessibility)
                        Button("Настройки", action: model.openMediaAccessSettings)
                    }
                    .buttonStyle(.borderless).font(.system(size: 10, weight: .semibold)).tint(pink)
                    Text(NativeMusicService.accessSettingsHint)
                        .font(.system(size: 10)).foregroundStyle(muted).lineLimit(4)
                }
                if !model.musicEnabled {
                    Button("Подключить") { model.fetchMusic() }
                        .buttonStyle(.borderless).font(.system(size: 11, weight: .semibold)).tint(pink)
                } else {
                    Button("Отключить") { model.disconnectMusic() }
                        .buttonStyle(.borderless).font(.system(size: 10)).tint(muted)
                }
            }
            Rectangle().fill(Color.white.opacity(0.10)).frame(height: 1)
            HStack(spacing: 6) {
                Image(systemName: "terminal").foregroundStyle(violet)
                Text("Codex").font(.system(size: 11, weight: .semibold))
                Spacer(minLength: 0)
                if !model.codex.tasks.isEmpty {
                    Circle().fill(teal).frame(width: 6, height: 6)
                }
            }
            if model.codex.tasks.isEmpty {
                Text(model.codex.status).font(.system(size: 11)).foregroundStyle(muted)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(model.codex.tasks) { task in
                            Text(task.title).font(.system(size: 11, weight: .medium))
                                .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }.frame(maxHeight: 55)
            }
        }
    }

    private func systemBadge(_ icon: String, _ text: String, tint: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).foregroundStyle(tint)
            Text(text).font(.system(size: 11, weight: .medium, design: .monospaced))
        }
        .padding(.horizontal, 7).padding(.vertical, 4)
        .background(Color.white.opacity(0.065), in: Capsule())
    }

    private var systemMenu: some View {
        Button {
            presentation.activePopover = .system
            presentation.interactionOpen = true
        } label: {
            HStack(spacing: 5) {
                if let battery = model.system.battery {
                    systemBadge(model.system.charging ? "bolt.fill" : "battery.75", "\(battery)%", tint: teal)
                }
                systemBadge(model.system.network == "Wi-Fi" ? "wifi" : "network", model.system.network, tint: blue)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Показатели системы")
        .popover(isPresented: popoverBinding(.system), arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 9) {
                Text("Система").font(.headline)
                if let battery = model.system.battery {
                    Label("Заряд · \(battery)%\(model.system.charging ? " · зарядка" : "")", systemImage: "battery.75")
                }
                Label("Сеть · \(model.system.network)", systemImage: "network")
                Label("Память · \(model.system.memoryGB) ГБ", systemImage: "memorychip")
                Label("Свободный диск · \(model.system.diskFreeGB) ГБ", systemImage: "internaldrive")
                Label(String(format: "Средняя нагрузка · %.2f", model.system.load), systemImage: "gauge")
            }
            .font(.system(size: 12)).padding(16).preferredColorScheme(.dark)
        }
    }

    private var timerMenu: some View {
        Button {
            presentation.activePopover = .timer
            presentation.interactionOpen = true
        } label: {
            systemBadge("timer", model.timerEnd != nil ? model.timerText : "Таймер",
                        tint: model.timerEnd != nil ? .orange : muted)
        }
        .buttonStyle(.plain)
        .popover(isPresented: popoverBinding(.timer), arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Таймер").font(.caption.weight(.semibold)).foregroundStyle(muted)
                    .padding(.horizontal, 10).padding(.top, 8)
                ForEach([5, 15, 25, 45, 60], id: \.self) { minutes in
                    popoverRow("\(minutes) мин", icon: "timer") {
                        model.startTimer(minutes: minutes)
                        closePopover()
                    }
                }
                if model.timerEnd != nil {
                    popoverRow("Остановить", icon: "stop.fill") {
                        model.stopTimer()
                        closePopover()
                    }
                }
            }
            .padding(5).frame(width: 155).preferredColorScheme(.dark)
        }
    }

    private var expandedContent: some View {
        GeometryReader { geo in
            VStack(spacing: 8) {
                HStack(spacing: 7) {
                    Image(systemName: "capsule.fill")
                        .foregroundStyle(teal).font(.system(size: 13))
                    Text("Dynamic Island").font(.system(size: 12, weight: .semibold))
                    Spacer(minLength: 4)
                    systemMenu
                    timerMenu
                    Text(Date(), style: .time)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundStyle(muted).padding(.leading, 3)
                    Button(action: onQuit) {
                        Image(systemName: "power").font(.system(size: 11)).foregroundStyle(muted)
                    }
                    .buttonStyle(.plain).help("Выйти")
                }
                .frame(height: 23)
                if geo.size.width >= 680 {
                    HStack(alignment: .top, spacing: 8) {
                        calendarCard
                        audioCard
                        activityCard
                    }
                    .frame(maxHeight: .infinity)
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            calendarCard.frame(height: 185)
                            audioCard.frame(height: 185)
                            activityCard.frame(height: 215)
                        }
                    }
                }
            }
            .padding(.horizontal, 12).padding(.top, 7).padding(.bottom, 10)
        }
    }

    private var compactContent: some View {
        HStack(spacing: 7) {
            Image(systemName: activityIcon).foregroundStyle(activityColor)
            Text(!model.codex.tasks.isEmpty && model.timerEnd == nil && model.music?.title.isEmpty != false
                ? "Codex · \(model.codex.tasks.count)" : model.compactText).lineLimit(1)
            Spacer(minLength: 2)
            if let battery = model.system.battery {
                Image(systemName: model.system.charging ? "bolt.fill" : "battery.75")
                    .foregroundStyle(teal)
                Text("\(battery)%").foregroundStyle(muted).monospacedDigit()
            }
        }
        .padding(.horizontal, 12)
        .font(.system(size: 11, weight: .semibold))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    var body: some View {
        let outline = IslandOutline(top: presentation.expanded ? 16 : 13,
                                    bottom: presentation.expanded ? 20 : 13)
        Group {
            if presentation.expanded { expandedContent } else { compactContent }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            outline.fill(
                LinearGradient(colors: [Color(red: 0.065, green: 0.07, blue: 0.085), .black],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            )
        }
        .overlay {
            outline.stroke(Color.white.opacity(0.10), lineWidth: 1)
                .allowsHitTesting(false)
        }
        .clipShape(outline)
    }
}
