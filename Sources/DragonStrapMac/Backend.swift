import Foundation
import CoreServices

enum Backend {
    static let appName = "Dragon Strap"
    static var appVersion: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return (v != nil && !v!.isEmpty) ? v! : "1.19"
    }

    static func initPayload() -> JD {
        let cfg = AppConfig.load()
        let versions = RobloxEnv.forUi(cfg)
        let selected = versions.first { $0.selected }
        return [
            "app": ["name": appName, "version": appVersion] as JD,
            "paths": ["appData": AppPaths.appData, "mods": AppPaths.mods, "config": AppPaths.configFile,
                      "flags": AppPaths.flagsFile, "roblox": VersionsInstaller.installRoot()] as JD,
            "versions": versions.map { $0.dict },
            "selectedVersion": cfg.selectedVersion,
            "mods": ModsService.buildMods(cfg),
            "flags": FlagsService.getPayload(),
            "flagsCatalog": FlagsService.catalogInfo(),
            "premium": premiumStatus(cfg),
            "settingsUi": settingsUi(cfg),
            "robloxRunning": Util.robloxRunning(),
            "sounds": SoundsService.listPayload(cfg),
            "emoji": EmojiService.getPayload(cfg),
            "cursor": CursorService.getPayload(cfg),
            "optimize": OptimizeService.getPayload(),
            "setups": (SetupsService.listPayload(cfg)["setups"] as? [Any]) ?? [],
            "tab": cfg.activeTab,
        ]
    }

    static func settingsUi(_ cfg: AppConfig) -> JD {
        [
            "antiAfk": cfg.antiAfk, "closeToTray": cfg.closeToTray, "launchMinimized": cfg.launchMinimized,
            "claimProtocol": cfg.claimProtocol, "promptMultiLaunch": cfg.promptMultiLaunch,
            "autoInstallVersions": cfg.autoInstallVersions, "checkUpdates": cfg.checkUpdates,
            "tasx": cfg.tasx, "disableCrashHandler": cfg.disableCrashHandler,
            "joinNotify": cfg.joinNotify, "friendNotify": cfg.friendNotify, "discordRpc": cfg.discordRpc,
            "modsTarget": cfg.modsTarget, "cpuLimit": cfg.cpuLimit, "bgImage": cfg.bgImage,
            "fontFamily": cfg.fontFamily, "pageZoom": cfg.pageZoom == 0 ? 100 : cfg.pageZoom,
            "accent": cfg.accent, "preLaunchCmd": cfg.preLaunchCmd, "postLaunchCmd": cfg.postLaunchCmd,
            "hasLastJoin": !cfg.lastJoinUri.isEmpty,
            "serverLinks": cfg.serverLinks.map { $0.dict() },
            "cursorPresets": cfg.cursorPresets,
        ]
    }

    static func premiumActive(_ cfg: AppConfig) -> Bool {
        if LicenseService.isOwnerMachine() { return true }
        if !cfg.premium || cfg.premiumKey.trimmingCharacters(in: .whitespaces).isEmpty { return false }
        return LicenseService.verifyPremium(cfg.premiumKey).ok
    }

    static func keySuffix(_ key: String) -> String {
        var clean = key.filter { !$0.isWhitespace && $0 != "-" }
        if clean.lowercased().hasPrefix("ds") { clean = String(clean.dropFirst(2)) }
        if let dot = clean.firstIndex(of: ".") { clean = String(clean[..<dot]) }
        let alnum = clean.filter { $0.isLetter || $0.isNumber }
        return alnum.count > 4 ? String(alnum.suffix(4)).uppercased() : alnum.uppercased()
    }

    static func premiumStatus(_ cfg: AppConfig) -> JD {
        let owner = LicenseService.isOwnerMachine()
        let stored = cfg.premium && !cfg.premiumKey.isEmpty && LicenseService.verifyPremium(cfg.premiumKey).ok
        let active = stored || owner
        return ["active": active, "plan": owner ? "owner" : active ? "licensed" : "none",
                "keySuffix": stored ? keySuffix(cfg.premiumKey) : "", "brand": "selcouth"]
    }

    static func cleanOldVersions(_ cfg: AppConfig) throws -> JD {
        if Util.robloxRunning() { throw fail("Close Roblox before cleaning old versions.") }
        let selected = RobloxEnv.selected(cfg)
        var freed: Int64 = 0
        var removed = 0
        var issues: [String] = []
        let roots = [AppPaths.managedVersions]
        for root in roots {
            guard let items = try? FileManager.default.contentsOfDirectory(atPath: root) else { continue }
            for item in items where item.hasSuffix(".app") {
                let path = root + "/" + item
                if let sel = selected, sel.path == path { continue }
                do {
                    freed += Util.dirSize(path)
                    try FileManager.default.removeItem(atPath: path)
                    removed += 1
                } catch { issues.append("\(item): \(error.localizedDescription)") }
            }
        }
        let freedMb = freed / (1024 * 1024)
        return ["removed": removed, "freedBytes": freed, "issues": issues,
                "versions": RobloxEnv.forUi(cfg).map { $0.dict }, "selectedVersion": cfg.selectedVersion,
                "message": removed == 0 ? "No old versions to clean." : "Removed \(removed) old version(s), freed \(freedMb) MB."]
    }

    // MARK: - dispatch (same IPC types the unchanged UI sends)

    static func handle(_ type: String, _ payload: JD) throws -> JD {
        Log.info("ipc", type)
        let cfg = AppConfig.load()
        switch type {
        case "app/init":
            return initPayload()

        case "nav/save":
            let tab = jstr(payload, "tab")
            if !tab.isEmpty && tab.count < 32 {
                cfg.activeTab = tab
                cfg.save()
                DiscordRpc.setPage(tab.prefix(1).uppercased() + String(tab.dropFirst()))
            }
            return ["ok": true]

        case "mods/toggle":
            return try ModsService.toggle(cfg, jstr(payload, "id"), jbool(payload, "enabled"))
        case "mods/pickAsset":
            return try ModsService.pickAsset(cfg, jstr(payload, "id"))
        case "mods/clearAsset":
            return ModsService.clearAsset(cfg, jstr(payload, "id"))

        case "flags/get":
            return FlagsService.getPayload()
        case "flags/catalogInfo":
            return FlagsService.catalogInfo()
        case "flags/refreshCatalog":
            return try FlagsService.refreshCatalog()
        case "flags/save":
            var list: [[String: String]] = []
            for item in (payload["flags"] as? [Any]) ?? [] {
                let o = jdict(item)
                list.append(["key": jstr(o, "key"), "value": jstr(o, "value")])
            }
            return try FlagsService.savePayload(list)
        case "flags/clear":
            return FlagsService.clearPayload()
        case "flags/importText":
            let merge = payload["merge"] == nil ? true : jbool(payload, "merge")
            return try FlagsService.importFlags(jstr(payload, "text"), merge: merge)
        case "flags/history":
            return FlagsService.historyList()
        case "flags/historyRestore":
            return try FlagsService.historyRestore(jint(payload, "index", -1))
        case "flags/readLive":
            return ["name": jstr(payload, "name"), "value": "", "available": false,
                    "message": "Live memory flags aren't supported on macOS yet."]
        case "flags/applyMemory":
            Events.push("flags/applyMemoryDone", false, "Live flag applying isn't supported on macOS yet — your flags are written into the client before every Dragon Strap launch. Quit Roblox and launch again to pick them up.")
            return ["started": true]
        case "flags/applyMemoryStatus":
            return ["state": "idle", "message": ""]
        case "flags/exportFile":
            let raw = FlagsService.loadRaw()
            guard let picked = Dialog.saveFile(title: "Export FastFlags", suggestedName: "DragonStrap-FastFlags.json") else {
                return ["canceled": true]
            }
            try jdata(raw).write(to: URL(fileURLWithPath: picked))
            Log.info("flags", "exported \(raw.count) flags to \(picked)")
            return ["canceled": false, "path": picked, "count": raw.count]
        case "flags/pickFile":
            guard let picked = Dialog.pickFile(title: "Import FastFlags", extensions: ["json", "txt", "cfg", "hpp"]) else {
                return ["canceled": true]
            }
            let text = (try? String(contentsOfFile: picked, encoding: .utf8)) ?? ""
            Log.info("flags", "import file picked: " + picked)
            return ["canceled": false, "path": picked, "text": text]

        case "emoji/get":
            return EmojiService.getPayload(cfg)
        case "emoji/apply":
            return try EmojiService.apply(cfg, jstr(payload, "id"))
        case "emoji/pickCustom":
            return try EmojiService.pickCustom(cfg)

        case "sounds/list":
            return SoundsService.listPayload(cfg)
        case "sounds/pick":
            return try SoundsService.pick(cfg, jstr(payload, "slot"))
        case "sounds/clear":
            return try SoundsService.clear(cfg, jstr(payload, "slot"))
        case "sounds/audio":
            return try SoundsService.audio(cfg, jstr(payload, "slot"), jbool(payload, "original"))

        case "cursor/get":
            return CursorService.getPayload(cfg)
        case "cursor/save":
            return CursorService.save(cfg, jstr(payload, "style"), jbool(payload, "lock"), jbool(payload, "center"))
        case "cursor/pickCustom":
            return try CursorService.pickCustom(cfg)
        case "cursor/presetSave":
            return try CursorService.presetSave(cfg, jstr(payload, "name"))
        case "cursor/presetApply":
            return try CursorService.presetApply(cfg, jstr(payload, "name"))
        case "cursor/presetDelete":
            return try CursorService.presetDelete(cfg, jstr(payload, "name"))
        case "cursor/pullDesktop":
            return try CursorService.pullDesktopCursor(cfg)

        case "versions/list":
            return ["versions": RobloxEnv.forUi(cfg).map { $0.dict }, "selectedVersion": cfg.selectedVersion]
        case "versions/select":
            let folder = jstr(payload, "folder")
            let path = jstr(payload, "path")
            let list = RobloxEnv.forUi(cfg)
            guard let pick = list.first(where: { $0.folder == folder && (path.isEmpty || $0.path == path) }) ?? list.first(where: { $0.folder == folder }) else {
                throw fail("That Roblox version is no longer installed.")
            }
            cfg.selectedVersion = pick.folder
            cfg.selectedVersionPath = pick.path
            cfg.save()
            var result = initPayload()
            result["label"] = pick.label
            return result
        case "versions/cleanOld":
            return try cleanOldVersions(cfg)
        case "versions/latest":
            return try VersionsInstaller.latestVersion()
        case "versions/installLatest":
            let latest = try VersionsInstaller.fetchLatest()
            if VersionsInstaller.installedHash() == latest.guid {
                return ["already": true, "guid": latest.guid, "message": "Latest version (\(latest.guid)) is already installed."]
            }
            VersionsInstaller.startInstall(latest.guid)
            return ["started": true, "guid": latest.guid, "message": "Installing the latest Roblox version in the background — watch progress here."]
        case "versions/installGuid":
            let guid = jstr(payload, "guid").trimmingCharacters(in: .whitespaces).lowercased()
            VersionsInstaller.startInstall(guid)
            return ["started": true, "guid": guid, "message": "Installing \(guid) in the background."]
        case "manager/reinstallPlayer":
            let latest = try VersionsInstaller.fetchLatest()
            VersionsInstaller.startInstall(latest.guid, reinstall: true)
            return ["started": true, "guid": latest.guid, "message": "Reinstalling Roblox Player in the background — progress shows in Versions."]

        case "store/products":
            return storeProducts(cfg)

        case "settings/openFolder":
            return try openFolder(cfg, payload)
        case "settings/reset":
            let fresh = AppConfig()
            fresh.selectedVersion = cfg.selectedVersion
            fresh.selectedVersionPath = cfg.selectedVersionPath
            fresh.activeTab = cfg.activeTab
            fresh.save()
            return initPayload()
        case "settings/set":
            return try setSetting(cfg, payload)

        case "opt/get":
            return OptimizeService.getPayload()
        case "opt/set":
            return try OptimizeService.set(cfg, jstr(payload, "id"), jstr(payload, "value"))
        case "opt/display":
            return try OptimizeService.saveDisplay(cfg, jint(payload, "width"), jint(payload, "height"), jint(payload, "framecap"))
        case "globalSettings/list":
            return OptimizeService.globalSettingsList()
        case "globalSettings/set":
            return try OptimizeService.globalSettingsSet(jstr(payload, "name"), jstr(payload, "value"))

        case "premium/status":
            return premiumStatus(cfg)
        case "premium/activate":
            let raw = jstr(payload, "key")
            let v = LicenseService.verifyPremium(raw)
            if !v.ok { throw fail(v.message) }
            cfg.premium = true
            cfg.premiumKey = raw.filter { !$0.isWhitespace && $0 != "-" }
            cfg.save()
            Log.info("premium", "activated with a signed premium key")
            var status = premiumStatus(cfg)
            status["message"] = "Premium is active on this Mac. Thank you for supporting selcouth."
            return status
        case "premium/deactivate":
            cfg.premium = false
            cfg.premiumKey = ""
            cfg.save()
            return premiumStatus(cfg)

        case "license/status":
            return LicenseService.status()
        case "license/activate":
            let r = LicenseService.activate(jstr(payload, "key"))
            return ["activated": r.ok, "message": r.message]

        case "social/friends":
            return SocialService.friends()
        case "social/groups":
            return try SocialService.groups()
        case "social/groupsSearch":
            return try SocialService.groupsSearch(jstr(payload, "keyword"))
        case "social/groupJoin":
            return try SocialService.groupJoin(jlong(payload, "groupId"))
        case "social/groupLeave":
            return try SocialService.groupLeave(jlong(payload, "groupId"))
        case "social/games":
            return SocialService.games()
        case "social/login":
            return try SocialService.login()

        case "accounts/extras":
            return try AccountsService.extras(jlong(payload, "userId"))
        case "accounts/signOut":
            return AccountsService.signOut()
        case "accounts/get":
            return AccountsService.get()
        case "accounts/profile":
            return try AccountsService.profile(jlong(payload, "userId"), jbool(payload, "force"))
        case "accounts/save":
            return try AccountsService.saveCurrent()
        case "accounts/switch":
            return try AccountsService.switchAccount(jlong(payload, "userId"))
        case "accounts/remove":
            return AccountsService.remove(jlong(payload, "userId"))
        case "accounts/addCookie":
            if !premiumActive(cfg) { throw fail("Multi-instance is a Premium feature. Activate a premium key in the Premium tab — or run Dragon Strap on selcouth's Mac, where the owner plan covers it.") }
            return try AccountsService.addCookie(jstr(payload, "cookie"))
        case "accounts/importCookies":
            if !premiumActive(cfg) { throw fail("Multi-instance is a Premium feature. Activate a premium key in the Premium tab — or run Dragon Strap on selcouth's Mac, where the owner plan covers it.") }
            return AccountsService.importCookies(jstr(payload, "text"))

        case "servers/list":
            return try SocialService.servers(jlong(payload, "placeId"))
        case "servers/saveLink":
            let name = jstr(payload, "name").trimmingCharacters(in: .whitespaces)
            let url = jstr(payload, "url").trimmingCharacters(in: .whitespaces)
            if url.isEmpty { throw fail("Paste a server link first.") }
            cfg.serverLinks.removeAll { $0.url.lowercased() == url.lowercased() }
            cfg.serverLinks.append(ServerLink(name: name.isEmpty ? "Server link" : String(name.prefix(60)), url: url))
            cfg.save()
            return settingsUi(cfg)
        case "servers/removeLink":
            let url = jstr(payload, "url")
            cfg.serverLinks.removeAll { $0.url.lowercased() == url.lowercased() }
            cfg.save()
            return settingsUi(cfg)

        case "setups/list":
            return SetupsService.listPayload(cfg)
        case "setups/apply":
            return try SetupsService.apply(cfg, jstr(payload, "id"))
        case "setups/save":
            return try SetupsService.saveCurrent(cfg, jstr(payload, "name"), jstr(payload, "description"))
        case "setups/delete":
            return try SetupsService.delete(cfg, jstr(payload, "id"))

        case "launch":
            return try Launcher.launch(cfg)
        case "launch/studio":
            return try Launcher.launchStudio(cfg)
        case "launch/join":
            return try Launcher.join(cfg, jstr(payload, "url"), jstr(payload, "instance").isEmpty ? "main" : jstr(payload, "instance"))
        case "launch/rejoin":
            return try Launcher.rejoin(cfg)

        case "instances/list":
            return ["instances": InstancesService.list(cfg).map { $0.dict }]
        case "instances/create":
            return try InstancesService.create(cfg, jstr(payload, "name"))
        case "instances/launch":
            return try InstancesService.launch(cfg, jstr(payload, "name"))
        case "instances/delete":
            return try InstancesService.delete(cfg, jstr(payload, "name"))
        case "instances/close":
            return try InstancesService.closeInstance(cfg, jstr(payload, "name"))
        case "instances/shutdownAll":
            return try InstancesService.shutdownAll(cfg)
        case "instances/setAutoRelaunch":
            return try InstancesService.setAutoRelaunch(cfg, jstr(payload, "name"), jbool(payload, "on"))
        case "instances/captureLogin":
            return try InstancesService.captureLogin(cfg, jstr(payload, "name"))
        case "instances/setAccount":
            return try InstancesService.setAccount(cfg, jstr(payload, "name"), jlong(payload, "userId"))
        case "instances/settings":
            return InstancesService.settingsGet(cfg)
        case "instances/settingsSet":
            return try InstancesService.settingsSet(cfg, maxInstances: jint(payload, "maxInstances"), launchDelay: jint(payload, "launchDelaySec"),
                                                    relaunchDelay: jint(payload, "relaunchDelaySec"), autoCookieRefresh: jbool(payload, "autoCookieRefresh"),
                                                    multiRoblox: jbool(payload, "multiRoblox"), maxRecent: jint(payload, "maxRecentGames", 10))
        case "instances/launchMany":
            let names = (payload["names"] as? [Any])?.compactMap { $0 as? String } ?? []
            return try InstancesService.launchMany(cfg, names, jstr(payload, "uri"))
        case "instances/launchAccounts":
            let ids = (payload["userIds"] as? [Any])?.compactMap { ($0 as? NSNumber)?.int64Value } ?? []
            return try InstancesService.launchAccounts(cfg, ids, jstr(payload, "uri"))

        case "catalog/search":
            return try SocialService.catalogSearch(jint(payload, "category", 10), jstr(payload, "keyword"))

        case "update/check":
            return UpdateService.checkNow()
        case "update/install":
            return UpdateService.beginInstall(jstr(payload, "url"), jstr(payload, "version"))

        default:
            throw fail("Unknown request: " + type)
        }
    }

    static func storeProducts(_ cfg: AppConfig) -> JD {
        let all = RobloxEnv.scanAll()
        let player = all.filter { $0.hasPlayer }.sorted { $0.modifiedTime > $1.modifiedTime }.first
        let studio = all.filter { $0.hasStudio }.sorted { $0.modifiedTime > $1.modifiedTime }.first
        let products: [Any] = [
            ["id": "player", "name": "Roblox Player",
             "description": "The client that joins experiences. Dragon Strap writes your mods into this install.",
             "url": "https://www.roblox.com/download", "installed": player != nil,
             "path": player?.path ?? "", "version": player?.label ?? "", "modified": player?.modified ?? "",
             "size": player.map { Util.dirSize($0.path) } ?? 0] as JD,
            ["id": "studio", "name": "Roblox Studio",
             "description": "The IDE for building and publishing experiences on Roblox.",
             "url": "https://www.roblox.com/download/studio", "installed": studio != nil,
             "path": studio?.path ?? "", "version": studio?.label ?? "", "modified": studio?.modified ?? "",
             "size": studio.map { Util.dirSize($0.path) } ?? 0] as JD,
        ]
        return ["products": products, "versions": RobloxEnv.forUi(cfg).map { $0.dict }, "selectedVersion": cfg.selectedVersion]
    }

    static func openFolder(_ cfg: AppConfig, _ payload: JD) throws -> JD {
        let which = jstr(payload, "which")
        let target: String
        switch which {
        case "mods":
            target = AppPaths.mods
            try FileManager.default.createDirectory(atPath: target, withIntermediateDirectories: true)
        case "flags":
            target = AppPaths.flagsFile
            if !FileManager.default.fileExists(atPath: target) { FlagsService.saveRaw(FlagsService.loadRaw()) }
            try? FileManager.default.createDirectory(atPath: AppPaths.flagsDir, withIntermediateDirectories: true)
        case "config":
            target = AppPaths.appData
        case "version":
            guard let v = RobloxEnv.selected(cfg) else { throw fail("No Roblox version is selected.") }
            target = v.path
        case "product":
            let id = jstr(payload, "id")
            if id == "studio" {
                let p = RobloxEnv.latestStudioPath()
                if p.isEmpty { throw fail("Roblox Studio is not installed.") }
                target = p
            } else {
                guard let v = RobloxEnv.selected(cfg) else { throw fail("No Roblox version is selected.") }
                target = v.path
            }
        default:
            throw fail("Unknown folder.")
        }
        Util.openInFinder(target)
        return ["path": target]
    }

    static func setSetting(_ cfg: AppConfig, _ payload: JD) throws -> JD {
        let key = jstr(payload, "key")
        switch key {
        case "antiAfk": cfg.antiAfk = jbool(payload, "value")
        case "closeToTray": cfg.closeToTray = jbool(payload, "value")
        case "launchMinimized": cfg.launchMinimized = jbool(payload, "value")
        case "promptMultiLaunch": cfg.promptMultiLaunch = jbool(payload, "value")
        case "autoInstallVersions": cfg.autoInstallVersions = jbool(payload, "value")
        case "checkUpdates": cfg.checkUpdates = jbool(payload, "value")
        case "tasx": cfg.tasx = jbool(payload, "value")
        case "disableCrashHandler": cfg.disableCrashHandler = jbool(payload, "value")
        case "joinNotify": cfg.joinNotify = jbool(payload, "value")
        case "friendNotify": cfg.friendNotify = jbool(payload, "value")
        case "discordRpc":
            cfg.discordRpc = jbool(payload, "value")
            DiscordRpc.setEnabled(cfg.discordRpc)
        case "modsTarget":
            let t = jstr(payload, "value").trimmingCharacters(in: .whitespaces).lowercased()
            if t != "player" && t != "studio" && t != "both" { throw fail("Mods target must be player, studio, or both.") }
            cfg.modsTarget = t
        case "cpuLimit":
            // No Windows-style processor affinity on macOS; accepted and stored.
            cfg.cpuLimit = min(max(jint(payload, "value"), 0), ProcessInfo.processInfo.processorCount)
        case "fontFamily":
            let f = jstr(payload, "value").trimmingCharacters(in: .whitespaces)
            cfg.fontFamily = (try? NSRegularExpression(pattern: "^[A-Za-z0-9 \\-_]{1,60}$").firstMatch(in: f, range: NSRange(f.startIndex..., in: f)) != nil) ? f : ""
        case "pageZoom":
            cfg.pageZoom = min(max(jint(payload, "value", 100), 50), 200)
        case "bgImage":
            guard let picked = Dialog.pickFile(title: "Choose a background image", extensions: ["png", "jpg", "jpeg", "gif", "bmp", "webp"]) else {
                return settingsUi(cfg)
            }
            try FileManager.default.createDirectory(atPath: AppPaths.cacheDir, withIntermediateDirectories: true)
            let ext = (picked as NSString).pathExtension.lowercased()
            let stored = "bg" + (ext.isEmpty ? ".png" : "." + ext)
            let dest = AppPaths.cacheDir + "/" + stored
            if FileManager.default.fileExists(atPath: dest) { try FileManager.default.removeItem(atPath: dest) }
            try FileManager.default.copyItem(atPath: picked, toPath: dest)
            cfg.bgImage = stored
        case "accent":
            let v = jstr(payload, "value").trimmingCharacters(in: .whitespaces)
            if (try? NSRegularExpression(pattern: "^#[0-9A-Fa-f]{6}$").firstMatch(in: v, range: NSRange(v.startIndex..., in: v))) == nil {
                throw fail("Pick a color first.")
            }
            cfg.accent = v.lowercased()
        case "preLaunchCmd": cfg.preLaunchCmd = jstr(payload, "value").trimmingCharacters(in: .whitespaces)
        case "postLaunchCmd": cfg.postLaunchCmd = jstr(payload, "value").trimmingCharacters(in: .whitespaces)
        case "claimProtocol":
            cfg.claimProtocol = jbool(payload, "value")
            ProtocolClaim.set(cfg.claimProtocol)
        default:
            throw fail("Unknown setting.")
        }
        cfg.save()
        Log.info("settings", "\(key) updated")
        return settingsUi(cfg)
    }
}

enum ProtocolClaim {
    static let bundleId = "com.selcouth.dragonstrap"

    static func set(_ on: Bool) {
        let inApp = Bundle.main.bundleURL.pathExtension == "app"
        if on {
            let st = LSSetDefaultHandlerForURLScheme("roblox-player" as CFString, bundleId as CFString)
            if st == 0 {
                Log.info("protocol", "roblox-player protocol claimed by Dragon Strap")
            } else if inApp {
                Log.warn("protocol", "could not claim roblox-player handler (OSStatus \(st))")
            } else {
                Log.warn("protocol", "not running from an app bundle; protocol claim skipped (build with ./build.sh)")
            }
        } else {
            if let roblox = RobloxEnv.playerVersions().first, !roblox.bundleId.isEmpty {
                _ = LSSetDefaultHandlerForURLScheme("roblox-player" as CFString, roblox.bundleId as CFString)
                Log.info("protocol", "roblox-player protocol released")
            } else {
                Log.warn("protocol", "protocol released flag saved; no Roblox handler to restore to")
            }
        }
    }
}
