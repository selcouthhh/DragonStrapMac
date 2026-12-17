import Foundation

struct ServerLink {
    var name: String = ""
    var url: String = ""
    func dict() -> JD { ["name": name, "url": url] }
}

final class AppConfig {
    var activeTab: String = "mods"
    var assets: [String: String] = [:]
    var cursorCenter = false
    var cursorLock = false
    var cursorName: String = ""
    var cursorStyle: String = "default"
    var emojiName: String = ""
    var emojiSet: String = "default"
    var mods: [String: Bool] = [:]
    var selectedVersion: String = ""
    var selectedVersionPath: String = ""
    var sounds: [String: String] = [:]
    var premium = false
    var premiumKey: String = ""
    var antiAfk = false
    var closeToTray = false
    var launchMinimized = false
    var claimProtocol = true
    var miMaxInstances = 0
    var miLaunchDelaySec = 2
    var miRelaunchDelaySec = 5
    var miAutoCookieRefresh = true
    var miMultiRoblox = true
    var miMaxRecentGames = 10
    var miRecentPlaces: [String] = []
    var promptMultiLaunch = true
    var autoInstallVersions = true
    var checkUpdates = true
    var tasx = false
    var disableCrashHandler = false
    var joinNotify = true
    var friendNotify = false
    var discordRpc = false
    var modsTarget: String = "both"
    var cpuLimit = 0
    var bgImage: String = ""
    var fontFamily: String = ""
    var pageZoom = 100
    var accent: String = "#a855f7"
    var preLaunchCmd: String = ""
    var postLaunchCmd: String = ""
    var lastJoinUri: String = ""
    var serverLinks: [ServerLink] = []
    var cursorPresets: [String] = []
    var version = 1

    static let modIds = ["fastFlags", "emojiChanger", "soundChanger", "cursorChanger"]

    static func load() -> AppConfig {
        let cfg = AppConfig()
        let d = jreadDict(AppPaths.configFile)
        if d.isEmpty { applyDefaults(cfg); return cfg }
        cfg.activeTab = jstr(d, "activeTab")
        if let a = d["assets"] as? JD { for (k, v) in a { cfg.assets[k] = valueToString(v) } }
        cfg.cursorCenter = jbool(d, "cursorCenter")
        cfg.cursorLock = jbool(d, "cursorLock")
        cfg.cursorName = jstr(d, "cursorName")
        cfg.cursorStyle = jstr(d, "cursorStyle")
        cfg.emojiName = jstr(d, "emojiName")
        cfg.emojiSet = jstr(d, "emojiSet")
        if let m = d["mods"] as? JD { for (k, v) in m { cfg.mods[k] = (v as? NSNumber)?.boolValue ?? (v as? Bool) ?? false } }
        cfg.selectedVersion = jstr(d, "selectedVersion")
        cfg.selectedVersionPath = jstr(d, "selectedVersionPath")
        if let s = d["sounds"] as? JD { for (k, v) in s { cfg.sounds[k] = valueToString(v) } }
        cfg.premium = jbool(d, "premium")
        cfg.premiumKey = jstr(d, "premiumKey")
        cfg.antiAfk = jbool(d, "antiAfk")
        cfg.closeToTray = jbool(d, "closeToTray")
        cfg.launchMinimized = jbool(d, "launchMinimized")
        cfg.claimProtocol = jbool(d, "claimProtocol")
        cfg.miMaxInstances = jint(d, "miMaxInstances")
        cfg.miLaunchDelaySec = jint(d, "miLaunchDelaySec", 2)
        cfg.miRelaunchDelaySec = jint(d, "miRelaunchDelaySec", 5)
        cfg.miAutoCookieRefresh = jbool(d, "miAutoCookieRefresh")
        cfg.miMultiRoblox = jbool(d, "miMultiRoblox")
        cfg.miMaxRecentGames = jint(d, "miMaxRecentGames", 10)
        cfg.miRecentPlaces = (d["miRecentPlaces"] as? [Any])?.compactMap { ($0 as? String) } ?? []
        cfg.promptMultiLaunch = jbool(d, "promptMultiLaunch")
        cfg.autoInstallVersions = jbool(d, "autoInstallVersions")
        cfg.checkUpdates = jbool(d, "checkUpdates")
        cfg.tasx = jbool(d, "tasx")
        cfg.disableCrashHandler = jbool(d, "disableCrashHandler")
        cfg.joinNotify = jbool(d, "joinNotify")
        cfg.friendNotify = jbool(d, "friendNotify")
        cfg.discordRpc = jbool(d, "discordRpc")
        cfg.modsTarget = jstr(d, "modsTarget")
        cfg.cpuLimit = jint(d, "cpuLimit")
        cfg.bgImage = jstr(d, "bgImage")
        cfg.fontFamily = jstr(d, "fontFamily")
        cfg.pageZoom = jint(d, "pageZoom", 100)
        cfg.accent = jstr(d, "accent")
        cfg.preLaunchCmd = jstr(d, "preLaunchCmd")
        cfg.postLaunchCmd = jstr(d, "postLaunchCmd")
        cfg.lastJoinUri = jstr(d, "lastJoinUri")
        cfg.serverLinks = ((d["serverLinks"] as? [Any]) ?? []).map { let o = jdict($0); return ServerLink(name: jstr(o, "name"), url: jstr(o, "url")) }
        cfg.cursorPresets = (d["cursorPresets"] as? [Any])?.compactMap { $0 as? String } ?? []
        cfg.version = jint(d, "version", 1)

        // Same migrations as the Windows build.
        if cfg.version < 2 { cfg.claimProtocol = true; cfg.version = 2 }
        if cfg.version < 3 { cfg.discordRpc = true; cfg.version = 3 }
        if cfg.accent.isEmpty || cfg.accent == "#c93b30" || cfg.accent == "#c9a24d" { cfg.accent = "#a855f7" }
        applyDefaults(cfg)
        return cfg
    }

