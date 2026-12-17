import Foundation

// Optimize tweaks + GlobalBasicSettings editor.
// The XML is edited as text on purpose: these files are simple scalar
// elements (<int name="FramerateCap">9999</int>) and a regex replace is the
// smallest correct edit that preserves everything Roblox wrote.

struct TweakOption { var value: String; var label: String; var flags: [String: String] }
struct TweakDef { var id: String; var title: String; var description: String; var group: String; var options: [TweakOption] }

enum OptimizeService {
    private static func f(_ k: String, _ v: String) -> [String: String] { [k: v] }

    static let tweaks: [TweakDef] = [
        TweakDef(id: "renderer", title: "Renderer", description: "Which graphics API the client prefers for drawing the game.", group: "Rendering", options: [
            TweakOption(value: "", label: "Roblox default", flags: [:]),
            TweakOption(value: "vulkan", label: "Vulkan", flags: f("FFlagDebugGraphicsPreferVulkan", "True")),
            TweakOption(value: "opengl", label: "OpenGL", flags: f("FFlagDebugGraphicsPreferOpenGL", "True")),
            TweakOption(value: "metal", label: "Metal", flags: f("FFlagDebugGraphicsPreferMetal", "True")),
        ]),
        TweakDef(id: "msaa", title: "Anti-aliasing", description: "Forces the number of MSAA samples used for edge smoothing.", group: "Rendering", options: [
            TweakOption(value: "", label: "Roblox default", flags: [:]),
            TweakOption(value: "1", label: "1x (off)", flags: f("FIntDebugForceMSAASamples", "1")),
            TweakOption(value: "2", label: "2x", flags: f("FIntDebugForceMSAASamples", "2")),
            TweakOption(value: "4", label: "4x", flags: f("FIntDebugForceMSAASamples", "4")),
        ]),
        TweakDef(id: "qualityLevel", title: "Graphics quality", description: "Overrides the in-game graphics quality level (1 lowest, 10 highest).", group: "Rendering", options: [
            TweakOption(value: "", label: "Roblox default", flags: [:]),
            TweakOption(value: "1", label: "Level 1", flags: f("DFIntDebugFRMQualityLevelOverride", "1")),
            TweakOption(value: "3", label: "Level 3", flags: f("DFIntDebugFRMQualityLevelOverride", "3")),
            TweakOption(value: "5", label: "Level 5", flags: f("DFIntDebugFRMQualityLevelOverride", "5")),
            TweakOption(value: "10", label: "Level 10", flags: f("DFIntDebugFRMQualityLevelOverride", "10")),
        ]),
        TweakDef(id: "textureQuality", title: "Texture quality", description: "Texture streaming fidelity budget — how much texture detail the client keeps loaded. Full detail keeps high-res textures; lowest sheds them sooner.", group: "Rendering", options: [
            TweakOption(value: "", label: "Roblox default", flags: [:]),
            TweakOption(value: "0", label: "Lowest", flags: f("FIntTextureStreamingFidelityBudgetPercent", "0")),
            TweakOption(value: "50", label: "Balanced", flags: f("FIntTextureStreamingFidelityBudgetPercent", "50")),
            TweakOption(value: "100", label: "Full detail", flags: f("FIntTextureStreamingFidelityBudgetPercent", "100")),
        ]),
        TweakDef(id: "grassMovement", title: "Grass movement", description: "Reduces or scales grass movement in Roblox for performance or visual comfort.", group: "Performance", options: [
            TweakOption(value: "", label: "Roblox default", flags: [:]),
            TweakOption(value: "0", label: "No movement", flags: f("FIntGrassMovementReducedMotionFactor", "0")),
            TweakOption(value: "50", label: "Reduced", flags: f("FIntGrassMovementReducedMotionFactor", "50")),
            TweakOption(value: "100", label: "Full movement", flags: f("FIntGrassMovementReducedMotionFactor", "100")),
        ]),
        TweakDef(id: "grass", title: "Terrain grass", description: "Stops the client from drawing grass blades.", group: "Performance", options: [
            TweakOption(value: "", label: "Roblox default", flags: [:]),
            TweakOption(value: "off", label: "Hidden", flags: ["FIntFRMMinGrassDistance": "0", "FIntFRMMaxGrassDistance": "0"]),
        ]),
        TweakDef(id: "fpsCap", title: "Framerate cap", description: "Caps how many frames per second the task scheduler targets.", group: "Performance", options: [
            TweakOption(value: "", label: "Roblox default", flags: [:]),
            TweakOption(value: "60", label: "60 FPS", flags: f("DFIntTaskSchedulerTargetFps", "60")),
            TweakOption(value: "120", label: "120 FPS", flags: f("DFIntTaskSchedulerTargetFps", "120")),
            TweakOption(value: "144", label: "144 FPS", flags: f("DFIntTaskSchedulerTargetFps", "144")),
            TweakOption(value: "240", label: "240 FPS", flags: f("DFIntTaskSchedulerTargetFps", "240")),
            TweakOption(value: "unlimited", label: "Unlimited", flags: f("DFIntTaskSchedulerTargetFps", "9999")),
        ]),
        TweakDef(id: "lod", title: "Mesh detail distance", description: "Pushes out the distance where CSG meshes drop to lower detail.", group: "Performance", options: [
            TweakOption(value: "", label: "Roblox default", flags: [:]),
            TweakOption(value: "far", label: "Farther", flags: ["DFIntCSGLevelOfDetailSwitchingDistance": "100", "DFIntCSGLevelOfDetailSwitchingDistanceL12": "200", "DFIntCSGLevelOfDetailSwitchingDistanceL23": "300", "DFIntCSGLevelOfDetailSwitchingDistanceL34": "400"]),
        ]),
        TweakDef(id: "sky", title: "Sky", description: "Replaces the sky gradient with a flat grey colour.", group: "Interface", options: [
            TweakOption(value: "", label: "Roblox default", flags: [:]),
            TweakOption(value: "gray", label: "Flat grey", flags: f("FFlagDebugSkyGray", "True")),
        ]),
        TweakDef(id: "manualFullscreen", title: "Alt+Enter fullscreen", description: "Makes Alt+Enter toggle fullscreen manually instead of the client deciding.", group: "Interface", options: [
            TweakOption(value: "", label: "Roblox default", flags: [:]),
            TweakOption(value: "on", label: "Manual", flags: f("FFlagHandleAltEnterFullscreenManually", "True")),
        ]),
        TweakDef(id: "fpsCounter", title: "FPS counter", description: "Shows the client's built-in frames-per-second counter.", group: "Interface", options: [
            TweakOption(value: "", label: "Roblox default", flags: [:]),
            TweakOption(value: "on", label: "Show", flags: f("FFlagDebugDisplayFPS", "True")),
        ]),
        TweakDef(id: "dpiScale", title: "Windows display scaling", description: "Lets the client ignore the Windows DPI scale factor.", group: "Interface", options: [
            TweakOption(value: "", label: "Roblox default", flags: [:]),
            TweakOption(value: "off", label: "Ignore", flags: f("DFFlagDisableDPIScale", "True")),
        ]),
    ]

