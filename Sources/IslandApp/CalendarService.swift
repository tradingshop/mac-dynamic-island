import EventKit
import Foundation

struct CalendarEntry: Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let calendarName: String
}

final class CalendarService {
    private let store = EKEventStore()

    var hasAccess: Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) { return status == .fullAccess }
        return status == .authorized
    }

    func requestAccess(completion: @escaping (Bool) -> Void) {
        if #available(macOS 14.0, *) {
            store.requestFullAccessToEvents { granted, _ in
                DispatchQueue.main.async { completion(granted) }
            }
        } else {
            store.requestAccess(to: .event) { granted, _ in
                DispatchQueue.main.async { completion(granted) }
            }
        }
    }

    func entries(now: Date = Date()) -> (today: [CalendarEntry], upcoming: [CalendarEntry]) {
        guard hasAccess else { return ([], []) }
        let calendar = Calendar.current
        let start = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: start),
              let end = calendar.date(byAdding: .day, value: 7, to: start) else { return ([], []) }
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let events = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
        let items = events.compactMap { event -> CalendarEntry? in
            guard let start = event.startDate, let end = event.endDate else { return nil }
            return CalendarEntry(id: "\(event.eventIdentifier ?? UUID().uuidString)-\(start.timeIntervalSince1970)",
                                 title: event.title ?? "Без названия", start: start, end: end,
                                 allDay: event.isAllDay, calendarName: event.calendar?.title ?? "Календарь")
        }
        return (items.filter { $0.start < tomorrow && $0.end > start },
                Array(items.filter { $0.end > now }.prefix(5)))
    }
}
