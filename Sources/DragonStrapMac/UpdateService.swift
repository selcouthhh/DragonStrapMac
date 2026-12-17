import Foundation
import AppKit

// Self-update for other people's Dragon Strap installs. The owner publishes
// update.json (version, urlMac, notes) at the manifest URL; the app compares
// versions, prompts, downloads the zip, swaps the .app, and relaunches.

enum UpdateService {
    static let manifestUrl = "https://mantledb.sh/v2/dragonstrap/update"
    private static var promptedVersion = ""
    private static var installing = false
    private static let lock = NSLock()
    static var onInstallReady: ((_ newBundlePath: String, _ version: String) -> Void)?

    static func parseVersion(_ v: String) -> [Int] {
        let clean = v.split(separator: "+").first.map(String.init) ?? ""
        let parts = clean.split(separator: ".")
        var nums = [0, 0, 0]
        for i in 0..<min(3, parts.count) {
            var digits = ""
            for c in parts[i] {
                if c.isNumber { digits.append(c) } else { break }
            }
            nums[i] = Int(digits) ?? 0
        }
        return nums
    }
    static func compareVersions(_ a: String, _ b: String) -> Int {
        let pa = parseVersion(a), pb = parseVersion(b)
        for i in 0..<3 where pa[i] != pb[i] { return pa[i] < pb[i] ? -1 : 1 }
        return 0
    }

    struct Manifest { var version = ""; var url = ""; var notes = "" }

    static func fetchManifest() throws -> Manifest {
        let r = try Net.requestRaw(url: manifestUrl)
        guard (200...299).contains(r.status), let o = jparse(r.data) as? JD else { throw fail("Update manifest is malformed.") }
        var url = jstr(o, "urlMac")
        if url.isEmpty { url = jstr(o, "url") }
        return Manifest(version: jstr(o, "version"), url: url, notes: jstr(o, "notes"))
    }

    static func checkNow() -> JD {
        let current = Backend.appVersion
        do {
            let m = try fetchManifest()
            let available = compareVersions(m.version, current) > 0
            Log.info("update", "check current=\(current) latest=\(m.version) available=\(available)")
            if available { prompt(m) }
            return ["current": current, "latest": m.version, "available": available, "notes": m.notes, "url": m.url]
        } catch let e as DSFailure {
            return ["current": current, "available": false, "error": "Could not reach the update server: " + e.message]
        } catch {
            return ["current": current, "available": false, "error": "Could not reach the update server: " + error.localizedDescription]
        }
    }

    private static func prompt(_ m: Manifest) {
        lock.lock()
        if m.version == promptedVersion { lock.unlock(); return }
        promptedVersion = m.version
        lock.unlock()
        let payload = jdata(["version": m.version, "notes": m.notes, "url": m.url], pretty: false)
        Events.push("update/available", true, String(data: payload, encoding: .utf8) ?? "{}")
    }

    static func start() {
        DispatchQueue.global(qos: .background).async {
            func tick() {
                if !AppConfig.load().checkUpdates { return }
                if let m = try? fetchManifest(), compareVersions(m.version, Backend.appVersion) > 0 { prompt(m) }
            }
            for delayMs in [2500, 15000, 45000] {
                Thread.sleep(forTimeInterval: TimeInterval(delayMs) / 1000.0)
                tick()
            }
            while true {
                Thread.sleep(forTimeInterval: 600)
                tick()
            }
        }
    }

    static func beginInstall(_ url: String, _ version: String) -> JD {
        lock.lock()
        if installing { lock.unlock(); return ["started": false, "message": "An install is already running."] }
        installing = true
        lock.unlock()
        if url.isEmpty || !url.lowercased().hasPrefix("https://") {
            lock.lock(); installing = false; lock.unlock()
            return ["started": false, "message": "That download link is not secure (https required)."]
        }
        DispatchQueue.global(qos: .background).async {
            defer { lock.lock(); installing = false; lock.unlock() }
            do {
                let tmp = NSTemporaryDirectory() + "dragonstrap-update-" + UUID().uuidString
                try FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)
                let dest = tmp + "/update.zip"
                try Net.downloadToFile(url: url, dest: dest) { pct in
                    Events.push("update/downloadProgress", true, String(pct))
                }
                Events.push("update/downloadProgress", true, "100")
                let newBundle = try extractApp(fromZip: dest, tmp: tmp)
                Events.push("update/installDone", true, "Download complete. Dragon Strap will close and reopen with the new version.")
                Thread.sleep(forTimeInterval: 0.4)
                if let ready = onInstallReady {
                    ready(newBundle, version)
                } else {
                    // Default: swap into place and relaunch.
                    swapIn(newBundle)
                }
            } catch let e as DSFailure {
                Log.warn("update", "install failed: " + e.message)
                Events.push("update/installDone", false, "Update failed: " + e.message)
            } catch {
                Log.warn("update", "install failed: \(error.localizedDescription)")
                Events.push("update/installDone", false, "Update failed: \(error.localizedDescription)")
            }
        }
        return ["started": true, "message": "Downloading the update…"]
    }

    private static func extractApp(fromZip zip: String, tmp: String) throws -> String {
        let xdir = tmp + "/x"
        try FileManager.default.createDirectory(atPath: xdir, withIntermediateDirectories: true)
        try Util.runProcess("/usr/bin/ditto", ["-x", "-k", zip, xdir], timeout: 300)
        if let items = try? FileManager.default.contentsOfDirectory(atPath: xdir) {
            for item in items where item.hasSuffix(".app") { return xdir + "/" + item }
        }
        throw fail("That download did not contain a DragonStrap.app bundle (expected a .zip with the app inside).")
    }

    static func swapIn(_ newBundle: String) {
        let current = Bundle.main.bundleURL.path
        let parent = (current as NSString).deletingLastPathComponent
        let writable = FileManager.default.isWritableFile(atPath: parent)
        var destRoot = parent
        if !writable {
            destRoot = AppPaths.home + "/Applications"
            try? FileManager.default.createDirectory(atPath: destRoot, withIntermediateDirectories: true)
        }
        let dest = destRoot + "/DragonStrap.app"
        let tmpOld = NSTemporaryDirectory() + "dragonstrap-old-" + UUID().uuidString + ".app"
        if FileManager.default.fileExists(atPath: dest) {
            try? FileManager.default.moveItem(atPath: dest, toPath: tmpOld)
        }
        do {
            try FileManager.default.moveItem(atPath: newBundle, toPath: dest)
            try? Util.runProcess("/usr/bin/xattr", ["-dr", "com.apple.quarantine", dest], timeout: 60)
            Log.info("update", "installed new bundle at \(dest); relaunching")
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: dest), configuration: NSWorkspace.OpenConfiguration()) { _, _ in
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
        } catch {
            if FileManager.default.fileExists(atPath: tmpOld) { try? FileManager.default.moveItem(atPath: tmpOld, toPath: dest) }
            Log.warn("update", "swap failed: \(error.localizedDescription)")
            Events.push("update/installDone", false, "Update failed: could not replace the app bundle.")
        }
    }
}
