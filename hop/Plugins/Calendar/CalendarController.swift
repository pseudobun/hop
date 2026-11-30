import AppKit
import EventKit

/// Keeps the next few days of events at hand so root search can show what's coming
/// without waiting on EventKit. There is no polling: events are re-read when EventKit says
/// they changed, when the day changes, on return from sleep or a locked screen, and when
/// the launcher opens a while after the last read. Relative times ("in 12 min") are worked
/// out when rows are built, so they need no refresh.
final class CalendarController {
    private let settings: AppSettings
    private var config: HopConfig.CalendarSettings { settings.data.calendar }
    private(set) var events: [CalendarEvent] = []
    private var observers: [NSObjectProtocol] = []
    private var loading = false
    /// A change came in during a read; read again when it is done.
    private var again = false
    private(set) var lastRefresh = Date.distantPast
    /// The next days' events for `hop events`: a CLI run from a terminal has no Calendar
    /// access of its own (macOS asks about the terminal, not hop).
    static let cache = JSONStore<[CalendarEvent]>(url: AppPaths.file("events.json"))
    /// Last known Calendar access; nil until checked. Never checked on the main thread.
    private(set) var access: EKAuthorizationStatus?
    private var lastAccessCheck = Date.distantPast
    /// The cached events changed.
    var onChange: (() -> Void)?

    /// Opening the launcher re-reads events older than this.
    nonisolated static let showRefreshAge: TimeInterval = 60

    /// Screen locked or asleep: changes wait until return, then one read catches up.
    var isPaused = false {
        didSet {
            if oldValue && !isPaused { recheckAccess() }
        }
    }

    init(settings: AppSettings) { self.settings = settings }

