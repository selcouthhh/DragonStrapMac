import Foundation
import AppKit

enum Launcher {
    static func launch(_ cfg: AppConfig) throws -> JD {
        guard let version = RobloxEnv.selected(cfg) else { throw fail("No Roblox installation found yet.") }
        if !FileManager.default.fileExists(atPath: version.playerExe) {
            throw fail("RobloxPlayer is missing from the selected version.")
        }
        Log.info("launch", "==== launch ====")
        Log.info("launch", "selected \(version.label) at \(version.path)")
        Util.runShell(cfg.preLaunchCmd)

        let running = Util.robloxRunning()
        var copied = 0
        var flagsApplied = false
        var flagCount = 0
        var issues: [String] = []

        if running {
            Log.info("launch", "Roblox is running; overlay and flags skipped for this client")
        } else if cfg.modsTarget == "studio" {
            Log.info("launch", "mods target is Studio only; skipping Player overlay/flags")
        } else {
            _ = AccountsService.applyActiveToMainCookie()
            do {
                let result = Overlay.applyMods(cfg, version)
                copied = result.copied
                issues.append(contentsOf: result.issues)
            } catch {
                issues.append("Overlay: \(error.localizedDescription)")
                Log.warn("overlay", error.localizedDescription)
            }
            flagCount = FlagsService.loadRaw().count
            if flagCount > 0 {
                flagsApplied = FlagsService.applyToVersion(version)
                Log.info("launch", flagsApplied ? "wrote \(flagCount) flags to \(FlagsService.clientTargetPath(version))" : "flags saved, but the client settings file could not be written")
            } else {
                Log.info("launch", "no saved flags to write")
            }
            if cfg.modOn("cursorChanger") && cfg.cursorStyle != "default" && (cfg.cursorLock || cfg.cursorCenter) {
                Log.info("cursor", "cursor lock/center is a Windows-only helper; on macOS the cursor skin still applies at launch")
            }
        }

        let pid = try openBundle(version.path, uri: nil, hide: cfg.launchMinimized)
        Log.info("launch", "started pid \(pid) from \(version.path)")
        Util.runShell(cfg.postLaunchCmd)
        return ["launched": true, "version": version.label, "files": copied, "flagCount": flagCount,
                "flagsApplied": flagsApplied, "clientWasRunning": running, "issues": issues]
    }

    /// Opens an .app bundle via LaunchServices (the reliable path for the
    /// browser-link URI form). Returns the pid, 0 when unknown yet.
    @discardableResult
    static func openBundle(_ bundlePath: String, uri: String?, hide: Bool = false) throws -> Int {
        let bundleURL = URL(fileURLWithPath: bundlePath)
        var pid: Int32 = 0
        let sem = DispatchSemaphore(value: 0)
        var openError: Error?
        let finish: (NSRunningApplication?, Error?) -> Void = { app, err in
            if let app = app {
                pid = app.processIdentifier
                if hide { app.hide() }
            }
            openError = err
            sem.signal()
        }
        if let uri = uri, let u = URL(string: uri) {
            NSWorkspace.shared.open([u], withApplicationAt: bundleURL, configuration: NSWorkspace.OpenConfiguration(), completionHandler: finish)
        } else {
            NSWorkspace.shared.openApplication(at: bundleURL, configuration: NSWorkspace.OpenConfiguration(), completionHandler: finish)
        }
        _ = sem.wait(timeout: .now() + 8)
        if let openError = openError { throw fail(openError.localizedDescription) }
        return Int(pid)
    }

    static func rejoin(_ cfg: AppConfig) throws -> JD {
        if cfg.lastJoinUri.trimmingCharacters(in: .whitespaces).isEmpty {
            throw fail("No recent join to rejoin yet. Join a place or server first.")
        }
        Log.info("launch", "rejoin: closing current client")
        let sel = RobloxEnv.selected(cfg)
        for app in Util.robloxRunningApps() {
            let p = app.bundleURL?.path ?? ""
            if sel == nil || p.hasPrefix(sel!.path) {
                app.terminate()
            }
        }
        Thread.sleep(forTimeInterval: 1.5)
        return try join(cfg, cfg.lastJoinUri)
    }

    static func launchStudio(_ cfg: AppConfig) throws -> JD {
        guard let studio = RobloxEnv.latestStudio() else {
            throw fail("Roblox Studio is not installed on this Mac yet. Install it from roblox.com, then launch it here.")
        }
        let exe = studio.path + "/Contents/MacOS/" + studio.studioExeName
        if !FileManager.default.fileExists(atPath: exe) { throw fail("Roblox Studio is missing from the Studio install.") }
        Log.info("launch", "==== studio launch ====")
        Log.info("launch", "studio at \(studio.path)")
        var flagsApplied = false
        var flagCount = 0
        if cfg.modsTarget != "player" {
            do { _ = Overlay.applyMods(cfg, studio) }
            catch { Log.warn("launch", "studio overlay: \(error.localizedDescription)") }
            flagCount = FlagsService.loadRaw().count
            if flagCount > 0 {
                flagsApplied = FlagsService.applyToTargets(FlagsService.loadRaw(), studio)
                Log.info("launch", flagsApplied ? "wrote \(flagCount) flags for Studio" : "flags saved, but Studio's settings file could not be written")
            }
        }
        let pid = try openBundle(studio.path, uri: nil)
        Log.info("launch", "started Studio pid \(pid)")
        return ["launched": true, "studio": true, "version": studio.folder, "flagCount": flagCount,
                "flagsApplied": flagsApplied, "issues": [String]()]
    }

