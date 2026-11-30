import AppKit
import MapKit

/// The Calendar mode's detail pane: the selected event's time, call, place on a map,
/// people and notes. One view, refilled as the selection moves.
final class EventPreviewView: NSView {
    private let stack = NSStackView()
    private let calendarDot = NSView()
    private let calendarLabel = NSTextField(labelWithString: "")
    private let titleLabel = NSTextField(wrappingLabelWithString: "")
    private let whenLabel = NSTextField(labelWithString: "")
    private let callRow = DetailRow()
    private let placeRow = DetailRow()
    private let map = NSImageView()
    private let peopleRow = DetailRow()
    private let notesLabel = NSTextField(wrappingLabelWithString: "")
    private var mapHeight: NSLayoutConstraint!
    private(set) var event: CalendarEvent?
    /// The map wanted now; a snapshot for an earlier event is dropped when it arrives.
    private var mapToken = 0
    private let rule = NSView()

    static let mapSize = NSSize(width: 304, height: 136)

    override init(frame: NSRect) {
        super.init(frame: frame)
        rule.wantsLayer = true
        calendarDot.wantsLayer = true
        calendarDot.layer?.cornerRadius = 4
        calendarLabel.font = Theme.meta
        calendarLabel.textColor = Theme.mutedForeground
        calendarLabel.lineBreakMode = .byTruncatingTail
        let calendarLine = NSStackView(views: [calendarDot, calendarLabel])
        calendarLine.spacing = 6
        titleLabel.font = Theme.heading(17, 600)
        titleLabel.maximumNumberOfLines = 3
        titleLabel.lineBreakMode = .byTruncatingTail
        whenLabel.font = Theme.body
        whenLabel.lineBreakMode = .byTruncatingTail
        map.wantsLayer = true
        map.layer?.cornerRadius = 8
        map.layer?.masksToBounds = true
        map.imageScaling = .scaleAxesIndependently
        notesLabel.font = Theme.meta
        notesLabel.maximumNumberOfLines = 7
        notesLabel.lineBreakMode = .byTruncatingTail

        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 18, bottom: 14, right: 18)
        for v in [calendarLine, titleLabel, whenLabel, callRow, placeRow, map, peopleRow, notesLabel] as [NSView] {
            stack.addArrangedSubview(v)
        }
        stack.setCustomSpacing(4, after: calendarLine)
        stack.setCustomSpacing(4, after: titleLabel)
        stack.setCustomSpacing(14, after: whenLabel)
        for v in [rule, stack] {
            v.translatesAutoresizingMaskIntoConstraints = false
            addSubview(v)
        }
        mapHeight = map.heightAnchor.constraint(equalToConstant: Self.mapSize.height)
        NSLayoutConstraint.activate([
            rule.leadingAnchor.constraint(equalTo: leadingAnchor),
            rule.topAnchor.constraint(equalTo: topAnchor),
            rule.bottomAnchor.constraint(equalTo: bottomAnchor),
            rule.widthAnchor.constraint(equalToConstant: 1),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            calendarDot.widthAnchor.constraint(equalToConstant: 8),
            calendarDot.heightAnchor.constraint(equalToConstant: 8),
            map.widthAnchor.constraint(equalToConstant: Self.mapSize.width),
            mapHeight,
        ])
        for v in [titleLabel, whenLabel, callRow, placeRow, peopleRow, notesLabel] as [NSView] {
            v.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -36).isActive = true
        }
        // Notes give way first when the pane runs out of room.
        notesLabel.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ e: CalendarEvent, now: Date = Date()) {
        // Colours are read here so a theme change shows on the next event.
        rule.layer?.backgroundColor = Theme.border.cgColor
        titleLabel.textColor = Theme.foreground
        whenLabel.textColor = Theme.foreground
        notesLabel.textColor = Theme.mutedForeground
        guard e != event else { return }
        event = e
        calendarDot.layer?.backgroundColor = CalendarItems.color(e).cgColor
        calendarLabel.stringValue = e.isBirthday ? "Birthday" : e.calendar
        titleLabel.stringValue = e.isBirthday ? CalendarEvents.birthdayName(e.title) : e.title
        whenLabel.stringValue = CalendarItems.when(e, now: now)

        if let url = e.joinURL {
            let service = e.callService
            callRow.set(image: service.map(CallLogos.image) ?? Self.symbol("video.fill"),
                        text: service?.name ?? "Video call", detail: url.host() ?? "")
        }
        callRow.isHidden = e.joinURL == nil

        let place = e.place
        placeRow.set(image: Self.symbol("mappin.and.ellipse"), text: place, detail: "", lines: 3)
        placeRow.isHidden = place.isEmpty

        let people = ([e.organizer].compactMap { $0 } + (e.attendees ?? [])).uniqued()
        if !people.isEmpty {
            let shown = people.prefix(4).joined(separator: ", ")
            peopleRow.set(image: Self.symbol("person.2.fill"), text: shown,
                          detail: people.count > 4 ? "+\(people.count - 4) more" : "", lines: 2)
        }
        peopleRow.isHidden = people.isEmpty

        let notes = CalendarEvents.readableNotes(e.notes ?? "")
        notesLabel.stringValue = notes
        notesLabel.isHidden = notes.isEmpty

        map.isHidden = true
        map.image = nil
        mapToken += 1
        let token = mapToken
        guard EventMaps.isMappable(e) else { return }
        Task { [weak self] in
            guard let image = await EventMaps.snapshot(for: e, size: Self.mapSize),
                  let self, self.mapToken == token else { return }
            self.map.image = image
            self.map.isHidden = false
        }
    }

    private static func symbol(_ name: String) -> NSImage {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 12, weight: .medium)) ?? NSImage()
    }
}

