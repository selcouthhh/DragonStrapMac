import Foundation

// MARK: - FastFlags

enum ModCatalog {
    static let cursorDirRel = "content/textures/Cursors/KeyboardMouse"
    static let cursorFileNear = "ArrowCursor.png"
    static let cursorFileFar = "ArrowFarCursor.png"
    static let emojiRel = "content/fonts/TwemojiMozilla.ttf"
    static let soundsRel = "content/sounds"
    static let soundSlots: [(id: String, file: String, label: String)] = [
        ("oof", "oof.ogg", "Death sound (oof)"),
        ("jump", "action_jump.mp3", "Jump"),
        ("land", "action_jump_land.mp3", "Jump land"),
        ("footsteps", "action_footsteps_plastic.mp3", "Footsteps"),
        ("getup", "action_get_up.mp3", "Get up"),
        ("swim", "action_swim.mp3", "Swim"),
        ("falling", "action_falling.ogg", "Falling"),
        ("ouch", "ouch.ogg", "Ouch"),
        ("volumeSlider", "volume_slider.ogg", "Volume slider"),
        ("explosion", "impact_explosion_03.mp3", "Explosion"),
        ("water", "impact_water.mp3", "Water splash"),
    ]
}

enum FlagsService {
    static func loadRaw() -> JD {
        guard let data = FileManager.default.contents(atPath: AppPaths.flagsFile),
              let o = jparse(data) as? JD else { return [:] }
        return o
    }

    static func toList(_ obj: JD) -> [Any] {
        obj.keys.sorted().map { ["key": $0, "value": valueToString(obj[$0]!)] as JD }
    }
    static func toListOrdered(_ obj: JD) -> [Any] {
        obj.map { ["key": $0.key, "value": valueToString($0.value)] as JD }
    }

    static func toDict(_ items: [[String: String]]) -> JD {
        var obj: JD = [:]
        for i in items {
            let k = (i["key"] ?? "").trimmingCharacters(in: .whitespaces)
            if !k.isEmpty { obj[k] = parseFlagValue(i["value"] ?? "") }
        }
        return obj
    }

    static func saveRaw(_ obj: JD) {
        try? snapshotHistory()
        try? FileManager.default.createDirectory(atPath: AppPaths.flagsDir, withIntermediateDirectories: true)
        let tmp = AppPaths.flagsFile + ".tmp"
        try? jdata(obj).write(to: URL(fileURLWithPath: tmp))
        if FileManager.default.fileExists(atPath: AppPaths.flagsFile) { try? FileManager.default.removeItem(atPath: AppPaths.flagsFile) }
        try? FileManager.default.moveItem(atPath: tmp, toPath: AppPaths.flagsFile)
    }

    static var historyFile: String { AppPaths.flagsDir + "/flags-history.json" }

    static func loadHistory() -> [Any] {
        guard let data = FileManager.default.contents(atPath: historyFile), let a = jparse(data) as? [Any] else { return [] }
        return a
    }

