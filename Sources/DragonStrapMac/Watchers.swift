import Foundation
import AppKit

// Anti-AFK: synthetic Space keypress to the Roblox process every few minutes
// (CGEvent.postToPid; needs no focus steal). Best effort without an
// Accessibility grant it simply does nothing.
enum AntiAfk {
    private static var lastSent = Date.distantPast
    private static var started = false

    static func start() {
        if started { return }
        started = true
        DispatchQueue.global(qos: .background).async {
            while true {
                Thread.sleep(forTimeInterval: 20)
                do {
                    if !AppConfig.load().antiAfk { continue }
                    if Date().timeIntervalSince(lastSent) < 4 * 60 { continue }
                    guard let app = Util.robloxRunningApps().first(where: { ($0.bundleIdentifier ?? "").hasPrefix("com.roblox.RobloxPlayer") }) else { continue }
                    let pid = app.processIdentifier
                    let src = CGEventSource(stateID: .hidSystemState)
                    if let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(49), keyDown: true) {
                        down.postToPid(pid)
                    }
                    if let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(49), keyDown: false) {
                        up.postToPid(pid)
                    }
                    lastSent = Date()
                    Log.info("antiafk", "sent keep-alive input")
                } catch { }
            }
        }
    }
}

// Join/friend activity: watches the client log for the joined place and polls
// friend presence, surfacing changes as toasts in Dragon Strap plus a small
// overlay card.
enum ActivityWatcher {
    private static var lastPlace: Int64 = 0
    private static var friendState: [Int64: (display: String, presence: Int64)] = [:]
    private static var friendCacheAt = Date.distantPast
    private static var started = false

    static func start() {
        if started { return }
        started = true
        DispatchQueue.global(qos: .background).async {
            while true {
                Thread.sleep(forTimeInterval: 15)
                do { try tick() } catch { }
            }
        }
    }

    private static func toast(_ message: String) {
        Log.info("activity", message)
        Events.push("activity/notify", true, message)
        OverlayToast.show(message)
    }

    private static func tick() throws {
        let cfg = AppConfig.load()
        if !cfg.joinNotify && !cfg.friendNotify { return }
        if cfg.joinNotify {
            let place = latestPlace()
            if place > 0 && place != lastPlace {
                lastPlace = place
                toast("Joined " + placeName(place))
            }
        }
        if cfg.friendNotify { tickFriends() }
    }

    private static func latestPlace() -> Int64 {
        let dir = AppPaths.robloxLogs
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: dir) else { return 0 }
        let files = items.filter { $0.hasSuffix(".log") }.sorted {
            let da = (try? FileManager.default.attributesOfItem(atPath: dir + "/" + $0)[.modificationDate] as? Date) ?? nil
            let db = (try? FileManager.default.attributesOfItem(atPath: dir + "/" + $1)[.modificationDate] as? Date) ?? nil
            return (da ?? .distantPast) > (db ?? .distantPast)
        }
        guard let latest = files.first, let data = FileManager.default.contents(atPath: dir + "/" + latest) else { return 0 }
        let text: String
        if data.count > 1024 * 1024 { text = String(data: data.suffix(1024 * 1024), encoding: .utf8) ?? "" }
        else { text = String(data: data, encoding: .utf8) ?? "" }
        let rx = try! NSRegularExpression(pattern: #"(?:placeIds?=|Joining game\s+)(\d{4,})"#, options: [.caseInsensitive])
        var found: Int64 = 0
        for m in rx.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            if let r = Range(m.range(at: 1), in: text), let pid = Int64(text[r]) { found = pid }
        }
        return found
    }

    private static func placeName(_ placeId: Int64) -> String {
        let cookie = AccountsService.bestCookie()
        if let details = try? Net.getJSON(url: "https://games.roblox.com/v1/games/multiget-place-details?placeIds=\(placeId)", cookie: cookie) as? [Any],
           let first = details.first as? JD {
            let n = jstr(first, "name")
            if !n.isEmpty { return n }
        }
        return "place \(placeId)"
    }

    private static func tickFriends() {
        let cookie = AccountsService.bestCookie()
        if cookie.isEmpty { return }
        if Date().timeIntervalSince(friendCacheAt) > 600 || friendState.isEmpty {
            friendState.removeAll()
            let friends = SocialService.friends()
            friendCacheAt = Date()
            for f in (friends["items"] as? [Any]) ?? [] {
                let o = jdict(f)
                let id = jlong(o, "id")
                if id > 0 { friendState[id] = (jstr(o, "displayName"), jbool(o, "online") ? 2 : 0) }
            }
            if friendState.isEmpty { return }
        }
        let ids = Array(friendState.keys.prefix(100))
        let bodyObj: JD = ["userIds": ids.map { NSNumber(value: $0) }]
        guard let body = try? JSONSerialization.data(withJSONObject: bodyObj),
              let pres = try? Net.getJSON(url: "https://presence.roblox.com/v1/presence/users", cookie: cookie, method: "POST", body: String(data: body, encoding: .utf8)) as? JD else { return }
        for p in (pres["userPresences"] as? [Any]) ?? [] {
            let o = jdict(p)
            let id = jlong(o, "userId")
            guard let state = friendState[id] else { continue }
            let type = jlong(o, "userPresenceType")
            let wasInGame = state.presence == 2 || state.presence == 3
            let nowInGame = type == 2 || type == 3
            if !wasInGame && nowInGame {
                let placeId = jlong(o, "placeId")
                toast(placeId > 0 ? "\(state.display) started playing \(placeName(placeId))" : "\(state.display) started playing")
            }
            friendState[id] = (state.display, type)
        }
    }
}

enum OverlayToast {
    private static var panel: NSPanel?
    private static var label: NSTextField?
    private static var hideWork: DispatchWorkItem?

    static func show(_ text: String) {
        DispatchQueue.main.async {
            if panel == nil {
                let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 340, height: 62),
                                styleMask: [.borderless, .nonactivatingPanel],
                                backing: .buffered, defer: false)
                p.level = .floating
                p.backgroundColor = NSColor(calibratedRed: 20.0/255, green: 16.0/255, blue: 10.0/255, alpha: 0.95)
                p.isOpaque = false
                p.hasShadow = true
                p.isMovableByWindowBackground = false
                let l = NSTextField(labelWithString: "")
                l.frame = NSRect(x: 14, y: 0, width: 312, height: 62)
                l.textColor = NSColor(calibratedRed: 240.0/255, green: 233.0/255, blue: 218.0/255, alpha: 1)
                l.font = NSFont.systemFont(ofSize: 13)
                l.alignment = .left
                l.maximumNumberOfLines = 2
                l.lineBreakMode = .byTruncatingTail
                p.contentView?.addSubview(l)
                panel = p
                label = l
            }
            guard let p = panel, let l = label, let screen = NSScreen.main else { return }
            let area = screen.visibleFrame
            p.setFrameOrigin(NSPoint(x: area.maxX - p.frame.width - 14, y: area.minY + 14))
            l.stringValue = text
            p.orderFrontRegardless()
            hideWork?.cancel()
            let work = DispatchWorkItem { [weak p] in p?.orderOut(nil) }
            hideWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 4.5, execute: work)
        }
    }
}