    func apply(_ config: HopConfig.CalendarSettings) {
        guard config.enabled else {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers = []
            events = []
            return
        }
        if observers.isEmpty {
            // Day change also covers midnight passing while asleep (it is posted on wake).
            for name in [Notification.Name.EKEventStoreChanged, .NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange] {
                observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.changed() }
                })
            }
        }
        Task {
            // Asked once, at the first launch with the feature on.
            if await checkAccess() == .notDetermined { _ = await requestAccess() }
            refresh()
        }
    }

    @discardableResult
    func checkAccess() async -> EKAuthorizationStatus {
        lastAccessCheck = Date()
        let status = await CalendarEvents.status()
        access = status
        return status
    }

    /// Shows the macOS prompt; true when granted.
    func requestAccess() async -> Bool {
        let granted = await CalendarEvents.requestAccess()
        access = granted ? .fullAccess : .denied
        return granted
    }

    /// Access may have been granted in System Settings meanwhile.
    private func recheckAccess() {
        Task {
            await checkAccess()
            refresh()
        }
    }

    /// The launcher is about to show: catch up if nothing was read for a while.
    func launcherWillShow(now: Date = Date()) {
        guard access == .fullAccess else {
            if Self.isStale(lastRefresh: lastAccessCheck, now: now) { recheckAccess() }
            return
        }
        guard Self.isStale(lastRefresh: lastRefresh, now: now) else { return }
        refresh()
    }

    nonisolated static func isStale(lastRefresh: Date, now: Date) -> Bool {
        now.timeIntervalSince(lastRefresh) >= showRefreshAge || now < lastRefresh
    }

    private func changed() {
        if !isPaused { refresh() }
    }

    /// Re-reads events; await the task to know they are in.
    @discardableResult
    func refresh() -> Task<Void, Never>? {
        guard config.enabled, access == .fullAccess else { return nil }
        guard !loading else {
            again = true
            return nil
        }
        loading = true
        let now = Date()
        lastRefresh = now
        let start = Calendar.current.startOfDay(for: now)
        let end = start.addingTimeInterval(Double(max(2, config.days + 1)) * 86400)
        let ignored = Set(config.ignoreCalendars)
        return Task {
            let fresh = await CalendarEvents.events(from: start, to: end, ignoring: ignored)
            loading = false
            if fresh != events {
                events = fresh
                Self.cache.save(fresh)
                onChange?()
            }
            if again {
                again = false
                refresh()
            }
        }
    }

    #if DEBUG
    /// Fake all-day birthdays, so the Upcoming rows can be looked at without contacts.
    func debugBirthdays(today: [String], tomorrow: [String]) {
        let start = Calendar.current.startOfDay(for: Date())
        let make = { (name: String, day: Double) in
            CalendarEvent(id: "debug.\(name)", title: "\(name)’s Birthday", start: start.addingTimeInterval(day * 86400),
                          end: start.addingTimeInterval((day + 1) * 86400), isAllDay: true, isBirthday: true,
                          calendar: "Birthdays", color: [], location: "", joinURL: nil)
        }
        debugEvents = today.map { make($0, 0) } + tomorrow.map { make($0, 1) }
    }

    private var debugEvents: [CalendarEvent] = []

    /// Made-up events with calls, places and notes, for looking at rows and the preview without Calendar access.
    private(set) var debugSamples = false

    func debugSampleEvents() {
        debugSamples = true
        let now = Date()
        let at = { (minutes: Double) in now.addingTimeInterval(minutes * 60) }
        events = [
            CalendarEvent(id: "debug.meet", title: "Weekly sync", start: at(-10), end: at(20), isAllDay: false, isBirthday: false,
                          calendar: "Work", color: [0.26, 0.52, 0.96], location: "", joinURL: URL(string: "https://meet.google.com/abc-defg-hij"),
                          notes: "<p>Agenda:<br>1. Roadmap &amp; hiring</p>", organizer: "Ana Novak", attendees: ["Bor Kos", "Cene Zupan", "Dora Kralj", "Eva Horvat", "Filip Golob"]),
            CalendarEvent(id: "debug.zoom", title: "Investor call", start: at(45), end: at(105), isAllDay: false, isBirthday: false,
                          calendar: "Lutra", color: [0.6, 0.4, 0.9], location: "https://us02web.zoom.us/j/123", joinURL: URL(string: "https://us02web.zoom.us/j/123")),
            CalendarEvent(id: "debug.teams", title: "Faculty board", start: at(150), end: at(210), isAllDay: false, isBirthday: false,
                          calendar: "UM", color: [0.9, 0.5, 0.2], location: "Microsoft Teams Meeting",
                          joinURL: URL(string: "https://teams.microsoft.com/l/meetup-join/19%3ameeting"), notes: "________________\nJoin on your computer"),
            CalendarEvent(id: "debug.place", title: "Lunch with Bor", start: at(240), end: at(300), isAllDay: false, isBirthday: false,
                          calendar: "Personal", color: [0.2, 0.75, 0.45], location: "Prešernov trg, Ljubljana", joinURL: nil,
                          latitude: 46.0514, longitude: 14.5060),
        ]
        onChange?()
    }
    #endif

    /// Root's "Upcoming" rows: events running now or starting soon, then today's and tomorrow's birthdays.
    func upcomingItems(now: Date = Date()) -> [Item] {
        guard config.enabled else { return [] }
        var events = events
        #if DEBUG
        events += debugEvents
        #endif
        let days = config.days, sensitivity = settings.data.general.sensitivity
        let details = { [unowned self] (id: String) -> Mode in
            CalendarMode(controller: self, days: days, sensitivity: sensitivity, selecting: id)
        }
        var items = CalendarEvents.soon(events, now: now, minutes: config.soonMinutes).prefix(3)
            .map { CalendarItems.event($0, now: now, details: details) }
        if config.birthdays {
            let b = CalendarEvents.birthdays(events, now: now)
            items += b.today.map { CalendarItems.birthday($0, today: true) }
            items += b.tomorrow.map { CalendarItems.birthday($0, today: false) }
        }
        return items
    }
}

/// Rows for events, shared by root and the Calendar mode.
enum CalendarItems {
    static func color(_ e: CalendarEvent) -> NSColor {
        e.color.count == 3 ? NSColor(srgbRed: e.color[0], green: e.color[1], blue: e.color[2], alpha: 1) : Palette.calendar
    }

    /// `details`: the Calendar list with this event selected, for rows outside it (root).
    static func event(_ e: CalendarEvent, now: Date, showDay: Bool = false, details: ((String) -> Mode)? = nil) -> Item {
        let ongoing = e.isOngoing(at: now)
        let service = e.callService
        var detail = [CalendarEvents.timeRange(e), e.place, e.calendar]
        if e.joinURL != nil, e.place.isEmpty || CallService.namesCall(e.place) { detail[1] = service?.name ?? "Video call" }
        if showDay { detail.insert(day(e.start, now: now), at: 0) }
        let soon = !e.isAllDay && e.start > now && e.start.timeIntervalSince(now) < 2 * 3600
        let chip: Chip? = ongoing && !e.isAllDay ? Chip(text: "Now", tone: .good)
            : soon ? Chip(text: CalendarEvents.relative(e, now: now), tone: .info) : nil
        let icon: ItemIcon = if let service { CallLogos.icon(service) }
            else { .tile(e.joinURL == nil ? (e.place.isEmpty ? "calendar" : "mappin.and.ellipse") : "video.fill", color(e)) }
        let id = itemID(e)
        var list = actions(e)
        if let details {
            list.append(Action(title: "Show Details", symbol: "info.circle", shortcut: .cmd("i")) { .push(details(id)) })
        }
        return Item(id: id, title: e.title,
                    subtitle: detail.filter { !$0.isEmpty }.joined(separator: " · "),
                    icon: icon, accessory: e.joinURL == nil ? nil : "Join",
                    actions: list, tracksFrecency: false, chip: chip)
    }

