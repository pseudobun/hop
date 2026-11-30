import AppKit

/// The video-call service behind an event's join link, for its name and logo.
nonisolated enum CallService: String, Sendable, CaseIterable {
    case meet, zoom, teams, webex, facetime, whereby, jitsi, around

    init?(url: URL) {
        guard let host = url.host()?.lowercased() else { return nil }
        func on(_ domain: String) -> Bool { host == domain || host.hasSuffix("." + domain) }
        switch true {
        case on("meet.google.com"): self = .meet
        case on("zoom.us"): self = .zoom
        case on("teams.microsoft.com"), on("teams.live.com"): self = .teams
        case on("webex.com"): self = .webex
        case on("facetime.apple.com"): self = .facetime
        case on("whereby.com"): self = .whereby
        case on("meet.jit.si"): self = .jitsi
        case on("around.co"): self = .around
        default: return nil
        }
    }

    var name: String {
        switch self {
        case .meet: "Google Meet"
        case .zoom: "Zoom"
        case .teams: "Microsoft Teams"
        case .webex: "Webex"
        case .facetime: "FaceTime"
        case .whereby: "Whereby"
        case .jitsi: "Jitsi Meet"
        case .around: "Around"
        }
    }

    /// Words a location holds when it only names the call ("Microsoft Teams Meeting"): no place to map.
    static func namesCall(_ text: String) -> Bool {
        let t = text.lowercased()
        return ["teams meeting", "microsoft teams", "google meet", "zoom", "webex", "facetime", "whereby", "jitsi", "online", "virtual"]
            .contains { t.contains($0) }
    }
}

/// Call-service logos in their brand colours, drawn as vectors so they stay sharp at any size.
enum CallLogos {
    private static var cache: [CallService: NSImage] = [:]

    static func icon(_ service: CallService) -> ItemIcon { .image(image(service)) }

    static func image(_ service: CallService) -> NSImage {
        if let hit = cache[service] { return hit }
        let img = NSImage(size: NSSize(width: 24, height: 24), flipped: true) { rect in
            let u = rect.width / 24
            NSGraphicsContext.current?.cgContext.scaleBy(x: u, y: u)
            draw(service)
            return true
        }
        cache[service] = img
        return img
    }

    private static func hex(_ v: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat(v >> 16 & 0xFF) / 255, green: CGFloat(v >> 8 & 0xFF) / 255, blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }

    private static func fill(_ color: UInt32, _ rect: NSRect) {
        hex(color).setFill()
        rect.fill()
    }

    private static func polygon(_ points: [NSPoint], _ color: UInt32) {
        let p = NSBezierPath()
        p.move(to: points[0])
        points.dropFirst().forEach { p.line(to: $0) }
        p.close()
        hex(color).setFill()
        p.fill()
    }

    /// A rounded brand tile with a white camera, the shape most call apps use.
    private static func cameraTile(_ color: UInt32) {
        hex(color).setFill()
        NSBezierPath(roundedRect: NSRect(x: 1, y: 1, width: 22, height: 22), xRadius: 5.5, yRadius: 5.5).fill()
        NSColor.white.setFill()
        NSBezierPath(roundedRect: NSRect(x: 4.5, y: 8, width: 10, height: 8), xRadius: 2, yRadius: 2).fill()
        let lens = NSBezierPath()
        lens.move(to: NSPoint(x: 15.5, y: 11))
        lens.line(to: NSPoint(x: 19.5, y: 8.5))
        lens.line(to: NSPoint(x: 19.5, y: 15.5))
        lens.line(to: NSPoint(x: 15.5, y: 13))
        lens.close()
        lens.fill()
    }

    private static func letterTile(_ color: UInt32, _ letter: String) {
        hex(color).setFill()
        NSBezierPath(roundedRect: NSRect(x: 1, y: 1, width: 22, height: 22), xRadius: 5.5, yRadius: 5.5).fill()
        let text = NSAttributedString(string: letter, attributes: [
            .font: NSFont.systemFont(ofSize: 15, weight: .heavy), .foregroundColor: NSColor.white,
        ])
        let s = text.size()
        text.draw(at: NSPoint(x: 12 - s.width / 2, y: 12 - s.height / 2))
    }

    private static func draw(_ service: CallService) {
        switch service {
        case .meet:
            // Camera body in Google's four colours, lens in dark green.
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: NSRect(x: 1, y: 5, width: 15, height: 14), xRadius: 2.5, yRadius: 2.5).addClip()
            fill(0xFFFFFF, NSRect(x: 1, y: 5, width: 15, height: 14))
            fill(0xEA4335, NSRect(x: 1, y: 5, width: 5, height: 4.5))
            fill(0xFFBA00, NSRect(x: 6, y: 5, width: 10, height: 4.5))
            fill(0x2684FC, NSRect(x: 1, y: 9.5, width: 5, height: 5))
            fill(0x0066DA, NSRect(x: 1, y: 14.5, width: 5, height: 4.5))
            fill(0x00AC47, NSRect(x: 6, y: 14.5, width: 10, height: 4.5))
            fill(0x00AC47, NSRect(x: 11, y: 9.5, width: 5, height: 5))
            NSGraphicsContext.restoreGraphicsState()
            polygon([NSPoint(x: 16, y: 9.5), NSPoint(x: 23, y: 4.5), NSPoint(x: 23, y: 19.5), NSPoint(x: 16, y: 14.5)], 0x00832D)
        case .zoom: cameraTile(0x0B5CFF)
        case .teams: letterTile(0x5B5FC7, "T")
        case .webex: cameraTile(0x00A0D1)
        case .facetime: cameraTile(0x34C759)
        case .whereby: cameraTile(0x6E4BE8)
        case .jitsi: cameraTile(0x1D76BA)
        case .around: cameraTile(0xF2613F)
        }
    }
}