    static func snapshotHistory() throws {
        if !FileManager.default.fileExists(atPath: AppPaths.flagsFile) { return }
        let cur = loadRaw()
        if cur.isEmpty { return }
        let list = toListOrdered(cur)
        var hist = loadHistory()
        if let first = hist.first as? JD, let fl = first["flags"] as? [Any], fl.count == list.count,
           zip(fl, list).allSatisfy({ jstr(jdict($0.0), "key") == jstr(jdict($0.1), "key") && jstr(jdict($0.0), "value") == jstr(jdict($0.1), "value") }) {
            return
        }
        hist.insert(["ts": Util.formatStamp(Date()), "flags": list] as JD, at: 0)
        if hist.count > 20 { hist = Array(hist.prefix(20)) }
        // store as a bare array file to match the Windows layout
        if let data = try? JSONSerialization.data(withJSONObject: hist, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: URL(fileURLWithPath: historyFile), options: [.atomic])
        }
    }

    static func historyList() -> JD {
        let hist = loadHistory()
        let items: [Any] = hist.enumerated().map { (i, h) in
            let o = jdict(h)
            return ["index": i, "ts": jstr(o, "ts"), "count": (o["flags"] as? [Any])?.count ?? 0] as JD
        }
        return ["items": items, "count": hist.count]
    }

    static func historyRestore(_ index: Int) throws -> JD {
        let hist = loadHistory()
        guard index >= 0 && index < hist.count else { throw fail("That history entry no longer exists.") }
        let o = jdict(hist[index])
        let flags = ((o["flags"] as? [Any]) ?? []).map { ["key": jstr(jdict($0), "key"), "value": jstr(jdict($0), "value")] }
        return try savePayload(flags)
    }

    static func clientTargetPath(_ v: VersionEntry?) -> String { v?.clientSettingsPath ?? "" }

    static func applyToTargets(_ obj: JD, _ version: VersionEntry) -> Bool {
        if obj.isEmpty { return false }
        var ok = false
        var targets = [clientTargetPath(version)]
        if version.hasPlayer { targets.append(AppPaths.robloxPrefsFlags) }
        for target in targets where !target.isEmpty {
            do {
                let dir = (target as NSString).deletingLastPathComponent
                try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
                let tmp = target + ".tmp"
                try jdata(obj).write(to: URL(fileURLWithPath: tmp))
                if FileManager.default.fileExists(atPath: target) { try FileManager.default.removeItem(atPath: target) }
                try FileManager.default.moveItem(atPath: tmp, toPath: target)
                ok = true
            } catch {
                Log.warn("flags", "could not write \(target): \(error.localizedDescription)")
            }
        }
        return ok
    }

    static func applyToVersion(_ version: VersionEntry?) -> Bool {
        guard let version = version else { return false }
        if Util.robloxRunning() { return false }
        let obj = loadRaw()
        if obj.isEmpty { return false }
        return applyToTargets(obj, version)
    }

    static func applyToVersionInstance(_ version: VersionEntry?) -> Bool {
        guard let version = version else { return false }
        let obj = loadRaw()
        if obj.isEmpty { return false }
        return applyToTargets(obj, version)
    }

    static func getPayload() -> JD {
        let cfg = AppConfig.load()
        let version = RobloxEnv.selected(cfg)
        return ["flags": toListOrdered(loadRaw()), "path": AppPaths.flagsFile,
                "targetPath": clientTargetPath(version), "enabled": cfg.modOn("fastFlags")]
    }

    private static let prefixTypes: [(String, String)] = [
        ("DFFlag", "bool"), ("SFFlag", "bool"), ("GFFlag", "bool"), ("FFlag", "bool"),
        ("DFInt", "int"), ("SFInt", "int"), ("FInt", "int"), ("DFLog", "int"), ("FLog", "int"),
        ("DFFloat", "float"), ("SFFloat", "float"), ("FFloat", "float"),
        ("DFString", "string"), ("SFString", "string"), ("FString", "string"),
    ]

    static func typeOf(_ name: String) -> String {
        for (p, t) in prefixTypes where name.hasPrefix(p) { return t }
        return "unknown"
    }
    static func cleanOf(_ name: String) -> String {
        for (p, _) in prefixTypes where name.hasPrefix(p) { return String(name.dropFirst(p.count)) }
        return name
    }
    static func defaultFor(_ type: String) -> String {
        switch type { case "bool": return "true"; case "int": return "0"; case "float": return "0"; default: return "" }
    }

    static func validate(_ key: String, _ value: String) throws {
        let type = typeOf(key)
        let v = value.trimmingCharacters(in: .whitespaces)
        switch type {
        case "bool":
            if v.lowercased() != "true" && v.lowercased() != "false" { throw fail("\(key) is a boolean flag — use true or false.") }
        case "int":
            if Int64(v) == nil { throw fail("\(key) is an integer flag — use a whole number.") }
        case "float":
            if Double(v) == nil { throw fail("\(key) is a decimal flag — use a number like 0.5.") }
        default: break
        }
    }

    static func catalogPath() -> String {
        let ui = UiLocator.dir() + "/flags.json"
        if FileManager.default.fileExists(atPath: ui) || FileManager.default.fileExists(atPath: UiLocator.dir()) { return ui }
        return AppPaths.flagsDir + "/flags.json"
    }

    static func catalogInfo() -> JD {
        if let data = FileManager.default.contents(atPath: catalogPath()), let o = jparse(data) as? JD {
            let count = (o["count"] as? NSNumber)?.intValue ?? (o["flags"] as? [Any])?.count ?? 0
            return ["count": count, "version": jstr(o, "version"), "updated": jstr(o, "updated"), "source": jstr(o, "source")]
        }
        return ["count": 0, "version": "", "updated": "", "source": ""]
    }

    static func refreshCatalog() throws -> JD {
        let varsUrl = "https://raw.githubusercontent.com/MaximumADHD/Roblox-Client-Tracker/roblox/FVariables.txt"
        let dumpUrl = "https://raw.githubusercontent.com/4anti/Roblox-Fastflag-Manager/main/data/FFlags.hpp"
        var names: [String: String] = [:]
        let vars = String(data: try Net.download(varsUrl), encoding: .utf8) ?? ""
        for rawLine in vars.split(separator: "\n", omittingEmptySubsequences: false) {
            let t = rawLine.trimmingCharacters(in: .whitespaces)
            guard let sp = t.firstIndex(of: "]") else { continue }
            let name = String(t[t.index(after: sp)...]).trimmingCharacters(in: .whitespaces)
            if name.count > 2 && !name.contains(" ") { names[name] = typeOf(name) }
        }
        if names.count < 1000 { throw fail("The flag list download looked empty. Try again in a moment.") }
        if let dumpData = try? Net.download(dumpUrl), let dump = String(data: dumpData, encoding: .utf8) {
            let clean = Set(names.keys.map(cleanOf))
            var inFlags = false
            let rx = try? NSRegularExpression(pattern: #"uintptr_t\s+(\w+)\s*="#)
            for line in dump.split(separator: "\n") {
                if line.contains("namespace FFlags") { inFlags = true; continue }
                if !inFlags { continue }
                if let rx = rx, let m = rx.firstMatch(in: String(line), range: NSRange(String(line).startIndex..., in: String(line))),
                   let r = Range(m.range(at: 1), in: String(line)) {
                    let n = String(line[r])
                    if n.count > 2 && !clean.contains(n) { names[n] = "unknown" }
                }
            }
        }
        var version = ""
        if let d = try? Net.download("https://raw.githubusercontent.com/MaximumADHD/Roblox-Client-Tracker/roblox/version.txt") {
            version = (String(data: d, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let arr: [Any] = names.keys.sorted { a, b in
            let ua = names[a] == "unknown", ub = names[b] == "unknown"
            return ua != ub ? !ua : a < b
        }.map { ["n": $0, "t": names[$0]!] as JD }
        let payload: JD = ["version": version, "source": "MaximumADHD FVariables + theo offset dump",
                           "updated": Util.formatStamp(Date()).prefix(10).description, "count": arr.count, "flags": arr]
        let path = catalogPath()
        try? FileManager.default.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        let tmp = path + ".tmp"
        try? jdata(payload, pretty: false).write(to: URL(fileURLWithPath: tmp))
        if FileManager.default.fileExists(atPath: path) { try? FileManager.default.removeItem(atPath: path) }
        try? FileManager.default.moveItem(atPath: tmp, toPath: path)
        Log.info("flags", "catalog refreshed: \(arr.count) flags (\(version))")
        let f = NumberFormatter(); f.numberStyle = .decimal
        return ["count": arr.count, "version": version, "updated": payload["updated"] ?? "",
                "source": payload["source"] ?? "",
                "message": "Flag list updated — \(f.string(from: NSNumber(value: arr.count)) ?? "\(arr.count)") flags from \(version)."]
    }

    static func parseImportText(_ text: String) throws -> [[String: String]] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { throw fail("Nothing to import — paste some JSON first.") }
        guard let node = jparse(Data(t.utf8)) else {
            throw fail("That is not valid JSON. Paste an object like {\"FFlagExample\": true} or a list of {\"key\": \"FFlagExample\", \"value\": \"true\"}.")
        }
        var list: [[String: String]] = []
        if let o = node as? JD {
            for (k, v) in o { list.append(["key": k, "value": valueToString(v)]) }
        } else if let a = node as? [Any] {
            for item in a {
                guard let o = item as? JD else { continue }
                var key = jstr(o, "key"); if key.isEmpty { key = jstr(o, "name") }
                let rawVal: Any? = o["value"] ?? o["Value"]
                list.append(["key": key.trimmingCharacters(in: .whitespaces),
                             "value": rawVal.map(valueToString) ?? ""])
            }
        } else {
            throw fail("Expected a JSON object of flags, or a list of key/value pairs.")
        }
        if list.isEmpty { throw fail("No flags found in that text.") }
        return list
    }

    static func importFlags(_ text: String, merge: Bool) throws -> JD {
        let incoming = try parseImportText(text)
        var issues: [String] = []
        var valid: [[String: String]] = []
        for item in incoming {
            do { try validate(item["key"] ?? "", item["value"] ?? ""); valid.append(item) }
            catch let e as DSFailure { issues.append(e.message) }
        }
        var obj = merge ? loadRaw() : [:]
        for item in valid {
            let k = (item["key"] ?? "").trimmingCharacters(in: .whitespaces)
            if !k.isEmpty { obj[k] = parseFlagValue(item["value"] ?? "") }
        }
        saveRaw(obj)
        let cfg = AppConfig.load()
        if !obj.isEmpty { cfg.setMod("fastFlags", true); cfg.save() }
        let version = RobloxEnv.selected(cfg)
        let enabled = cfg.modOn("fastFlags")
        let applied = enabled && !obj.isEmpty && applyToVersion(version)
        Log.info("flags", "imported \(valid.count) flags (\(merge ? "merged" : "replaced")), skipped \(issues.count)")
        return ["flags": toListOrdered(obj), "path": AppPaths.flagsFile, "targetPath": clientTargetPath(version),
                "enabled": enabled, "saved": true, "applied": applied, "count": obj.count,
                "imported": valid.count, "skipped": issues.count, "issues": Array(issues.prefix(20)),
                "message": "Imported \(valid.count) flag" + (valid.count == 1 ? "" : "s") + (issues.isEmpty ? "." : ", skipped \(issues.count) invalid.")]
    }

    static func clearPayload() -> JD {
        let cfg = AppConfig.load()
        saveRaw([:])
        let version = RobloxEnv.selected(cfg)
        let enabled = cfg.modOn("fastFlags")
        var clearedClient = false
        if let version = version, !Util.robloxRunning() {
            do {
                let target = clientTargetPath(version)
                try FileManager.default.createDirectory(atPath: (target as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
                let tmp = target + ".tmp"
                try Data("{}".utf8).write(to: URL(fileURLWithPath: tmp))
                if FileManager.default.fileExists(atPath: target) { try FileManager.default.removeItem(atPath: target) }
                try FileManager.default.moveItem(atPath: tmp, toPath: target)
                clearedClient = true
            } catch { Log.warn("flags", "could not clear client flags: \(error.localizedDescription)") }
        }
        Log.info("flags", "all flags cleared")
        return ["flags": [Any](), "path": AppPaths.flagsFile, "targetPath": clientTargetPath(version),
                "enabled": enabled, "saved": true, "applied": clearedClient, "count": 0, "message": "All flags removed."]
    }

    static func savePayload(_ flags: [[String: String]]) throws -> JD {
        for f in flags {
            let k = (f["key"] ?? "").trimmingCharacters(in: .whitespaces)
            if !k.isEmpty { try validate(k, f["value"] ?? "") }
        }
        let obj = toDict(flags)
        saveRaw(obj)
        let cfg = AppConfig.load()
        if !obj.isEmpty { cfg.setMod("fastFlags", true); cfg.save() }
        let version = RobloxEnv.selected(cfg)
        let enabled = cfg.modOn("fastFlags")
        let applied = enabled && !obj.isEmpty && applyToVersion(version)
        Log.info("flags", "saved \(obj.count) flags to \(AppPaths.flagsFile)")
        return ["flags": toListOrdered(obj), "path": AppPaths.flagsFile, "targetPath": clientTargetPath(version),
                "enabled": enabled, "saved": true, "applied": applied, "count": obj.count]
    }
}

// MARK: - mods + overlay (into Roblox.app/Contents/Resources)

enum ModsService {
    static func buildMods(_ cfg: AppConfig) -> [Any] {
        func mod(_ id: String, _ title: String, _ desc: String, _ icon: String, _ kind: String, _ folder: String, _ filter: String) -> JD {
            ["id": id, "title": title, "description": desc, "icon": icon, "hasSettings": true,
             "settingsKind": kind, "enabled": cfg.modOn(id),
             "asset": ["file": "", "rel": "", "preview": "", "size": 0] as JD,
             "assetFolder": folder, "filterLabel": filter]
        }
        return [
            mod("fastFlags", "FastFlag Editor", "Edit ClientAppSettings.json without touching the client files.", "sliders", "flags", "content", "Flags"),
            mod("emojiChanger", "Emoji Changer", "Replace the chat emoji font with Twemoji, Windows or Catmoji.", "emoji", "emoji", "content/fonts", "Fonts"),
            mod("soundChanger", "Sound Changer", "Replace the sounds shipped with Roblox by your own audio.", "sound", "sounds", "content/sounds", "Audio"),
            mod("cursorChanger", "Cursor Changer", "Swap the pointer and keep it inside the Roblox window.", "cursor", "cursor", "content/textures/Cursors/KeyboardMouse", "PNG cursors"),
        ]
    }

    static func toggle(_ cfg: AppConfig, _ id: String, _ enabled: Bool) throws -> JD {
        if !AppConfig.modIds.contains(id) { throw fail("Unknown mod.") }
        cfg.setMod(id, enabled)
        cfg.save()
        Log.info("mods", "\(id) \(enabled ? "enabled" : "disabled")")
        return ["mods": buildMods(cfg), "id": id, "enabled": enabled]
    }

    static func pickAsset(_ cfg: AppConfig, _ id: String) throws -> JD {
        // The Windows build has no image-asset mods wired (AssetRel is empty), so this stays rejected.
        throw fail("That mod does not take an image.")
    }

    static func clearAsset(_ cfg: AppConfig, _ id: String) -> JD {
        ["canceled": false, "mods": buildMods(cfg)]
    }

    static func ensureModDirs() {
        for dir in [AppPaths.mods + "/content/fonts", AppPaths.mods + "/content/sky", AppPaths.mods + "/content/sounds",
                    AppPaths.mods + "/" + ModCatalog.cursorDirRel] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        }
        let readme = AppPaths.mods + "/README.txt"
        if !FileManager.default.fileExists(atPath: readme) {
            try? "Dragon Strap Mods overlay\n\nFiles under content/ in this folder are copied over the selected Roblox version\nright before Roblox starts. Manage them from the Mods tab in Dragon Strap.\n"
                .write(toFile: readme, atomically: true, encoding: .utf8)
        }
    }
}

struct OverlayResult { var copied = 0; var restored = 0; var backedUp = 0; var skipped = 0; var issues: [String] = [] }

enum Overlay {
    static func backupRoot(_ v: VersionEntry) -> String {
        AppPaths.backupDir + "/" + Util.backupKey(v.path) + "-" + v.folder
    }

    static func activeFiles(_ cfg: AppConfig) -> [String: String] {
        var map: [String: String] = [:]
        if cfg.modOn("emojiChanger") {
            let font = AppPaths.mods + "/" + ModCatalog.emojiRel
            if FileManager.default.fileExists(atPath: font) { map[ModCatalog.emojiRel] = font }
        }
        if cfg.modOn("soundChanger") {
            for slot in ModCatalog.soundSlots where cfg.sounds[slot.id] != nil {
                let src = AppPaths.mods + "/" + ModCatalog.soundsRel + "/" + slot.file
                if FileManager.default.fileExists(atPath: src) { map[ModCatalog.soundsRel + "/" + slot.file] = src }
            }
        }
        if cfg.modOn("cursorChanger") && cfg.cursorStyle != "default" {
            let near = AppPaths.mods + "/" + ModCatalog.cursorDirRel + "/" + ModCatalog.cursorFileNear
            let far = AppPaths.mods + "/" + ModCatalog.cursorDirRel + "/" + ModCatalog.cursorFileFar
            if FileManager.default.fileExists(atPath: near) {
                map[ModCatalog.cursorDirRel + "/" + ModCatalog.cursorFileNear] = near
                map["content/textures/ArrowCursor.png"] = near
            }
            if FileManager.default.fileExists(atPath: far) {
                map[ModCatalog.cursorDirRel + "/" + ModCatalog.cursorFileFar] = far
                map["content/textures/ArrowFarCursor.png"] = far
            }
        }
        return map
    }

    static func cursorFilesPresent(_ v: VersionEntry) -> Bool {
        let near = v.resourcesPath + "/" + ModCatalog.cursorDirRel + "/" + ModCatalog.cursorFileNear
        let modNear = AppPaths.mods + "/" + ModCatalog.cursorDirRel + "/" + ModCatalog.cursorFileNear
        return Util.sameFile(near, modNear)
    }

    static func applyMods(_ cfg: AppConfig, _ version: VersionEntry) -> OverlayResult {
        var result = OverlayResult()
        let backupRoot = backupRoot(version)
        let active = activeFiles(cfg)
        let resRoot = version.resourcesPath
        Log.info("overlay", "version \(version.folder) -> \(resRoot)")
        Log.info("overlay", "mods " + AppConfig.modIds.map { "\($0)=\(cfg.modOn($0) ? "on" : "off")" }.joined(separator: " "))

        for (rel, src) in active {
            let target = resRoot + "/" + rel
            do {
                if !FileManager.default.fileExists(atPath: target) {
                    try Util.copyAtomic(src, target)
                    result.copied += 1
                    continue
                }
                if Util.sameFile(target, src) { result.skipped += 1; continue }
                let backup = backupRoot + "/" + rel
                if !FileManager.default.fileExists(atPath: backup) {
                    try Util.copyAtomic(target, backup)
                    result.backedUp += 1
                }
                try Util.copyAtomic(src, target)
                if !Util.sameFile(src, target) { throw fail("copy verification failed") }
                result.copied += 1
            } catch let e as DSFailure {
                result.issues.append("\(rel): \(e.message)")
            } catch {
                result.issues.append("\(rel): \(error.localizedDescription)")
            }
        }

        if FileManager.default.fileExists(atPath: backupRoot),
           let en = FileManager.default.enumerator(atPath: backupRoot) {
            var backups: [String] = []
            for case let p as String in en { backups.append(p) }
            for rel in backups {
                let backup = backupRoot + "/" + rel
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: backup, isDirectory: &isDir), isDir.boolValue { continue }
                if active[rel] != nil { continue }
                do {
                    let target = resRoot + "/" + rel
                    if !Util.sameFile(target, backup) {
                        try Util.copyAtomic(backup, target)
                        result.restored += 1
                    }
                    try FileManager.default.removeItem(atPath: backup)
                } catch {
                    result.issues.append("\(rel): \(error.localizedDescription)")
                }
            }
            pruneEmpty(backupRoot)
        }
        Log.info("overlay", "done: copied=\(result.copied) restored=\(result.restored) backedUp=\(result.backedUp) skipped=\(result.skipped) issues=\(result.issues.count)")
        return result
    }

    private static func pruneEmpty(_ root: String) {
        guard let en = FileManager.default.enumerator(atPath: root) else { return }
        var dirs: [String] = []
        for case let p as String in en { dirs.append(p) }
        for p in dirs.sorted(by: { $0.count > $1.count }) {
            let full = root + "/" + p
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: full, isDirectory: &isDir), isDir.boolValue,
               (try? FileManager.default.contentsOfDirectory(atPath: full))?.isEmpty == true {
                try? FileManager.default.removeItem(atPath: full)
            }
        }
        if (try? FileManager.default.contentsOfDirectory(atPath: root))?.isEmpty == true {
            try? FileManager.default.removeItem(atPath: root)
        }
    }
}