    static func itemID(_ e: CalendarEvent) -> String { "calendar.\(e.id).\(e.start.timeIntervalSince1970)" }

    /// One person's birthday, e.g. "Ana Novak" · Birthday today.
    static func birthday(_ e: CalendarEvent, today: Bool) -> Item {
        Item(id: "calendar.birthday.\(e.id).\(e.start.timeIntervalSince1970)", title: CalendarEvents.birthdayName(e.title),
             subtitle: today ? "Birthday today" : "Birthday tomorrow", icon: .emoji("🎂"),
             actions: [Action(title: "Open in Calendar", symbol: "calendar") {
                 open(e)
                 return .dismiss
             }], tracksFrecency: false,
             chip: Chip(text: today ? "Today" : "Tomorrow", tone: today ? .good : .info))
    }

    private static func actions(_ e: CalendarEvent) -> [Action] {
        var list: [Action] = []
        if let url = e.joinURL {
            list.append(Action(title: "Join Call", symbol: "video") {
                NSWorkspace.shared.open(url)
                return .dismiss
            })
        }
        list.append(Action(title: "Open in Calendar", symbol: "calendar", shortcut: e.joinURL == nil ? nil : .ret(.command)) {
            open(e)
            return .dismiss
        })
        if EventMaps.isMappable(e) {
            list.append(Action(title: "Open in Maps", symbol: "map", shortcut: .cmd("o")) {
                EventMaps.open(e)
                return .dismiss
            })
        }
        if let url = e.joinURL {
            list.append(Action(title: "Copy Call Link", shortcut: .cmd("c")) {
                Pasteboard.copy(url.absoluteString)
                return .dismissWithHUD("Copied call link")
            })
        }
        if !e.place.isEmpty {
            list.append(Action(title: "Copy Location", symbol: "mappin", shortcut: .cmd("l", .shift)) {
                Pasteboard.copy(e.place)
                return .dismissWithHUD("Copied location")
            })
        }
        return list
    }

    /// Calendar.app at the event's day; `ical://ekevent/` selects the event itself.
    static func open(_ e: CalendarEvent) {
        let id = e.id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? e.id
        if let url = URL(string: "ical://ekevent/\(id)?method=show&options=more"), NSWorkspace.shared.open(url) { return }
        if let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    /// "Today · 10:30–11:00 · 30 min", "Friday · All day", "Today – Sunday · All day".
    static func when(_ e: CalendarEvent, now: Date, calendar: Calendar = .current) -> String {
        let start = day(e.start, now: now, calendar: calendar)
        if e.isAllDay {
            let last = e.end.addingTimeInterval(-1)
            let span = calendar.isDate(last, inSameDayAs: e.start) ? start : "\(start) – \(day(last, now: now, calendar: calendar))"
            return "\(span) · All day"
        }
        let minutes = Int(e.end.timeIntervalSince(e.start) / 60)
        let length = minutes < 60 ? "\(minutes) min" : minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
        return "\(start) · \(CalendarEvents.timeRange(e)) · \(length)"
    }

    /// "Today", "Tomorrow", "Friday", "3 Nov".
    static func day(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let t = calendar.date(byAdding: .day, value: 1, to: now), calendar.isDate(date, inSameDayAs: t) { return "Tomorrow" }
        let f = DateFormatter()
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        f.setLocalizedDateFormatFromTemplate(days > 0 && days < 7 ? "EEEE" : "d MMM")
        return f.string(from: date)
    }
}

/// Root command and the "Calendar" sub-mode.
enum CalendarCommands {
    static func items(_ services: Services) -> [Item] {
        let config = services.settings.data.calendar
        guard config.enabled, let calendar = services.calendar else { return [] }
        return [
            Item(id: "calendar.upcoming", title: "Calendar", subtitle: "Upcoming events and birthdays, join calls",
                 aliases: ["events", "meetings", "agenda", "koledar"], icon: .tile("calendar", Palette.calendar), accessory: "Command",
                 actions: [Action(title: "Show Upcoming Events", symbol: "calendar") {
                     .push(CalendarMode(controller: calendar, days: config.days, sensitivity: services.settings.data.general.sensitivity))
                 }], pushesMode: true),
        ]
    }
}

final class CalendarMode: Mode {
    let title: String? = "Calendar"
    let tint: NSColor? = Palette.calendar
    let placeholder = "Search events…"
    private let controller: CalendarController
    private let days: Int
    private let sensitivity: Sensitivity
    private weak var context: LauncherContext?
    private var denied = false
    let initialSelectionID: String?
    /// The events behind the rows on screen, by item id.
    private var shown: [String: CalendarEvent] = [:]
    private lazy var previewView = EventPreviewView()

