import Foundation
import AppKit

// Multi-instance on macOS: each instance is a full copy of Roblox.app under
// Instances/{slug}/Applications, launched with its own HOME so
// ~/Library/HTTPStorages (cookies), ~/Library/Roblox and ~/Library/Logs stay
// separate per instance.

enum InstancesService {
    static var root: String { AppPaths.instancesRoot }

    struct Entry {
        var name = ""
        var folder = ""
        var versionPath = ""
        var rootPath = ""
        var main = false
        var accountUserId: Int64 = 0
        var accountName = ""
        var running = false
        var pid: Int32 = 0
        var autoRelaunch = false
        var dict: JD {
            ["name": name, "folder": folder, "versionPath": versionPath, "root": rootPath, "main": main,
             "accountUserId": accountUserId, "accountName": accountName, "running": running, "pid": Int(pid),
             "autoRelaunch": autoRelaunch]
        }
    }

    struct Meta {
        var accountUserId: Int64 = 0
        var accountName = ""
        var autoRelaunch = false
        var lastPlaceId = ""
        func dict() -> JD { ["accountUserId": accountUserId, "accountName": accountName, "autoRelaunch": autoRelaunch, "lastPlaceId": lastPlaceId] }
        static func fromDict(_ d: JD) -> Meta {
            Meta(accountUserId: jlong(d, "accountUserId"), accountName: jstr(d, "accountName"),
                 autoRelaunch: jbool(d, "autoRelaunch"), lastPlaceId: jstr(d, "lastPlaceId"))
        }
    }

