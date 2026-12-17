import Foundation

// Headless backend self-test (`DragonStrapMac --selftest`), run in CI on a
// macOS runner against a fake Roblox.app fixture in a temp HOME. Exercises
// the real Backend.handle dispatch the UI uses. Prints PASS/FAIL per check
// and exits non-zero on any failure. No GUI, network only for shape checks
// that fail soft.

enum SelfTest {
    static var failures = 0
    static var passes = 0

    static func check(_ name: String, _ cond: Bool, _ detail: String = "") {
        if cond { passes += 1; print("SELFTEST PASS \(name) \(detail)") }
        else { failures += 1; print("SELFTEST FAIL \(name) \(detail)") }
    }

    static func run() -> Int32 {
        let fm = FileManager.default
        let home = AppPaths.home
        print("SELFTEST home=\(home) ui=\(UiLocator.dir())")
        AppPaths.ensure()
        ModsService.ensureModDirs()

        // --- fixture: fake Roblox.app ---
        let appRoot = home + "/Applications/Roblox.app"
        let macosDir = appRoot + "/Contents/MacOS"
        let resDir = appRoot + "/Contents/Resources"
        try? fm.createDirectory(atPath: macosDir, withIntermediateDirectories: true)
        try? fm.createDirectory(atPath: resDir + "/content/sounds", withIntermediateDirectories: true)
        try? fm.createDirectory(atPath: resDir + "/content/fonts", withIntermediateDirectories: true)
        try? fm.createDirectory(atPath: resDir + "/content/textures/Cursors/KeyboardMouse", withIntermediateDirectories: true)
        let plist = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0"><dict>
        <key>CFBundleIdentifier</key><string>com.roblox.RobloxPlayer</string>
        <key>CFBundleShortVersionString</key><string>2.700.0</string>
        </dict></plist>
        """
        try? plist.write(toFile: appRoot + "/Contents/Info.plist", atomically: true, encoding: .utf8)
        try? Data("dummy-exe".utf8).write(to: URL(fileURLWithPath: macosDir + "/RobloxPlayer"))
        try? Data("ORIGINAL-OOF".utf8).write(to: URL(fileURLWithPath: resDir + "/content/sounds/oof.ogg"))
        try? Data("ORIGINAL-FONT".utf8).write(to: URL(fileURLWithPath: resDir + "/content/fonts/TwemojiMozilla.ttf"))

        func handle(_ type: String, _ payload: JD = [:]) -> JD {
            do { return try Backend.handle(type, payload) }
            catch let e as DSFailure { print("SELFTEST ERROR \(type): \(e.message)"); failures += 1; return [:] }
            catch { print("SELFTEST ERROR \(type): \(error.localizedDescription)"); failures += 1; return [:] }
        }
        func readText(_ path: String) -> String { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" }

        // --- init + versions ---
        let initP = handle("app/init")
        check("init.keys", initP["app"] != nil && initP["versions"] != nil && initP["mods"] != nil && initP["flags"] != nil && initP["settingsUi"] != nil && initP["setups"] != nil)
        let versions = (initP["versions"] as? [Any]) ?? []
        check("versions.fixture-found", versions.count == 1 && jstr(jdict(versions.first), "folder") == "Roblox", "count=\(versions.count)")
        let products = handle("store/products")
        let prods = (products["products"] as? [Any]) ?? []
        check("store.player-installed", prods.count == 2 && jbool(jdict(prods.first), "installed"))

        // --- FastFlags ---
        let save1 = handle("flags/save", ["flags": [["key": "FFlagDebugDisplayFPS", "value": "true"] as JD, ["key": "DFIntTaskSchedulerTargetFps", "value": "240"] as JD]])
        check("flags.save.count", jint(save1, "count") == 2, "count=\(jint(save1, "count"))")
        let bundleFlags = readText(appRoot + "/Contents/MacOS/ClientSettings/ClientAppSettings.json")
        check("flags.bundle-written", bundleFlags.contains("FFlagDebugDisplayFPS") && bundleFlags.contains("240"))
        let prefsFlags = readText(AppPaths.robloxPrefsFlags)
        check("flags.prefs-written", prefsFlags.contains("FFlagDebugDisplayFPS"))
        _ = handle("flags/save", ["flags": [["key": "FFlagDebugDisplayFPS", "value": "false"] as JD]])
        let hist = handle("flags/history")
        check("flags.history", jint(hist, "count") >= 1, "count=\(jint(hist, "count"))")
        let restored = handle("flags/historyRestore", ["index": 0])
        check("flags.historyRestore", jint(restored, "count") == 2, "count=\(jint(restored, "count"))")
        // restore the 240fps flag for later checks
        _ = handle("flags/save", ["flags": [["key": "FFlagDebugDisplayFPS", "value": "true"] as JD, ["key": "DFIntTaskSchedulerTargetFps", "value": "240"] as JD]])
        var validateThrew = false
        do {
            _ = try FlagsService.savePayload([["key": "DFIntTaskSchedulerTargetFps", "value": "abc"]])
        } catch { validateThrew = true }
        check("flags.validate-rejects-bad-int", validateThrew)

        // --- Optimize + global settings ---
        let optSet = handle("opt/set", ["id": "fpsCap", "value": "120"])
        check("opt.set.saved", jbool(optSet, "saved"))
        let optGet = handle("opt/get")
        let tweaks = (optGet["tweaks"] as? [Any]) ?? []
        let fpsTweak = tweaks.map { jdict($0) }.first { jstr($0, "id") == "fpsCap" }
        check("opt.get.fpsCap120", fpsTweak.map { jstr($0, "value") } == "120", "value=\(fpsTweak.map { jstr($0, "value") } ?? "nil")")
        _ = handle("opt/display", ["width": 1280, "height": 720, "framecap": 144])
        let xml = readText(AppPaths.robloxGlobalSettings)
        check("globalsettings.xml", xml.contains("FramerateCap") && xml.contains(">144<") && xml.contains("<X>1280</X>"), "path=\(AppPaths.robloxGlobalSettings)")
        _ = handle("globalSettings/set", ["name": "FramerateCap", "value": "60"])
        let gsList = handle("globalSettings/list")
        let entries = (gsList["entries"] as? [Any]) ?? []
        let capEntry = entries.map { jdict($0) }.first { jstr($0, "name") == "FramerateCap" }
        check("globalsettings.set60", capEntry.map { jstr($0, "value") } == "60", "value=\(capEntry.map { jstr($0, "value") } ?? "nil")")

        // --- Mods overlay: sound + emoji + cursor, apply and restore ---
        let cfg = AppConfig.load()
        guard let version = RobloxEnv.selected(cfg) else {
            check("mods.version-selected", false)
            print("SELFTEST RESULT passes=\(passes) failures=\(failures)")
            return failures == 0 ? 0 : 1
        }
        try? fm.createDirectory(atPath: AppPaths.mods + "/content/sounds", withIntermediateDirectories: true)
        try? Data("NEW-OOF".utf8).write(to: URL(fileURLWithPath: AppPaths.mods + "/content/sounds/oof.ogg"))
        try? Data("NEW-FONT".utf8).write(to: URL(fileURLWithPath: AppPaths.mods + "/content/fonts/TwemojiMozilla.ttf"))
        try? fm.createDirectory(atPath: AppPaths.mods + "/" + ModCatalog.cursorDirRel, withIntermediateDirectories: true)
        try? Data("cursorpng".utf8).write(to: URL(fileURLWithPath: AppPaths.mods + "/" + ModCatalog.cursorDirRel + "/" + ModCatalog.cursorFileNear))
        cfg.sounds["oof"] = "myoof.ogg"
        cfg.setMod("soundChanger", true); cfg.setMod("emojiChanger", true); cfg.setMod("cursorChanger", true)
        cfg.cursorStyle = "custom"
        cfg.save()
        let applied = Overlay.applyMods(cfg, version)
        let oofNow = readText(resDir + "/content/sounds/oof.ogg")
        let fontNow = readText(resDir + "/content/fonts/TwemojiMozilla.ttf")
        let cursorNow = fm.fileExists(atPath: resDir + "/content/textures/Cursors/KeyboardMouse/ArrowCursor.png")
        check("overlay.applied", oofNow == "NEW-OOF" && fontNow == "NEW-FONT" && cursorNow, "oof=\(oofNow) font=\(fontNow) cursor=\(cursorNow) copied=\(applied.copied)")
        cfg.sounds.removeValue(forKey: "oof")
        cfg.setMod("soundChanger", false); cfg.setMod("emojiChanger", false); cfg.setMod("cursorChanger", false)
        cfg.cursorStyle = "default"
        cfg.save()
        _ = Overlay.applyMods(cfg, version)
        let oofBack = readText(resDir + "/content/sounds/oof.ogg")
        let fontBack = readText(resDir + "/content/fonts/TwemojiMozilla.ttf")
        check("overlay.restored", oofBack == "ORIGINAL-OOF" && fontBack == "ORIGINAL-FONT", "oof=\(oofBack) font=\(fontBack)")

        // --- Join URI resolution ---
        func resolveOk(_ input: String, _ expectUri: String, _ expectPlace: String) -> Bool {
            do { let r = try Launcher.resolveJoin(input); return r.uri == expectUri && r.placeId == expectPlace }
            catch { return false }
        }
        check("join.bare-id", resolveOk("1234567890", "roblox://experiences/start?placeId=1234567890", "1234567890"))
        check("join.games-link", resolveOk("https://www.roblox.com/games/1234567890/Some-Place", "roblox://experiences/start?placeId=1234567890", "1234567890"))
        check("join.share-code", resolveOk("https://www.roblox.com/share?code=abc123def456&type=Server", "roblox://navigation/share_links?code=abc123def456&type=Server", ""))
        check("join.private-link", resolveOk("https://www.roblox.com/games/999/x?privateServerLinkCode=LINK42", "roblox://experiences/start?placeId=999&linkCode=LINK42", "999"))
        check("join.roblox-player", resolveOk("roblox-player://1234567890", "roblox://1234567890", ""))
        check("join.legacy-player", resolveOk("roblox-player:1234567890", "roblox://experiences/start?placeId=1234567890", "1234567890"))

        // --- Settings roundtrip ---
        _ = handle("settings/set", ["key": "accent", "value": "#00FF00"])
        var ui = handle("settings/set", ["key": "pageZoom", "value": 500])
        check("settings.accent+zoom-clamp", jstr(ui, "accent") == "#00ff00" && jint(ui, "pageZoom") == 200, "accent=\(jstr(ui, "accent")) zoom=\(jint(ui, "pageZoom"))")
        _ = handle("servers/saveLink", ["name": "Test Server", "url": "https://www.roblox.com/games/1/x"])
        ui = AppConfig.load().serverLinks.isEmpty ? [:] : handle("settings/set", ["key": "antiAfk", "value": false])
        let links = (ui["serverLinks"] as? [Any]) ?? []
        check("servers.link-saved", links.count == 1)
        _ = handle("servers/removeLink", ["url": "https://www.roblox.com/games/1/x"])
        check("servers.link-removed", AppConfig.load().serverLinks.isEmpty)

        // --- Setups ---
        let setups = handle("setups/list")
        let setupArr = (setups["setups"] as? [Any]) ?? []
        check("setups.builtins", setupArr.count == 4, "count=\(setupArr.count)")
        _ = handle("setups/apply", ["id": "pvp"])
        let flagsAfterPvp = FlagsService.loadRaw()
        let fpsVal = (flagsAfterPvp["DFIntTaskSchedulerTargetFps"] as? NSNumber)?.intValue ?? -1
        check("setups.pvp-fps240", fpsVal == 240, "fps=\(fpsVal)")

        // --- Accounts / social shapes (no cookie yet) ---
        let friends = handle("social/friends")
        check("social.friends-needslogin", jbool(friends, "needsLogin") && (friends["items"] as? [Any])?.count == 0)
        let accounts = handle("accounts/get")
        check("accounts.shape", accounts["accounts"] != nil && accounts["activeUserId"] != nil && accounts["cookieFile"] != nil)
        var addThrew = false
        do { _ = try AccountsService.addCookie("FAKECOOKIEVALUE1234567890ABCDEF") } catch { addThrew = true }
        check("accounts.fake-cookie-rejected", addThrew)
        let instList = handle("instances/list")
        let insts = (instList["instances"] as? [Any]) ?? []
        check("instances.main-entry", insts.count == 1 && jbool(jdict(insts.first), "main"))

        // --- License rejection paths + status shape ---
        check("license.garbage-rejected", !LicenseService.verify("garbage").ok && !LicenseService.verifyPremium("DS-garbage.garbage").ok)
        let licStatus = LicenseService.status()
        check("license.status-shape", licStatus["licensed"] != nil && licStatus["machine"] != nil && licStatus["plan"] != nil && licStatus["expires"] != nil)

        // --- Update check shape (fails soft offline) ---
        let upd = handle("update/check")
        check("update.shape", upd["current"] != nil && upd["available"] != nil)

        // --- Binarycookies round-trip (leaves jar for independent Python parse in CI) ---
        let jarPath = AppPaths.robloxCookies
        try? CookieJar.writeCookies(to: jarPath, [CookieJar.securityCookieJar("AAAA1111BBBB2222CCCC3333DDDD4444EEEE")])
        let extracted = CookieJar.security(at: jarPath)
        check("cookiejar.roundtrip", extracted == "AAAA1111BBBB2222CCCC3333DDDD4444EEEE", "got=\(extracted.prefix(8))...")
        let built = BinaryCookies.build([BCookie(domain: ".roblox.com", name: ".ROBLOSECURITY", path: "/", value: "ZZZZ9999YYYY8888", flags: 5, expiry: BinaryCookies.cocoaNow() + 86400, creation: BinaryCookies.cocoaNow())])
        let parsed = BinaryCookies.parse(built) ?? []
        check("cookiejar.build-parse", parsed.first?.value == "ZZZZ9999YYYY8888" && parsed.first?.name == ".ROBLOSECURITY")

        // --- Flags import/clear ---
        let imported = handle("flags/importText", ["text": "{\"FFlagCustomThing\": true}", "merge": false])
        check("flags.import", jint(imported, "count") == 1)
        let cleared = handle("flags/clear")
        check("flags.clear", jint(cleared, "count") == 0)

        print("SELFTEST RESULT passes=\(passes) failures=\(failures)")
        return failures == 0 ? 0 : 1
    }
}