    init(controller: CalendarController, days: Int, sensitivity: Sensitivity, selecting id: String? = nil) {
        self.controller = controller
        self.days = days
        self.sensitivity = sensitivity
        initialSelectionID = id
    }

    func preview(for item: Item?) -> NSView? {
        guard let item, let e = shown[item.id] else { return nil }
        previewView.show(e)
        return previewView
    }

    func didEnter(_ context: LauncherContext) {
        self.context = context
        #if DEBUG
        if controller.debugSamples { return }
        #endif
        Task {
            let status = await controller.checkAccess()
            if status != .fullAccess {
                guard status == .notDetermined else {
                    denied = true
                    return context.reload()
                }
                context.suppressAutoHide = true
                let granted = await controller.requestAccess()
                context.suppressAutoHide = false
                denied = !granted
            }
            await controller.refresh()?.value
            self.context?.reload()
        }
    }

    func sections(for query: String) -> [ResultSection] {
        if denied {
            return [ResultSection(title: nil, items: [Item(
                id: "calendar.access", title: "Allow Calendar Access", subtitle: "hop shows upcoming events and birthdays",
                icon: .tile("calendar", Theme.warn), accessory: "System Settings",
                actions: [Action(title: "Open System Settings", symbol: "gearshape") {
                    NSWorkspace.shared.open(Permission.calendar.settingsURL)
                    return .dismiss
                }], tracksFrecency: false)])]
        }
        let now = Date()
        let end = Calendar.current.startOfDay(for: now).addingTimeInterval(Double(days + 1) * 86400)
        var list = controller.events.filter { $0.end > now && $0.start < end }
        shown = Dictionary(list.map { (CalendarItems.itemID($0), $0) }, uniquingKeysWith: { a, _ in a })
        if !query.isEmpty {
            let cands = list.map { RankCandidate(id: $0.id, title: $0.title, subtitle: "\($0.calendar) \($0.location)", typeWeight: 1) }
            let items = RootRanker.rank(cands, query: SearchQuery(query), sensitivity: sensitivity)
                .map { CalendarItems.event(list[$0], now: now, showDay: true) }
            return [ResultSection(title: "Events", items: items)]
        }
        if list.isEmpty {
            return [ResultSection(title: nil, items: [Item(
                id: "calendar.none", title: "Nothing in the next \(days) days", icon: .symbol("calendar"),
                actions: [], tracksFrecency: false)])]
        }
        // Day sections, all-day events and birthdays first.
        list.sort { ($0.start < now ? now : $0.start, $0.isAllDay ? 0 : 1) < ($1.start < now ? now : $1.start, $1.isAllDay ? 0 : 1) }
        var sections: [ResultSection] = []
        let cal = Calendar.current
        for (_, group) in Dictionary(grouping: list, by: { cal.startOfDay(for: max($0.start, now)) }).sorted(by: { $0.key < $1.key }) {
            let ordered = group.sorted { ($0.isAllDay ? 0 : 1, $0.start) < ($1.isAllDay ? 0 : 1, $1.start) }
            let items = ordered.map { e in
                e.isBirthday ? CalendarItems.birthday(e, today: true).with(id: CalendarItems.itemID(e), subtitle: "Birthday")
                    : CalendarItems.event(e, now: now)
            }
            sections.append(ResultSection(title: CalendarItems.day(max(group[0].start, now), now: now), items: items))
        }
        return sections
    }
}

private extension Item {
    func with(id: String, subtitle: String) -> Item {
        Item(id: id, title: title, subtitle: subtitle, icon: icon, actions: actions, tracksFrecency: false)
    }
}