/// An icon and a line of text with an optional muted detail after it.
private final class DetailRow: NSStackView {
    private let icon = NSImageView()
    private let label = NSTextField(wrappingLabelWithString: "")

    init() {
        super.init(frame: .zero)
        orientation = .horizontal
        alignment = .top
        spacing = 8
        icon.imageScaling = .scaleProportionallyUpOrDown
        label.font = Theme.meta
        label.lineBreakMode = .byTruncatingTail
        label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        addArrangedSubview(icon)
        addArrangedSubview(label)
        NSLayoutConstraint.activate([
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func set(image: NSImage, text: String, detail: String, lines: Int = 1) {
        icon.image = image
        icon.contentTintColor = image.isTemplate ? Theme.mutedForeground : nil
        label.maximumNumberOfLines = lines
        let s = NSMutableAttributedString(string: text, attributes: [.font: Theme.meta, .foregroundColor: Theme.foreground])
        if !detail.isEmpty {
            s.append(NSAttributedString(string: "  " + detail, attributes: [.font: Theme.meta, .foregroundColor: Theme.mutedForeground]))
        }
        label.attributedStringValue = s
    }
}

/// Where an event takes place, as a small map. Places found by search are kept for the
/// session; snapshots by event, place and theme.
enum EventMaps {
    private static var coordinates: [String: CLLocationCoordinate2D?] = [:]
    private static let images: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 24
        return c
    }()

    /// A place someone could go to: pinned coordinates, or a location that is more than a call.
    static func isMappable(_ e: CalendarEvent) -> Bool {
        if e.latitude != nil, e.longitude != nil { return true }
        let place = e.place
        return place.count >= 3 && !CallService.namesCall(place)
    }

    static func coordinate(for e: CalendarEvent) async -> CLLocationCoordinate2D? {
        if let lat = e.latitude, let lon = e.longitude { return CLLocationCoordinate2D(latitude: lat, longitude: lon) }
        let place = e.place
        if let known = coordinates[place] { return known }
        let request = MKLocalSearch.Request()
        request.naturalLanguageQuery = place
        request.resultTypes = [.address, .pointOfInterest]
        let found = (try? await MKLocalSearch(request: request).start())?.mapItems.first?.location.coordinate
        coordinates[place] = found
        return found
    }

    static func snapshot(for e: CalendarEvent, size: NSSize) async -> NSImage? {
        let key = "\(e.id)|\(e.place)|\(Theme.isLight)" as NSString
        if let hit = images.object(forKey: key) { return hit }
        guard let c = await coordinate(for: e) else { return nil }
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: c, latitudinalMeters: 700, longitudinalMeters: 700)
        options.size = size
        options.appearance = Theme.appearance
        options.pointOfInterestFilter = .includingAll
        guard let snap = try? await MKMapSnapshotter(options: options).start() else { return nil }
        let pin = snap.point(for: c)
        let tint = CalendarItems.color(e)
        let image = NSImage(size: size, flipped: false) { rect in
            snap.image.draw(in: rect)
            let dot = NSRect(x: pin.x - 7, y: pin.y - 7, width: 14, height: 14)
            NSColor.white.setFill()
            NSBezierPath(ovalIn: dot.insetBy(dx: -2, dy: -2)).fill()
            tint.setFill()
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
        images.setObject(image, forKey: key)
        return image
    }

    /// Maps at the event's place.
    static func open(_ e: CalendarEvent) {
        var q = URLComponents(string: "maps://")!
        if let lat = e.latitude, let lon = e.longitude {
            q.queryItems = [URLQueryItem(name: "ll", value: "\(lat),\(lon)"), URLQueryItem(name: "q", value: e.place.isEmpty ? e.title : e.place)]
        } else {
            q.queryItems = [URLQueryItem(name: "q", value: e.place)]
        }
        if let url = q.url { NSWorkspace.shared.open(url) }
    }
}

private extension Array where Element == String {
    func uniqued() -> [String] {
        var seen = Set<String>()
        return filter { seen.insert($0.lowercased()).inserted }
    }
}