    // MARK: - join URI resolution (same rules as Windows)

    static func queryParam(_ text: String, _ name: String) -> String {
        guard let rx = try? NSRegularExpression(pattern: "[?&]" + NSRegularExpression.escapedPattern(for: name) + "=([^&#\\s]+)", options: [.caseInsensitive]),
              let m = rx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let r = Range(m.range(at: 1), in: text) else { return "" }
        return text[r].removingPercentEncoding ?? String(text[r])
    }
    static func firstParam(_ text: String, _ names: [String]) -> String {
        for n in names { let v = queryParam(text, n); if !v.isEmpty { return v } }
        return ""
    }
    static func placeFrom(_ text: String) -> String {
        if let rx = try? NSRegularExpression(pattern: "placeId=(\\d+)", options: [.caseInsensitive]),
           let m = rx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let r = Range(m.range(at: 1), in: text) { return String(text[r]) }
        if let rx = try? NSRegularExpression(pattern: "/(?:games|experiences)/(\\d+)", options: [.caseInsensitive]),
           let m = rx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
           let r = Range(m.range(at: 1), in: text) { return String(text[r]) }
        return ""
    }
    static func esc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? s }

    static func resolveJoin(_ input: String) throws -> (uri: String, placeId: String) {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { throw fail("Paste a place ID or a Roblox link first.") }
        let lower = text.lowercased()
        if lower.hasPrefix("roblox://") { return (text, placeFrom(text)) }
        if lower.hasPrefix("roblox-player:") {
            let rest = String(text.dropFirst("roblox-player:".count))
            if rest.hasPrefix("//") { return ("roblox:" + rest, placeFrom(text)) }
            let path = rest.trimmingCharacters(in: CharacterSet(charactersIn: "/:"))
            if let legacy = Int64(path), legacy > 0 {
                return ("roblox://experiences/start?placeId=" + String(legacy), String(legacy))
            }
            return ("roblox://" + path, placeFrom(text))
        }
        let code = queryParam(text, "code")
        var type = queryParam(text, "type")
        if !code.isEmpty && (!type.isEmpty || placeFrom(text).isEmpty) {
            if type.isEmpty { type = "Server" }
            return ("roblox://navigation/share_links?code=\(esc(code))&type=\(esc(type))", "")
        }
        var place = placeFrom(text)
        if place.isEmpty, let bare = Int64(text), bare > 0 { place = String(bare) }
        if place.isEmpty {
            throw fail("Paste a place ID, a roblox.com/games link, a private-server share link, or a roblox:// link.")
        }
        var parts: [String] = []
        let linkCode = firstParam(text, ["privateServerLinkCode", "linkCode"])
        let accessCode = queryParam(text, "accessCode")
        let jobId = firstParam(text, ["gameInstanceId", "jobId"])
        if !linkCode.isEmpty { parts.append("linkCode=" + esc(linkCode)) }
        if !accessCode.isEmpty { parts.append("accessCode=" + esc(accessCode)) }
        if !jobId.isEmpty { parts.append("gameInstanceId=" + esc(jobId)) }
        return ("roblox://experiences/start?placeId=" + place + (parts.isEmpty ? "" : "&" + parts.joined(separator: "&")), place)
    }

    static func join(_ cfg: AppConfig, _ url: String, _ instance: String = "main") throws -> JD {
        let (uri, placeId) = try resolveJoin(url)
        if !instance.isEmpty && instance.lowercased() != "main" {
            return try InstancesService.launchWithUri(cfg, instance, uri)
        }
        return try launchUri(cfg, uri, placeId: placeId)
    }

    /// Join by an already-resolved roblox:// URI (used by the URL-scheme handler too).
    static func launchUri(_ cfg: AppConfig, _ uri: String, placeId: String = "") throws -> JD {
        guard let version = RobloxEnv.selected(cfg) else { throw fail("No Roblox installation found yet.") }
        if !FileManager.default.fileExists(atPath: version.playerExe) {
            throw fail("RobloxPlayer is missing from the selected version.")
        }
        if !Util.robloxRunning() {
            _ = AccountsService.applyActiveToMainCookie()
            _ = try? Overlay.applyMods(cfg, version)
            if FlagsService.loadRaw().count > 0 { _ = FlagsService.applyToVersion(version) }
        }
        cfg.lastJoinUri = uri
        cfg.save()
        Log.info("launch", "join via \(uri)")
        do {
            _ = try openBundle(version.path, uri: uri, hide: cfg.launchMinimized)
        } catch let e as DSFailure {
            throw DSFailure(message: "Could not start Roblox with that link: " + e.message)
        }
        return ["launched": true, "joined": true, "placeId": placeId, "uri": uri, "instance": "main", "version": version.label]
    }
}
