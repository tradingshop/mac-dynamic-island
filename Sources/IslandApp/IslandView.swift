import SwiftUI
import CoreAudio

struct IslandView: View {
    @ObservedObject var model: IslandModel
    let expanded: Bool

    private func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    private func event(_ item: CalendarEntry) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 9) {
            Text(item.allDay ? "Весь день" : time(item.start))
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            Text(item.title).font(.callout).lineLimit(2)
            Spacer(minLength: 0)
        }
    }

    private func section<Content: View>(_ title: String, icon: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.white.opacity(0.065), in: RoundedRectangle(cornerRadius: 13))
    }

    var body: some View {
        Group {
            if expanded {
                VStack(spacing: 0) {
                    HStack {
                        Circle().fill(.green).frame(width: 8, height: 8)
                        Text("Dynamic Island").font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Text(Date(), style: .time).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 17).padding(.vertical, 11)
                    ScrollView {
                        VStack(spacing: 9) {
                            section("Календарь на сегодня", icon: "calendar") {
                                if !model.calendarAllowed {
                                    Button("Разрешить доступ к календарю", action: model.requestCalendar)
                                } else if model.today.isEmpty {
                                    Text("Сегодня встреч нет").font(.callout).foregroundStyle(.secondary)
                                } else {
                                    ForEach(model.today) { event($0) }
                                }
                                if model.calendarAllowed && !model.upcoming.isEmpty {
                                    Divider()
                                    Text("Ближайшие встречи").font(.caption).foregroundStyle(.secondary)
                                    ForEach(model.upcoming) { item in
                                        VStack(alignment: .leading, spacing: 2) {
                                            if !Calendar.current.isDateInToday(item.start) {
                                                Text(item.start.formatted(date: .abbreviated, time: .omitted))
                                                    .font(.caption2).foregroundStyle(.secondary)
                                            }
                                            event(item)
                                        }
                                    }
                                }
                            }
                            section("Звук", icon: "speaker.wave.2") {
                                HStack {
                                    Slider(value: Binding(get: { model.volume }, set: model.setVolume), in: 0...1)
                                        .disabled(!model.volumeWritable)
                                    Text("\(Int(model.volume * 100))%").font(.caption.monospacedDigit())
                                }
                                if !model.volumeWritable {
                                    Text("Устройство не поддерживает программную громкость")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Picker("Ввод", selection: Binding(get: { model.input }, set: { model.selectAudio($0, direction: .input) })) {
                                    ForEach(model.inputs) { Text($0.name).tag($0.id) }
                                }
                                Picker("Вывод", selection: Binding(get: { model.output }, set: { model.selectAudio($0, direction: .output) })) {
                                    ForEach(model.outputs) { Text($0.name).tag($0.id) }
                                }
                                if let error = model.audioError { Text(error).font(.caption).foregroundStyle(.orange) }
                            }
                            section("Система", icon: "laptopcomputer") {
                                HStack {
                                    if let battery = model.system.battery {
                                        Label("\(battery)%", systemImage: model.system.charging ? "bolt.fill" : "battery.75")
                                    }
                                    Spacer()
                                    Text(model.system.network)
                                }.font(.callout)
                                Text("Память \(model.system.memoryGB) ГБ · Диск свободно \(model.system.diskFreeGB) ГБ")
                                    .font(.caption).foregroundStyle(.secondary)
                                Text(String(format: "Средняя нагрузка %.2f", model.system.load))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            section("Яндекс Музыка", icon: "music.note") {
                                if let music = model.music, !music.title.isEmpty {
                                    Text(music.title).font(.callout.weight(.medium))
                                    Text(music.artist).font(.caption).foregroundStyle(.secondary)
                                    HStack {
                                        ForEach([("prev", "backward.end.fill"), ("play", music.playing ? "pause.fill" : "play.fill"), ("next", "forward.end.fill"), ("like", "heart"), ("dislike", "hand.thumbsdown")], id: \.0) { action, icon in
                                            Button { model.fetchMusic(action) } label: { Image(systemName: icon) }
                                                .disabled(!music.controls.contains(action))
                                        }
                                    }.buttonStyle(.borderless)
                                } else {
                                    Text(model.musicError ?? (model.musicEnabled ? "Откройте Яндекс Музыку в браузере" : "Подключите открытый браузер"))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                if model.musicEnabled {
                                    Button("Отключить браузер", action: model.disconnectMusic).font(.caption)
                                } else {
                                    Button("Подключить браузер") { model.fetchMusic() }
                                }
                            }
                            if model.timerEnd != nil {
                                section("Таймер", icon: "timer") {
                                    HStack {
                                        Text(model.timerText).font(.title2.monospacedDigit())
                                        Spacer()
                                        Button("Остановить", action: model.stopTimer)
                                    }
                                }
                            }
                            section("Codex", icon: "terminal") {
                                Text(model.codex).font(.callout).foregroundStyle(.secondary)
                            }
                        }.padding(.horizontal, 10).padding(.bottom, 10)
                    }
                }
            } else {
                HStack(spacing: 7) {
                    Circle().fill(model.timerEnd != nil ? .orange : .green).frame(width: 7, height: 7)
                    Text(model.compactText).font(.system(size: 12, weight: .medium)).lineLimit(1)
                }.padding(.horizontal, 12)
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black, in: RoundedRectangle(cornerRadius: expanded ? 22 : 15))
        .overlay(RoundedRectangle(cornerRadius: expanded ? 22 : 15).strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
    }
}
