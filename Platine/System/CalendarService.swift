import AppKit
import EventKit
import Combine

/// Prochains événements du Calendrier (aujourd'hui et demain) pour l'onglet Agenda de l'île.
final class CalendarService: ObservableObject {
    static let shared = CalendarService()

    struct Item: Identifiable, Equatable {
        let id: String
        let title: String
        let start: Date
        let end: Date
        let isAllDay: Bool
        let color: NSColor
    }

    @Published private(set) var items: [Item] = []
    @Published private(set) var status: EKAuthorizationStatus = EKEventStore.authorizationStatus(for: .event)

    private let store = EKEventStore()
    private var timer: Timer?
    private var cancellables = Set<AnyCancellable>()

    var isAuthorized: Bool { status == .fullAccess }

    func start() {
        Prefs.shared.$calendarEnabled
            .removeDuplicates()
            .receive(on: RunLoop.main)
            .sink { [weak self] enabled in
                guard let self else { return }
                if enabled { self.requestAccessIfNeeded() } else { self.items = [] }
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .debounce(for: .seconds(1), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
        timer = Timer.scheduledTimer(withTimeInterval: 10 * 60, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 60
    }

    func requestAccessIfNeeded() {
        status = EKEventStore.authorizationStatus(for: .event)
        guard status == .notDetermined else { refresh(); return }
        store.requestFullAccessToEvents { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.status = EKEventStore.authorizationStatus(for: .event)
                Diagnostics.log("Calendrier : autorisation \(self?.isAuthorized == true ? "accordée" : "refusée")", key: "calendar")
                self?.refresh()
            }
        }
    }

    func refresh() {
        status = EKEventStore.authorizationStatus(for: .event)
        guard Prefs.shared.calendarEnabled, isAuthorized else { items = []; return }
        let now = Date()
        let cal = Calendar.current
        let end = cal.date(byAdding: .day, value: 2, to: cal.startOfDay(for: now)) ?? now.addingTimeInterval(172_800)
        let predicate = store.predicateForEvents(withStart: now, end: end, calendars: nil)
        let events = store.events(matching: predicate)
            .filter { $0.endDate > now }
            .sorted { ($0.isAllDay ? 0 : 1, $0.startDate) < ($1.isAllDay ? 0 : 1, $1.startDate) }
            .prefix(4)
        items = events.map {
            Item(id: $0.eventIdentifier ?? UUID().uuidString, title: $0.title ?? String(localized: "Sans titre"),
                 start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay,
                 color: $0.calendar?.color ?? .systemBlue)
        }
        Diagnostics.log("Calendrier : \(items.count) événement(s) à venir", key: "calendar-items")
    }
}