    private static func normalize(_ v: String) -> String {
        v.lowercased() == "true" ? "true" : (v.lowercased() == "false" ? "false" : v)
    }
    private static func flagMatches(_ raw: JD, _ key: String, _ expected: String) -> Bool {
        guard let node = raw[key] else { return false }
        return normalize(valueToString(node)) == normalize(expected)
    }
    private static func currentValue(_ tweak: TweakDef, _ raw: JD) -> String {
        for opt in tweak.options where !opt.value.isEmpty && !opt.flags.isEmpty {
            if opt.flags.allSatisfy({ flagMatches(raw, $0.key, $0.value) }) { return opt.value }
        }
        return ""
    }

    static func currentValues() -> [String: String] {
        let raw = FlagsService.loadRaw()
        var m: [String: String] = [:]
        for t in tweaks { m[t.id] = currentValue(t, raw) }
        return m
    }

    private static func readReport(totalFlags: Int) -> (found: Bool, denied: Int) {
        if totalFlags == 0 { return (false, 0) }
        let logs = AppPaths.robloxLogs
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: logs) else { return (false, 0) }
        let logFiles = items.filter { $0.hasSuffix(".log") }.sorted { a, b in
            let da = (try? FileManager.default.attributesOfItem(atPath: logs + "/" + a)[.modificationDate] as? Date) ?? .distantPast
            let db = (try? FileManager.default.attributesOfItem(atPath: logs + "/" + b)[.modificationDate] as? Date) ?? .distantPast
            return (da ?? .distantPast) > (db ?? .distantPast)
        }
        guard let latest = logFiles.first, let data = FileManager.default.contents(atPath: logs + "/" + latest) else { return (false, 0) }
        let text: String
        if data.count > 2 * 1024 * 1024 { text = String(data: data.suffix(2 * 1024 * 1024), encoding: .utf8) ?? "" }
        else { text = String(data: data, encoding: .utf8) ?? "" }
        let raw = FlagsService.loadRaw()
        let denyWords = ["refused", "refuse", "denied", "ignored", "not allowed", "disallowed", "invalid", "dropped"]
        var denied = 0
        for key in raw.keys {
            var searchFrom = text.startIndex
            var foundDeny = false
            while let r = text.range(of: key, range: searchFrom..<text.endIndex) {
                let lo = text.index(r.lowerBound, offsetBy: -120, limitedBy: text.startIndex) ?? text.startIndex
                let hi = text.index(r.upperBound, offsetBy: 120, limitedBy: text.endIndex) ?? text.endIndex
                let window = String(text[lo..<hi]).lowercased()
                if denyWords.contains(where: { window.contains($0) }) { foundDeny = true; break }
                searchFrom = r.upperBound
            }
            if foundDeny { denied += 1 }
        }
        return (true, denied)
    }

    static func getPayload() -> JD {
        let raw = FlagsService.loadRaw()
        let report = readReport(totalFlags: raw.count)
        let tweaksJson: [Any] = tweaks.map { t in
            let value = currentValue(t, raw)
            var status = ""
            if !value.isEmpty && report.found, let opt = t.options.first(where: { $0.value == value }), !opt.flags.isEmpty {
                status = opt.flags.allSatisfy { flagMatches(raw, $0.key, $0.value) } ? "applied" : ""
            }
            return ["id": t.id, "title": t.title, "description": t.description, "group": t.group,
                    "kind": "choice", "value": value, "status": status,
                    "options": t.options.map { ["value": $0.value, "label": $0.label] as JD }] as JD
        }
        return ["tweaks": tweaksJson, "display": readDisplay(),
                "report": ["found": report.found, "total": raw.count, "accepted": raw.count - report.denied, "denied": report.denied] as JD,
                "flagsPath": AppPaths.flagsFile]
    }

    @discardableResult
    static func set(_ cfg: AppConfig, _ id: String, _ value: String) throws -> JD {
        guard let tweak = tweaks.first(where: { $0.id == id }) else { throw fail("Unknown optimization option.") }
        var raw = FlagsService.loadRaw()
        for key in Set(tweak.options.flatMap { $0.flags.keys }) { raw.removeValue(forKey: key) }
        if !value.isEmpty {
            guard let opt = tweak.options.first(where: { $0.value == value }) else { throw fail("Unknown option value.") }
            for (k, v) in opt.flags { raw[k] = parseFlagValue(v) }
            cfg.setMod("fastFlags", true)
            cfg.save()
        }
        FlagsService.saveRaw(raw)
        Log.info("opt", "\(id) = \(value.isEmpty ? "default" : value)")
        let version = RobloxEnv.selected(cfg)
        if cfg.modOn("fastFlags") { _ = FlagsService.applyToVersion(version) }
        var payload = getPayload()
        payload["saved"] = true
        payload["mods"] = ModsService.buildMods(cfg)
        return payload
    }

    // ---- GlobalBasicSettings_13.xml ----

    private static func readXmlText() -> String? {
        guard AppPaths.robloxGlobalSettingsExists,
              let d = FileManager.default.contents(atPath: AppPaths.robloxGlobalSettings) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private static func entryRx() -> NSRegularExpression {
        try! NSRegularExpression(pattern: #"<(int|bool|string|float)\s+name="([^"]+)"\s*>([^<]*)</\1>"#)
    }

    static func globalSettingsList() -> JD {
        var entries: [Any] = []
        if let text = readXmlText() {
            let rx = entryRx()
            for m in rx.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                func g(_ i: Int) -> String { Range(m.range(at: i), in: text).map { String(text[$0]) } ?? "" }
                entries.append(["name": g(2), "kind": g(1), "value": g(3)] as JD)
            }
        }
        return ["entries": entries, "path": AppPaths.robloxGlobalSettings, "available": AppPaths.robloxGlobalSettingsExists]
    }

    static func readDisplay() -> JD {
        var width = 0, height = 0, cap = 0
        let available = AppPaths.robloxGlobalSettingsExists
        if let text = readXmlText() {
            for e in (globalSettingsList()["entries"] as? [Any]) ?? [] {
                let o = jdict(e)
                if jstr(o, "name") == "FramerateCap" { cap = Int(jstr(o, "value")) ?? 0 }
            }
            // StartScreenSize is a Vector2 with child X/Y elements.
            if let r = text.range(of: "StartScreenSize") {
                let tail = text[r.lowerBound...]
                if let x = tail.range(of: "<X>"), let xe = tail[x.upperBound...].range(of: "</X>") {
                    width = Int(tail[x.upperBound..<xe.lowerBound]) ?? 0
                }
                if let y = tail.range(of: "<Y>"), let ye = tail[y.upperBound...].range(of: "</Y>") {
                    height = Int(tail[y.upperBound..<ye.lowerBound]) ?? 0
                }
            }
        }
        return ["width": width, "height": height, "framecap": cap, "available": available,
                "path": (AppPaths.robloxGlobalSettings as NSString).lastPathComponent]
    }

    private static func replaceEntry(_ text: String, kind: String, name: String, value: String) -> String {
        let pat = "<\(kind)\\s+name=\"\(NSRegularExpression.escapedPattern(for: name))\"\\s*>[^<]*</\(kind)>"
        let rx = try! NSRegularExpression(pattern: pat)
        let replaced = rx.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                                   withTemplate: "<\(kind) name=\"\(name)\">\(value)</\(kind)>")
        return replaced
    }

    private static func defaultGlobalSettingsXml() -> String {
        """
        <?xml version="1.0" encoding="utf-8"?>
        <roblox xmlns:xmime="http://www.w3.org/2005/05/xmlmime" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:noNamespaceSchemaLocation="http://www.roblox.com/roblox.xsd" version="4"><External>nil</External><Item class="UserGameSettings" referent="RBXFS0000000000000000000000000001"><Properties><int name="FramerateCap">9999</int><Vector2 name="StartScreenSize"><X>1280</X><Y>720</Y></Vector2></Properties></Item></roblox>
        """
    }

    static func saveDisplay(_ cfg: AppConfig, _ width: Int, _ height: Int, _ framecap: Int) throws -> JD {
        if width < 0 || height < 0 || framecap < 0 { throw fail("Those numbers cannot be negative.") }
        if (width == 0) != (height == 0) { throw fail("Set both width and height, or leave both blank.") }
        if width > 0 && (width < 640 || width > 7680 || height < 360 || height > 4320) {
            throw fail("Window size must be between 640x360 and 7680x4320.")
        }
        if framecap > 9999 { throw fail("FPS cap must be 9999 or lower.") }
        if Util.robloxRunning() { throw fail("Close Roblox before changing its window settings.") }
        var text = readXmlText() ?? defaultGlobalSettingsXml()
        if framecap > 0 {
            if text.contains("name=\"FramerateCap\"") {
                text = replaceEntry(text, kind: "int", name: "FramerateCap", value: "\(framecap)")
            } else if let r = text.range(of: "<Properties>") {
                text.insert(contentsOf: "<int name=\"FramerateCap\">\(framecap)</int>", at: r.upperBound)
            }
        }
        if width > 0 {
            func replaceXY(_ tag: String, _ v: Int, _ inText: String) -> String {
                guard let head = inText.range(of: "StartScreenSize") else { return inText }
                let pat = "<\(tag)>([^<]*)</\(tag)>"
                let rx = try! NSRegularExpression(pattern: pat)
                let tailRange = NSRange(head.lowerBound..., in: inText)
                if rx.firstMatch(in: inText, range: tailRange) != nil {
                    return rx.stringByReplacingMatches(in: inText, range: tailRange, withTemplate: "<\(tag)>\(v)</\(tag)>")
                }
                return inText
            }
            text = replaceXY("X", width, text)
            text = replaceXY("Y", height, text)
        }
        let target = AppPaths.robloxGlobalSettings
        try FileManager.default.createDirectory(atPath: (target as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        let tmp = target + ".tmp"
        try text.write(toFile: tmp, atomically: false, encoding: .utf8)
        if FileManager.default.fileExists(atPath: target) { try FileManager.default.removeItem(atPath: target) }
        try FileManager.default.moveItem(atPath: tmp, toPath: target)
        Log.info("opt", "window \(width > 0 ? "\(width)x\(height)" : "kept") cap \(framecap)")
        return getPayload()
    }

    static func globalSettingsSet(_ name: String, _ value: String) throws -> JD {
        if Util.robloxRunning() { throw fail("Close Roblox before changing its global settings.") }
        guard let text = readXmlText() else { throw fail("Roblox's settings file does not exist yet — launch Roblox once first.") }
        let entries = (globalSettingsList()["entries"] as? [Any]) ?? []
        guard let hit = entries.first(where: { jstr(jdict($0), "name") == name }) else { throw fail("Unknown global setting: " + name) }
        let kind = jstr(jdict(hit), "kind")
        let v = value.trimmingCharacters(in: .whitespaces)
        switch kind {
        case "int":
            if Int64(v) == nil { throw fail("\(name) is an integer setting.") }
        case "float":
            if Double(v) == nil { throw fail("\(name) is a decimal setting.") }
        case "bool":
            if v.lowercased() != "true" && v.lowercased() != "false" { throw fail("\(name) is true/false.") }
        default: break
        }
        let newText = replaceEntry(text, kind: kind, name: name, value: kind == "bool" ? v.lowercased() : v)
        let target = AppPaths.robloxGlobalSettings
        let tmp = target + ".tmp"
        try newText.write(toFile: tmp, atomically: false, encoding: .utf8)
        if FileManager.default.fileExists(atPath: target) { try FileManager.default.removeItem(atPath: target) }
        try FileManager.default.moveItem(atPath: tmp, toPath: target)
        Log.info("opt", "global setting \(name) = \(v)")
        return globalSettingsList()
    }
}

// MARK: - setups (built-in presets + custom)

struct SetupDef {
    var id = ""; var name = ""; var tagline = ""; var description = ""; var accent = "#ff4d3a"; var icon = "flame"
    var builtin = true
    var tweaks: [(id: String, value: String)] = []
    var mods: [String: Bool] = [:]
    var width = 0; var height = 0; var framecap = 0
    var active = false

    func dict() -> JD {
        ["id": id, "name": name, "tagline": tagline, "description": description, "accent": accent, "icon": icon,
         "builtin": builtin, "active": active,
         "tweaks": tweaks.map { ["id": $0.id, "value": $0.value] as JD },
         "mods": mods, "width": width, "height": height, "framecap": framecap]
    }
    static func fromDict(_ d: JD) -> SetupDef {
        var s = SetupDef()
        s.id = jstr(d, "id"); s.name = jstr(d, "name"); s.tagline = jstr(d, "tagline"); s.description = jstr(d, "description")
        s.accent = jstr(d, "accent"); s.icon = jstr(d, "icon"); s.builtin = jbool(d, "builtin")
        s.tweaks = ((d["tweaks"] as? [Any]) ?? []).map { (jstr(jdict($0), "id"), jstr(jdict($0), "value")) }
        if let m = d["mods"] as? JD { for (k, v) in m { s.mods[k] = (v as? NSNumber)?.boolValue ?? false } }
        s.width = jint(d, "width"); s.height = jint(d, "height"); s.framecap = jint(d, "framecap")
        return s
    }
}

enum SetupsService {
    private static let gate = NSLock()

    private static func builtin(_ id: String, _ name: String, _ tag: String, _ desc: String, _ accent: String, _ icon: String,
                                _ tweaks: [String: String], _ modsOn: [String], _ w: Int = 0, _ h: Int = 0, _ cap: Int = 0) -> SetupDef {
        var s = SetupDef(id: id, name: name, tagline: tag, description: desc, accent: accent, icon: icon, builtin: true, width: w, height: h, framecap: cap)
        s.tweaks = OptimizeService.tweaks.map { ($0.id, tweaks[$0.id] ?? "") }
        for m in AppConfig.modIds { s.mods[m] = modsOn.contains(m) }
        return s
    }

    static func builtins() -> [SetupDef] {
        [
            builtin("pvp", "Dragon PvP", "Competitive edge",
                    "Maximum frames, stripped visuals, sharp input. Built for ranked fights and tight movement.",
                    "#ff4d3a", "sword",
                    ["msaa": "1", "qualityLevel": "1", "textureQuality": "0", "grass": "off", "fpsCap": "240", "manualFullscreen": "on", "fpsCounter": "on", "dpiScale": "off"],
                    ["fastFlags"]),
            builtin("smooth", "Smooth FPS", "Low-end and laptop friendly",
                    "Trades visuals for stable frame times. Drops the window to 720p with a calm 120 FPS target.",
                    "#ff9f1c", "bolt",
                    ["msaa": "1", "qualityLevel": "1", "textureQuality": "0", "grass": "off", "fpsCap": "120", "sky": "gray", "fpsCounter": "on", "dpiScale": "off"],
                    ["fastFlags"], 1280, 720, 120),
            builtin("cinematic", "Cinematic High", "Full eye candy",
                    "Top quality, 4x anti-aliasing and a frame cap that keeps the picture calm and sharp.",
                    "#c084fc", "gem",
                    ["msaa": "4", "qualityLevel": "10", "textureQuality": "100", "lod": "far", "fpsCap": "144", "fpsCounter": "on"],
                    ["fastFlags"], 1920, 1080, 144),
            builtin("clean", "Clean Slate", "Stock Roblox",
                    "Wipes every optimization and switches every mod off. Roblox runs exactly as it ships.",
                    "#9ca3af", "refresh", [:], []),
        ]
    }

    static func loadCustom() -> [SetupDef] {
        guard let data = FileManager.default.contents(atPath: AppPaths.setupsFile), let a = jparse(data) as? [Any] else { return [] }
        return a.map { SetupDef.fromDict(jdict($0)) }
    }
    static func saveCustom(_ list: [SetupDef]) {
        if let data = try? JSONSerialization.data(withJSONObject: list.map { $0.dict() }, options: [.prettyPrinted, .sortedKeys]) {
            let tmp = AppPaths.setupsFile + ".tmp"
            try? data.write(to: URL(fileURLWithPath: tmp))
            if FileManager.default.fileExists(atPath: AppPaths.setupsFile) { try? FileManager.default.removeItem(atPath: AppPaths.setupsFile) }
            try? FileManager.default.moveItem(atPath: tmp, toPath: AppPaths.setupsFile)
        }
    }

    static func all() -> [SetupDef] {
        gate.lock(); defer { gate.unlock() }
        return builtins() + loadCustom().filter { !$0.id.isEmpty && !$0.builtin }
    }
    static func find(_ id: String) -> SetupDef? {
        all().first { $0.id.lowercased() == id.lowercased() }
    }

    private static func isActive(_ def: SetupDef, _ current: [String: String], _ cfg: AppConfig) -> Bool {
        for t in OptimizeService.tweaks {
            let wanted = def.tweaks.first { $0.id == t.id }?.value ?? ""
            if wanted != (current[t.id] ?? "") { return false }
        }
        for m in AppConfig.modIds {
            if (def.mods[m] ?? false) != cfg.modOn(m) { return false }
        }
        return true
    }

    static func listPayload(_ cfg: AppConfig) -> JD {
        let current = OptimizeService.currentValues()
        var list = builtins() + loadCustom().filter { !$0.id.isEmpty && !$0.builtin }
        for i in list.indices { list[i].active = isActive(list[i], current, cfg) }
        return ["setups": list.map { $0.dict() }]
    }

    static func apply(_ cfg: AppConfig, _ id: String) throws -> JD {
        guard let def = find(id) else { throw fail("That setup no longer exists.") }
        var issues: [String] = []
        for tweak in OptimizeService.tweaks {
            let value = def.tweaks.first { $0.id == tweak.id }?.value ?? ""
            do { _ = try OptimizeService.set(cfg, tweak.id, value) }
            catch let e as DSFailure { Log.warn("setups", "\(def.id) tweak \(tweak.id): \(e.message)"); issues.append("\(tweak.title): \(e.message)") }
            catch { issues.append("\(tweak.title): \(error.localizedDescription)") }
        }
        for m in AppConfig.modIds {
            do { _ = try ModsService.toggle(cfg, m, def.mods[m] ?? false) }
            catch { issues.append("\(m): \(error.localizedDescription)") }
        }
        if def.width > 0 || def.height > 0 || def.framecap > 0 {
            do { _ = try OptimizeService.saveDisplay(cfg, def.width, def.height, def.framecap) }
            catch let e as DSFailure { issues.append("Window: \(e.message)") }
            catch { issues.append("Window: \(error.localizedDescription)") }
        }
        Log.info("setups", "\(def.id) applied (\(issues.count) issues)")
        var result = Backend.initPayload()
        result["message"] = "\(def.name) is dialed in. Launch Roblox to feel it."
        result["issues"] = issues
        return result
    }

    static func saveCurrent(_ cfg: AppConfig, _ name: String, _ description: String) throws -> JD {
        let n = name.trimmingCharacters(in: .whitespaces)
        if n.count < 2 { throw fail("Give the setup a name first.") }
        if n.count > 40 { throw fail("Keep the name under 40 characters.") }
        let current = OptimizeService.currentValues()
        var def = SetupDef(id: "custom-" + String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(10)).lowercased(),
                           name: n, tagline: "My setup",
                           description: description.trimmingCharacters(in: .whitespaces).isEmpty
                               ? "Your own mix of tweaks and mods, saved from the current state."
                               : description.trimmingCharacters(in: .whitespaces),
                           accent: "#4ade80", icon: "star", builtin: false)
        def.tweaks = OptimizeService.tweaks.map { ($0.id, current[$0.id] ?? "") }
        for m in AppConfig.modIds { def.mods[m] = cfg.modOn(m) }
        gate.lock()
        var custom = loadCustom()
        custom.removeAll { $0.name.lowercased() == n.lowercased() }
        custom.append(def)
        saveCustom(custom)
        gate.unlock()
        Log.info("setups", "saved custom \(def.id) '\(n)'")
        var payload = listPayload(cfg)
        payload["message"] = "\(n) was saved to your setups."
        return payload
    }

    static func delete(_ cfg: AppConfig, _ id: String) throws -> JD {
        gate.lock(); defer { gate.unlock() }
        var custom = loadCustom()
        let before = custom.count
        custom.removeAll { $0.id.lowercased() == id.lowercased() }
        if custom.count == before { throw fail("Built-in setups cannot be deleted.") }
        saveCustom(custom)
        Log.info("setups", "deleted custom \(id)")
        var payload = listPayload(cfg)
        payload["message"] = "Setup removed."
        return payload
    }
}