    private static func applyDefaults(_ cfg: AppConfig) {
        for id in modIds { if cfg.mods[id] == nil { cfg.mods[id] = false } }
        if cfg.emojiSet.isEmpty { cfg.emojiSet = "default" }
        if cfg.cursorStyle.isEmpty { cfg.cursorStyle = "default" }
        if !cfg.cursorStyle.isEmpty && cfg.cursorStyle != "default" { cfg.mods["cursorChanger"] = true }
        if cfg.activeTab.isEmpty { cfg.activeTab = "mods" }
        if cfg.modsTarget.isEmpty { cfg.modsTarget = "both" }
    }

    func save() {
        var modsOrdered: JD = [:]
        for id in Self.modIds { modsOrdered[id] = mods[id] ?? false }
        let d: JD = [
            "activeTab": activeTab,
            "assets": assets,
            "cursorCenter": cursorCenter,
            "cursorLock": cursorLock,
            "cursorName": cursorName,
            "cursorStyle": cursorStyle,
            "emojiName": emojiName,
            "emojiSet": emojiSet,
            "mods": modsOrdered,
            "premium": premium,
            "premiumKey": premiumKey,
            "antiAfk": antiAfk,
            "closeToTray": closeToTray,
            "launchMinimized": launchMinimized,
            "claimProtocol": claimProtocol,
            "miMaxInstances": miMaxInstances,
            "miLaunchDelaySec": miLaunchDelaySec,
            "miRelaunchDelaySec": miRelaunchDelaySec,
            "miAutoCookieRefresh": miAutoCookieRefresh,
            "miMultiRoblox": miMultiRoblox,
            "miMaxRecentGames": miMaxRecentGames,
            "miRecentPlaces": miRecentPlaces,
            "promptMultiLaunch": promptMultiLaunch,
            "autoInstallVersions": autoInstallVersions,
            "checkUpdates": checkUpdates,
            "tasx": tasx,
            "disableCrashHandler": disableCrashHandler,
            "joinNotify": joinNotify,
            "friendNotify": friendNotify,
            "discordRpc": discordRpc,
            "modsTarget": modsTarget,
            "cpuLimit": cpuLimit,
            "bgImage": bgImage,
            "fontFamily": fontFamily,
            "pageZoom": pageZoom == 0 ? 100 : pageZoom,
            "accent": accent,
            "preLaunchCmd": preLaunchCmd,
            "postLaunchCmd": postLaunchCmd,
            "lastJoinUri": lastJoinUri,
            "serverLinks": serverLinks.map { $0.dict() },
            "cursorPresets": cursorPresets,
            "selectedVersion": selectedVersion,
            "selectedVersionPath": selectedVersionPath,
            "sounds": sounds,
            "version": version,
        ]
        jwriteDict(AppPaths.configFile, d, pretty: true)
    }

    func modOn(_ id: String) -> Bool { mods[id] ?? false }
    func setMod(_ id: String, _ on: Bool) { mods[id] = on }
}

// MARK: - Roblox installs on macOS: .app bundles (Roblox.app / RobloxStudio*.app),
// not Windows Versions\version-* folders.

struct VersionEntry {
    var folder: String = ""
    var label: String = ""
    var path: String = ""
    var modified: String = ""
    var selected = false
    var hasPlayer = false
    var hasStudio = false
    var modifiedTime: Date = Date.distantPast
    var bundleId: String = ""