    static func slug(_ name: String) -> String {
        let lowered = name.trimmingCharacters(in: .whitespaces).lowercased()
        let mapped = String(lowered.map { ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") ? $0 : "-" })
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return mapped.isEmpty ? "instance" : String(mapped.prefix(40))
    }

    static func metaFile(_ rootPath: String) -> String { rootPath + "/instance.json" }
    static func loadMeta(_ rootPath: String) -> Meta {
        let d = jreadDict(metaFile(rootPath))
        return Meta.fromDict(d)
    }
    static func saveMeta(_ rootPath: String, _ m: Meta) { jwriteDict(metaFile(rootPath), m.dict()) }

    static func instanceBundle(_ rootPath: String) -> String? {
        let appsDir = rootPath + "/Applications"
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: appsDir) else { return nil }
        for item in items where item.hasSuffix(".app") { return appsDir + "/" + item }
        return nil
    }
    static func instanceHome(_ rootPath: String) -> String { rootPath + "/home" }
    static func instanceCookieJar(_ rootPath: String) -> String {
        instanceHome(rootPath) + "/Library/HTTPStorages/com.roblox.RobloxPlayer.binarycookies"
    }

    private static func runningApp(forRoot rootPath: String) -> NSRunningApplication? {
        Util.robloxRunningApps().first { ($0.bundleURL?.path ?? "").hasPrefix(rootPath) }
    }
    private static func countRunningInstances() -> Int {
        Util.robloxRunningApps().filter { ($0.bundleURL?.path ?? "").hasPrefix(root) }.count
    }

    static func list(_ cfg: AppConfig) -> [Entry] {
        var out: [Entry] = []
        let selected = RobloxEnv.selected(cfg)
        var mainApp: NSRunningApplication? = nil
        if let sel = selected {
            mainApp = Util.robloxRunningApps().first { ($0.bundleURL?.path ?? "") == sel.path }
        }
        out.append(Entry(name: "Main", folder: selected?.folder ?? "", versionPath: selected?.path ?? "",
                         rootPath: "", main: true, running: mainApp != nil, pid: mainApp?.processIdentifier ?? 0))
        if let dirs = try? FileManager.default.contentsOfDirectory(atPath: root) {
            for dir in dirs.sorted() {
                let rootPath = root + "/" + dir
                guard let bundle = instanceBundle(rootPath) else { continue }
                let meta = loadMeta(rootPath)
                let app = runningApp(forRoot: rootPath)
                out.append(Entry(name: dir, folder: (bundle as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: ""),
                                 versionPath: bundle, rootPath: rootPath, main: false,
                                 accountUserId: meta.accountUserId, accountName: meta.accountName,
                                 running: app != nil, pid: app?.processIdentifier ?? 0, autoRelaunch: meta.autoRelaunch))
            }
        }
        return out
    }

    static func find(_ cfg: AppConfig, _ name: String) -> Entry? {
        let s = slug(name)
        return list(cfg).first { !$0.main && $0.name.lowercased() == s.lowercased() }
    }

    static func settingsGet(_ cfg: AppConfig) -> JD {
        ["maxInstances": cfg.miMaxInstances, "launchDelaySec": cfg.miLaunchDelaySec, "relaunchDelaySec": cfg.miRelaunchDelaySec,
         "autoCookieRefresh": cfg.miAutoCookieRefresh, "multiRoblox": cfg.miMultiRoblox, "maxRecentGames": cfg.miMaxRecentGames,
         "recentPlaces": cfg.miRecentPlaces]
    }

    private static func trimRecents(_ cfg: AppConfig) {
        if cfg.miMaxRecentGames <= 0 { cfg.miRecentPlaces = []; return }
        if cfg.miRecentPlaces.count > cfg.miMaxRecentGames { cfg.miRecentPlaces = Array(cfg.miRecentPlaces.prefix(cfg.miMaxRecentGames)) }
    }
    private static func recordRecent(_ cfg: AppConfig, _ placeId: String) {
        if placeId.isEmpty || cfg.miMaxRecentGames <= 0 { return }
        cfg.miRecentPlaces.removeAll { $0 == placeId }
        cfg.miRecentPlaces.insert(placeId, at: 0)
        trimRecents(cfg)
        cfg.save()
    }

    static func requirePremium(_ cfg: AppConfig) throws {
        if !Backend.premiumActive(cfg) {
            throw fail("Multi-instance is a Premium feature. Activate a premium key in the Premium tab — or run Dragon Strap on selcouth's Mac, where the owner plan covers it.")
        }
    }

    static func create(_ cfg: AppConfig, _ nameRaw: String) throws -> JD {
        try requirePremium(cfg)
        let name = nameRaw.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { throw fail("Give the instance a name first.") }
        let s = slug(name)
        if s.lowercased() == "main" { throw fail("'Main' is reserved for the default instance.") }
        guard let selected = RobloxEnv.selected(cfg) else { throw fail("No Roblox Player installation found to copy.") }
        let rootPath = root + "/" + s
        if FileManager.default.fileExists(atPath: rootPath) { throw fail("An instance named '\(s)' already exists.") }
        let dest = rootPath + "/Applications/" + selected.folder + ".app"
        try FileManager.default.createDirectory(atPath: (dest as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        Log.info("instances", "creating '\(s)' from \(selected.folder) (app copy)")
        try Util.runProcess("/usr/bin/ditto", [selected.path, dest], timeout: 600)
        try? Util.runProcess("/usr/bin/xattr", ["-dr", "com.apple.quarantine", dest], timeout: 120)
        Log.info("instances", "created '\(s)'")
        let entry = Entry(name: s, folder: selected.folder, versionPath: dest, rootPath: rootPath)
        return ["instances": list(cfg).map { $0.dict }, "created": entry.dict, "message": "Instance '\(s)' created from \(selected.label)."]
    }

    static func setAccount(_ cfg: AppConfig, _ name: String, _ userId: Int64) throws -> JD {
        try requirePremium(cfg)
        guard let entry = find(cfg, name) else { throw fail("That instance no longer exists.") }
        var meta = loadMeta(entry.rootPath)
        if userId == 0 {
            meta.accountUserId = 0; meta.accountName = ""
        } else {
            guard let account = AccountsService.find(userId) else { throw fail("That login is not saved on this Mac. Save it in Account Manager first.") }
            meta.accountUserId = userId
            meta.accountName = jstr(account, "displayName").isEmpty ? jstr(account, "username") : jstr(account, "displayName")
        }
        saveMeta(entry.rootPath, meta)
        Log.info("instances", "'\(entry.name)' account set to \(userId == 0 ? "none" : meta.accountName)")
        return ["instances": list(cfg).map { $0.dict },
                "message": userId == 0 ? "Account cleared — sign in inside that instance." : "'\(entry.name)' will launch as \(meta.accountName)."]
    }

    static func settingsSet(_ cfg: AppConfig, maxInstances: Int, launchDelay: Int, relaunchDelay: Int,
                            autoCookieRefresh: Bool, multiRoblox: Bool, maxRecent: Int) throws -> JD {
        try requirePremium(cfg)
        cfg.miMaxInstances = min(max(maxInstances, 0), 20)
        cfg.miLaunchDelaySec = min(max(launchDelay, 0), 30)
        cfg.miRelaunchDelaySec = min(max(relaunchDelay, 0), 60)
        cfg.miAutoCookieRefresh = autoCookieRefresh
        cfg.miMultiRoblox = multiRoblox
        cfg.miMaxRecentGames = min(max(maxRecent, 0), 50)
        trimRecents(cfg)
        cfg.save()
        Log.info("instances", "settings updated (max=\(cfg.miMaxInstances), delay=\(cfg.miLaunchDelaySec)s, relaunchDelay=\(cfg.miRelaunchDelaySec)s, autoCookieRefresh=\(cfg.miAutoCookieRefresh), multi=\(cfg.miMultiRoblox), recents=\(cfg.miMaxRecentGames))")
        return ["settings": settingsGet(cfg), "instances": list(cfg).map { $0.dict }, "message": "Multi Instances settings saved."]
    }

    private static func guardCanLaunch(_ cfg: AppConfig, _ entry: Entry) throws {
        if !cfg.miMultiRoblox && !entry.running && countRunningInstances() > 0 {
            throw fail("Multi-Roblox is off in Multi Instances settings, so only one instance can run at a time. Turn it on to run accounts side-by-side.")
        }
        if cfg.miMaxInstances > 0 && !entry.running && countRunningInstances() >= cfg.miMaxInstances {
            throw fail("Max instances is \(cfg.miMaxInstances) and that many instances are already running. Close one first or raise the limit in settings.")
        }
    }

    @discardableResult
    static func launch(_ cfg: AppConfig, _ name: String) throws -> JD { try launchWithUri(cfg, name, "") }

    static func launchWithUri(_ cfg: AppConfig, _ name: String, _ launchUri: String) throws -> JD {
        try requirePremium(cfg)
        guard let entry = find(cfg, name) else { throw fail("That instance no longer exists.") }
        let v = RobloxEnv.bundleInfo(entry.versionPath)
        _ = v
        let bundleEntry = VersionEntry(folder: entry.folder, label: entry.folder, path: entry.versionPath)
        let exe = bundleEntry.playerExe
        if !FileManager.default.fileExists(atPath: exe) { throw fail("That instance's Roblox copy is incomplete. Delete and recreate it.") }
        try guardCanLaunch(cfg, entry)

        var meta = loadMeta(entry.rootPath)
        var swappedCookie = false
        if meta.accountUserId > 0, let account = AccountsService.find(meta.accountUserId) {
            try AccountsService.writeCookieFileTo(instanceCookieJar(entry.rootPath), account)
            // The staggered-launch trick from Windows: also swap the main jar so
            // the client reads this account at startup.
            try? AccountsService.writeCookieFileTo(AppPaths.robloxCookies, account)
            swappedCookie = true
            Log.info("instances", "'\(entry.name)' login prepared for \(jstr(account, "username"))")
        }

        Log.info("instances", "launching '\(entry.name)' from \(entry.versionPath)")
        var issues: [String] = []
        var flagsApplied = false
        let flagCount = FlagsService.loadRaw().count
        do { _ = Overlay.applyMods(cfg, bundleEntry) } catch { issues.append("Overlay: \(error.localizedDescription)"); Log.warn("instances", error.localizedDescription) }
        if flagCount > 0 {
            flagsApplied = FlagsService.applyToVersionInstance(bundleEntry)
            Log.info("instances", flagsApplied ? "wrote \(flagCount) flags into instance" : "flags could not be written into instance")
        }
        if FileManager.default.fileExists(atPath: instanceHome(entry.rootPath) + "/Library/Preferences") == false {
            try? FileManager.default.createDirectory(atPath: instanceHome(entry.rootPath) + "/Library/Preferences", withIntermediateDirectories: true)
        }
        Util.runShell(cfg.preLaunchCmd)

        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        var args: [String] = []
        if !launchUri.isEmpty { args.append(launchUri) }
        p.arguments = args
        p.currentDirectoryPath = entry.versionPath + "/Contents/MacOS"
        var env = ProcessInfo.processInfo.environment
        env["HOME"] = instanceHome(entry.rootPath)
        p.environment = env
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { throw fail("Could not start that instance: \(error.localizedDescription)") }
        let pid = p.processIdentifier
        if swappedCookie { Thread.sleep(forTimeInterval: 1.5) }

        var placeId = ""
        if !launchUri.isEmpty, let resolved = try? Launcher.resolveJoin(launchUri) { placeId = resolved.placeId }
        if !placeId.isEmpty { recordRecent(cfg, placeId) }
        meta.lastPlaceId = placeId
        saveMeta(entry.rootPath, meta)
        Log.info("instances", "started '\(entry.name)' pid \(pid)")
        Util.runShell(cfg.postLaunchCmd)
        return ["launched": true, "joined": !launchUri.isEmpty, "launchUri": launchUri, "instance": entry.name,
                "account": entry.accountName, "pid": Int(pid), "version": bundleEntry.label,
                "flagCount": flagCount, "flagsApplied": flagsApplied, "issues": issues]
    }

    static func launchMany(_ cfg: AppConfig, _ names: [String], _ rawUri: String) throws -> JD {
        try requirePremium(cfg)
        var uri = ""
        if !rawUri.trimmingCharacters(in: .whitespaces).isEmpty { uri = try Launcher.resolveJoin(rawUri.trimmingCharacters(in: .whitespaces)).uri }
        var launched: [String] = []
        var failed: [Any] = []
        let delay = min(max(cfg.miLaunchDelaySec, 0), 30)
        var seen: Set<String> = []
        var first = true
        for raw in names {
            let s = slug(raw)
            if s.isEmpty || seen.contains(s) { continue }
            seen.insert(s)
            if !first && delay > 0 { Thread.sleep(forTimeInterval: TimeInterval(delay)) }
            first = false
            do { _ = try launchWithUri(cfg, s, uri); launched.append(s) }
            catch let e as DSFailure { failed.append(["name": s, "message": e.message] as JD) }
            catch { failed.append(["name": s, "message": error.localizedDescription] as JD) }
        }
        return ["launched": launched, "failed": failed, "count": launched.count,
                "message": launched.count > 0 ? "Launched \(launched.count) instance(s)\(failed.isEmpty ? "" : ", \(failed.count) failed")." : "Nothing was launched.",
                "instances": list(cfg).map { $0.dict }]
    }

    static func launchAccounts(_ cfg: AppConfig, _ userIds: [Int64], _ rawUri: String) throws -> JD {
        try requirePremium(cfg)
        var uri = ""
        if !rawUri.trimmingCharacters(in: .whitespaces).isEmpty { uri = try Launcher.resolveJoin(rawUri.trimmingCharacters(in: .whitespaces)).uri }
        var launched: [String] = []
        var failed: [Any] = []
        let delay = min(max(cfg.miLaunchDelaySec, 0), 30)
        var first = true
        var seenIds: Set<Int64> = []
        let orderedIds = userIds.filter { $0 > 0 && seenIds.insert($0).inserted }
        for userId in orderedIds {
            guard let account = AccountsService.find(userId) else {
                failed.append(["name": String(userId), "message": "That account is no longer saved."] as JD)
                continue
            }
            if !first && delay > 0 { Thread.sleep(forTimeInterval: TimeInterval(delay)) }
            first = false
            do {
                var entry = list(cfg).first { !$0.main && $0.accountUserId == userId }
                if entry == nil {
                    let baseName = jstr(account, "username").isEmpty ? "user\(userId)" : jstr(account, "username")
                    var s = slug(baseName)
                    var n = 2
                    while find(cfg, s) != nil { s = slug(baseName + "-" + String(n)); n += 1 }
                    _ = try create(cfg, s)
                    _ = try setAccount(cfg, s, userId)
                    entry = find(cfg, s)
                }
                guard let ent = entry else { throw fail("Could not create that instance.") }
                _ = try launchWithUri(cfg, ent.name, uri)
                launched.append(ent.name)
            } catch let e as DSFailure {
                failed.append(["name": jstr(account, "username"), "message": e.message] as JD)
            } catch {
                failed.append(["name": jstr(account, "username"), "message": error.localizedDescription] as JD)
            }
        }
        return ["launched": launched, "failed": failed, "count": launched.count,
                "message": launched.count > 0 ? "Launched \(launched.count) account(s)\(failed.isEmpty ? "" : ", \(failed.count) failed")." : "Nothing was launched.",
                "instances": list(cfg).map { $0.dict }]
    }

    static func closeInstance(_ cfg: AppConfig, _ name: String) throws -> JD {
        try requirePremium(cfg)
        guard let entry = find(cfg, name) else { throw fail("That instance no longer exists.") }
        var killed = 0
        if let app = runningApp(forRoot: entry.rootPath) {
            app.terminate()
            Thread.sleep(forTimeInterval: 1.5)
            if app.isTerminated == false { app.forceTerminate() }
            killed = 1
        }
        Log.info("instances", "closed '\(entry.name)' (\(killed) process(es))")
        return ["instances": list(cfg).map { $0.dict }, "message": killed > 0 ? "'\(entry.name)' closed." : "'\(entry.name)' was not running."]
    }

    static func shutdownAll(_ cfg: AppConfig) throws -> JD {
        try requirePremium(cfg)
        var killed = 0
        for app in Util.robloxRunningApps() where (app.bundleURL?.path ?? "").hasPrefix(root) {
            app.terminate()
            killed += 1
        }
        Thread.sleep(forTimeInterval: 1.5)
        for app in Util.robloxRunningApps() where (app.bundleURL?.path ?? "").hasPrefix(root) {
            app.forceTerminate()
        }
        Log.info("instances", "shutdown all (\(killed) process(es))")
        return ["instances": list(cfg).map { $0.dict },
                "message": killed > 0 ? "Closed \(killed) instance client(s)." : "No instance clients were running."]
    }

    static func setAutoRelaunch(_ cfg: AppConfig, _ name: String, _ on: Bool) throws -> JD {
        try requirePremium(cfg)
        guard let entry = find(cfg, name) else { throw fail("That instance no longer exists.") }
        var meta = loadMeta(entry.rootPath)
        meta.autoRelaunch = on
        saveMeta(entry.rootPath, meta)
        return ["instances": list(cfg).map { $0.dict },
                "message": on ? "'\(entry.name)' will auto-relaunch if its client closes." : "'\(entry.name)' auto-relaunch is off."]
    }

    static func captureLogin(_ cfg: AppConfig, _ name: String) throws -> JD {
        try requirePremium(cfg)
        guard let entry = find(cfg, name) else { throw fail("That instance no longer exists.") }
        var meta = loadMeta(entry.rootPath)
        let jarPath = instanceCookieJar(entry.rootPath)
        guard let bytes = FileManager.default.contents(atPath: jarPath),
              BinaryCookies.parse(bytes)?.contains(where: { $0.name == ".ROBLOSECURITY" && !$0.value.isEmpty }) == true else {
            throw fail("No login file found in that instance yet. Launch it and sign in first.")
        }
        let payload = try AccountsService.saveBlobUnchecked(bytes)
        let id = jlong(payload, "savedUserId")
        if meta.accountUserId == 0, let account = AccountsService.find(id) {
            meta.accountUserId = id
            meta.accountName = jstr(account, "displayName").isEmpty ? jstr(account, "username") : jstr(account, "displayName")
            saveMeta(entry.rootPath, meta)
        }
        let label = AccountsService.find(id).map { jstr($0, "displayName").isEmpty ? jstr($0, "username") : jstr($0, "displayName") } ?? "account"
        return ["instances": list(cfg).map { $0.dict }, "userId": id, "message": "Saved the login from '\(entry.name)' as \(label)."]
    }

    static func delete(_ cfg: AppConfig, _ name: String) throws -> JD {
        try requirePremium(cfg)
        let s = slug(name)
        let rootPath = root + "/" + s
        if !FileManager.default.fileExists(atPath: rootPath) { throw fail("That instance no longer exists.") }
        if let app = runningApp(forRoot: rootPath) {
            app.terminate()
            Thread.sleep(forTimeInterval: 1.5)
            if !app.isTerminated { app.forceTerminate() }
        }
        do { try FileManager.default.removeItem(atPath: rootPath) }
        catch { throw fail("Could not delete the instance folder: \(error.localizedDescription)") }
        Log.info("instances", "deleted '\(s)'")
        return ["deleted": s, "message": "Instance '\(s)' deleted."]
    }
}
