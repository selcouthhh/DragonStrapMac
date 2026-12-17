import Foundation

// Downloads RobloxPlayer.app straight from Roblox's CDN, swaps it in, then
// reapplies flags + mods (a fresh bundle wipes both).

enum VersionsInstaller {
    static var stateFile: String { AppPaths.appData + "/installed-version" }
    static var versionApi: String { "https://clientsettingscdn.roblox.com/v2/client-version/MacPlayer" }

    static func installedHash() -> String {
        (try? String(contentsOfFile: stateFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    static func fetchLatest() throws -> (guid: String, version: String) {
        guard let node = try Net.getJSON(url: versionApi + "/channel/LIVE", cookie: "") as? JD else {
            throw fail("Could not reach Roblox's version service. Check your connection and try again.")
        }
        let guid = jstr(node, "clientVersionUpload")
        let ver = jstr(node, "version")
        if guid.isEmpty { throw fail("Could not reach Roblox's version service. Check your connection and try again.") }
        return (guid, ver)
    }

    static func downloadUrl(_ guid: String) -> String {
        #if arch(arm64)
        return "https://setup.rbxcdn.com/mac/arm64/\(guid)-RobloxPlayer.zip"
        #else
        return "https://setup.rbxcdn.com/mac/\(guid)-RobloxPlayer.zip"
        #endif
    }

    static func installRoot() -> String {
        if FileManager.default.isWritableFile(atPath: "/Applications") { return "/Applications" }
        return AppPaths.home + "/Applications"
    }

    private static var installing = false
    private static let installLock = NSLock()

    static func startInstall(_ guidRaw: String, reinstall: Bool = false) {
        let guid = guidRaw.trimmingCharacters(in: .whitespaces).lowercased()
        installLock.lock()
        if installing { installLock.unlock(); return }
        installing = true
        installLock.unlock()
        DispatchQueue.global(qos: .background).async {
            defer { installLock.lock(); installing = false; installLock.unlock() }
            do {
                try install(guid, reinstall: reinstall)
            } catch let e as DSFailure {
                Log.warn("versions", "install failed: " + e.message)
                Events.push("versions/installDone", false, "Install failed: " + e.message)
            } catch {
                Log.warn("versions", "install failed: \(error.localizedDescription)")
                Events.push("versions/installDone", false, "Install failed: \(error.localizedDescription)")
            }
        }
    }

    private static func install(_ guid: String, reinstall: Bool) throws {
        if Util.robloxRunning() { throw fail("Quit Roblox first, then install the update.") }
        Events.push("versions/installProgress", true, "Downloading Roblox \(guid)…")
        let tmp = NSTemporaryDirectory() + "dragonstrap-install-" + UUID().uuidString
        try FileManager.default.createDirectory(atPath: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: tmp) }

        let zip = tmp + "/RobloxPlayer.zip"
        try Net.downloadToFile(url: downloadUrl(guid), dest: zip) { pct in
            Events.push("versions/installProgress", true, "Downloading Roblox… \(pct)%")
        }
        Events.push("versions/installProgress", true, "Extracting Roblox…")
        let xdir = tmp + "/x"
        try FileManager.default.createDirectory(atPath: xdir, withIntermediateDirectories: true)
        try Util.runProcess("/usr/bin/ditto", ["-x", "-k", zip, xdir], timeout: 300)
        let srcApp = xdir + "/RobloxPlayer.app"
        if !FileManager.default.fileExists(atPath: srcApp) { throw fail("That download did not contain RobloxPlayer.app.") }

        let root = installRoot()
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        let dest = root + "/Roblox.app"
        let oldApp = tmp + "/old.app"
        if FileManager.default.fileExists(atPath: dest) {
            try FileManager.default.moveItem(atPath: dest, toPath: oldApp)
        }
        do {
            try FileManager.default.moveItem(atPath: srcApp, toPath: dest)
        } catch {
            if FileManager.default.fileExists(atPath: oldApp) { try? FileManager.default.moveItem(atPath: oldApp, toPath: dest) }
            throw fail("Could not install to \(dest): \(error.localizedDescription)")
        }
        try? Util.runProcess("/usr/bin/xattr", ["-dr", "com.apple.quarantine", dest], timeout: 60)
        try? FileManager.default.createDirectory(atPath: AppPaths.appData, withIntermediateDirectories: true)
        try? guid.write(toFile: stateFile, atomically: true, encoding: .utf8)

        // A fresh bundle has Roblox's original files, so old mod backups are stale.
        let cfg = AppConfig.load()
        if let v = RobloxEnv.scanAll().first(where: { $0.path == dest }) {
            try? FileManager.default.removeItem(atPath: Overlay.backupRoot(v))
            if !FlagsService.loadRaw().isEmpty { _ = FlagsService.applyToTargets(FlagsService.loadRaw(), v) }
            _ = try? Overlay.applyMods(cfg, v)
        }
        Log.info("versions", "installed \(guid) at \(dest)")
        Events.push("versions/installDone", true, "Roblox \(guid) installed. Launch it from Dragon Strap.")
    }

    static func latestVersion() throws -> JD {
        let latest = try fetchLatest()
        let folders = RobloxEnv.scanAll().map { $0.folder }
        var installed = folders.contains { $0.lowercased() == latest.guid.lowercased() }
        if installedHash() == latest.guid { installed = true }
        return ["guid": latest.guid, "version": latest.version, "installed": installed, "installedFolders": folders]
    }
}