    var dict: JD {
        ["folder": folder, "label": label, "path": path, "modified": modified, "selected": selected]
    }
    var resourcesPath: String { path + "/Contents/Resources" }
    var clientSettingsPath: String { path + "/Contents/MacOS/ClientSettings/ClientAppSettings.json" }
    var playerExeName: String {
        let macos = path + "/Contents/MacOS/"
        if FileManager.default.fileExists(atPath: macos + "RobloxPlayer") { return "RobloxPlayer" }
        if FileManager.default.fileExists(atPath: macos + "RobloxPlayerBeta") { return "RobloxPlayerBeta" }
        return "RobloxPlayer"
    }
    var playerExe: String { path + "/Contents/MacOS/" + playerExeName }
    var studioExeName: String {
        let macos = path + "/Contents/MacOS/"
        for n in ["RobloxStudioBeta", "RobloxStudio", "RobloxStudioPlayer"] {
            if FileManager.default.fileExists(atPath: macos + n) { return n }
        }
        return "RobloxStudioBeta"
    }
}

enum RobloxEnv {
    static func roots() -> [String] {
        var roots: [String] = []
        for r in ["/Applications", AppPaths.home + "/Applications", AppPaths.managedVersions] {
            if FileManager.default.fileExists(atPath: r), !roots.contains(r) { roots.append(r) }
        }
        return roots
    }

    static func bundleInfo(_ path: String) -> JD {
        let plist = path + "/Contents/Info.plist"
        guard let data = FileManager.default.contents(atPath: plist) else { return [:] }
        if let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? JD { return dict }
        if let dict = jparse(data) as? JD { return dict }
        return [:]
    }

    static func scanAll() -> [VersionEntry] {
        var list: [VersionEntry] = []
        let fm = FileManager.default
        for root in roots() {
            guard let items = try? fm.contentsOfDirectory(atPath: root) else { continue }
            for item in items where item.hasSuffix(".app") {
                let path = root + "/" + item
                let info = bundleInfo(path)
                let bid = jstr(info, "CFBundleIdentifier")
                let folder = (item as NSString).deletingPathExtension
                var isPlayer = bid.hasPrefix("com.roblox.RobloxPlayer")
                var isStudio = bid.lowercased().contains("studio")
                if !isPlayer && !isStudio {
                    if folder == "Roblox" || folder == "RobloxPlayer" || folder == "RobloxPlayerBeta" { isPlayer = true }
                    if folder.lowercased().contains("studio") { isStudio = true }
                }
                if !isPlayer && !isStudio { continue }
                if isPlayer && !fm.fileExists(atPath: path + "/Contents/MacOS/RobloxPlayer") && !fm.fileExists(atPath: path + "/Contents/MacOS/RobloxPlayerBeta") { isPlayer = false }
                if !isPlayer && !isStudio { continue }
                var mtime = Date.distantPast
                if let a = try? fm.attributesOfItem(atPath: path), let d = a[.modificationDate] as? Date { mtime = d }
                let short = jstr(info, "CFBundleShortVersionString")
                list.append(VersionEntry(
                    folder: folder,
                    label: short.isEmpty ? folder : "v" + short,
                    path: path,
                    modified: Util.formatStamp(mtime),
                    selected: false,
                    hasPlayer: isPlayer,
                    hasStudio: isStudio,
                    modifiedTime: mtime,
                    bundleId: bid))
            }
        }
        return list.sorted { $0.modifiedTime > $1.modifiedTime }
    }

    static func playerVersions() -> [VersionEntry] { scanAll().filter { $0.hasPlayer } }

    static func latestStudioPath() -> String {
        scanAll().filter { $0.hasStudio }.sorted { $0.modifiedTime > $1.modifiedTime }.first?.path ?? ""
    }
    static func latestStudio() -> VersionEntry? {
        scanAll().filter { $0.hasStudio }.sorted { $0.modifiedTime > $1.modifiedTime }.first
    }

    static func forUi(_ cfg: AppConfig) -> [VersionEntry] {
        var all = playerVersions()
        if all.isEmpty { return all }
        var selected = all.first { $0.folder == cfg.selectedVersion && (cfg.selectedVersionPath.isEmpty || $0.path == cfg.selectedVersionPath) }
        if selected == nil { selected = all.first { $0.folder == cfg.selectedVersion } }
        if selected == nil {
            selected = all[0]
            cfg.selectedVersion = selected!.folder
            cfg.selectedVersionPath = selected!.path
            cfg.save()
        } else if cfg.selectedVersion != selected!.folder || cfg.selectedVersionPath != selected!.path {
            cfg.selectedVersion = selected!.folder
            cfg.selectedVersionPath = selected!.path
        }
        for i in all.indices { all[i].selected = (all[i].folder == selected!.folder && all[i].path == selected!.path) }
        return all
    }

    static func selected(_ cfg: AppConfig) -> VersionEntry? {
        let list = forUi(cfg)
        return list.first { $0.selected } ?? list.first
    }
}
