import Foundation
import AppKit

// MARK: - emoji sets

enum EmojiService {
    struct EmojiSet { var id: String; var label: String; var description: String; var previewUrl: String; var remoteFile: String; var localFile: String }
    static let sets: [EmojiSet] = [
        EmojiSet(id: "default", label: "Roblox default (Twemoji)", description: "The emoji font that ships with Roblox.", previewUrl: "", remoteFile: "", localFile: "TwemojiMozilla.ttf"),
        EmojiSet(id: "win11", label: "Windows 11", description: "Segoe UI Emoji from Windows 11 22H2.",
                 previewUrl: "https://raw.githubusercontent.com/niksavc/rbxcustom-fontemojis/main/Win1122H2SegoeUIEmoji.ttf", remoteFile: "Win1122H2SegoeUIEmoji.ttf", localFile: "Win1122H2SegoeUIEmoji.ttf"),
        EmojiSet(id: "win10", label: "Windows 10", description: "Segoe UI Emoji from Windows 10 (April 2018).",
                 previewUrl: "https://raw.githubusercontent.com/niksavc/rbxcustom-fontemojis/main/Win10April2018SegoeUIEmoji.ttf", remoteFile: "Win10April2018SegoeUIEmoji.ttf", localFile: "Win10April2018SegoeUIEmoji.ttf"),
        EmojiSet(id: "win81", label: "Windows 8.1", description: "Segoe UI Emoji from Windows 8.1.",
                 previewUrl: "https://raw.githubusercontent.com/niksavc/rbxcustom-fontemojis/main/Win8.1SegoeUIEmoji.ttf", remoteFile: "Win8.1SegoeUIEmoji.ttf", localFile: "Win8.1SegoeUIEmoji.ttf"),
        EmojiSet(id: "catmoji", label: "Catmoji", description: "A cat-themed colour emoji font.",
                 previewUrl: "https://raw.githubusercontent.com/niksavc/rbxcustom-fontemojis/main/Catmoji.ttf", remoteFile: "Catmoji.ttf", localFile: "Catmoji.ttf"),
    ]

    static var modFontPath: String { AppPaths.mods + "/" + ModCatalog.emojiRel }

    static func previewSrc(_ s: EmojiSet) -> String {
        if !s.localFile.isEmpty {
            let local = UiLocator.dir() + "/fonts/" + s.localFile
            if FileManager.default.fileExists(atPath: local) { return "fonts/" + s.localFile }
        }
        return s.previewUrl
    }

    static func getPayload(_ cfg: AppConfig) -> JD {
        ["active": cfg.emojiSet, "customName": cfg.emojiName,
         "sets": sets.map { ["id": $0.id, "label": $0.label, "description": $0.description, "previewUrl": previewSrc($0), "active": $0.id == cfg.emojiSet] as JD }]
    }

    static func apply(_ cfg: AppConfig, _ idRaw: String) throws -> JD {
        let id = idRaw.trimmingCharacters(in: .whitespaces).isEmpty ? "default" : idRaw.trimmingCharacters(in: .whitespaces)
        do {
            try FileManager.default.createDirectory(atPath: (modFontPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            if id == "default" {
                if FileManager.default.fileExists(atPath: modFontPath) { try FileManager.default.removeItem(atPath: modFontPath) }
                cfg.emojiSet = "default"
            } else if id == "custom" {
                if !FileManager.default.fileExists(atPath: modFontPath) { throw fail("Choose a custom font first.") }
                cfg.emojiSet = "custom"
            } else {
                guard let set = sets.first(where: { $0.id == id }) else { throw fail("Unknown emoji set.") }
                try FileManager.default.createDirectory(atPath: AppPaths.emojiCache, withIntermediateDirectories: true)
                let cached = AppPaths.emojiCache + "/" + set.remoteFile
                let size = (try? FileManager.default.attributesOfItem(atPath: cached)[.size] as? NSNumber)?.intValue ?? 0
                if size < 1024 {
                    Log.info("emoji", "downloading " + set.remoteFile)
                    try Net.download(set.previewUrl).write(to: URL(fileURLWithPath: cached))
                }
                if FileManager.default.fileExists(atPath: modFontPath) { try FileManager.default.removeItem(atPath: modFontPath) }
                try FileManager.default.copyItem(atPath: cached, toPath: modFontPath)
                cfg.emojiSet = id
                cfg.emojiName = ""
            }
            cfg.save()
            Log.info("emoji", "set " + cfg.emojiSet)
        } catch let e as DSFailure { throw e }
        catch { throw fail(error.localizedDescription) }
        var payload = getPayload(cfg)
        payload["mods"] = ModsService.buildMods(cfg)
        return payload
    }

    static func pickCustom(_ cfg: AppConfig) throws -> JD {
        guard let source = Dialog.pickFile(title: "Choose an emoji font", extensions: ["ttf", "otf"]) else {
            return ["canceled": true]
        }
        let ext = (source as NSString).pathExtension.lowercased()
        if ext != "ttf" && ext != "otf" { throw fail("Pick a .ttf or .otf font.") }
        try FileManager.default.createDirectory(atPath: (modFontPath as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Util.copyAtomic(source, modFontPath)
        cfg.emojiName = (source as NSString).lastPathComponent
        cfg.emojiSet = "custom"
        cfg.save()
        Log.info("emoji", "custom font " + cfg.emojiName)
        var payload = getPayload(cfg)
        payload["mods"] = ModsService.buildMods(cfg)
        return payload
    }
}

// MARK: - sounds

enum SoundsService {
    static func originalPath(_ v: VersionEntry?, _ file: String) -> String {
        guard let v = v else { return "" }
        return v.resourcesPath + "/content/sounds/" + file
    }
    static func modPath(_ file: String) -> String { AppPaths.mods + "/" + ModCatalog.soundsRel + "/" + file }

    static func listPayload(_ cfg: AppConfig) -> JD {
        let version = RobloxEnv.selected(cfg)
        let slots: [Any] = ModCatalog.soundSlots.map { slot in
            let original = originalPath(version, slot.file)
            let modFile = modPath(slot.file)
            let replaced = FileManager.default.fileExists(atPath: modFile) && cfg.sounds[slot.id] != nil
            let size = replaced ? ((try? FileManager.default.attributesOfItem(atPath: modFile)[.size] as? NSNumber)?.int64Value ?? 0) : 0
            return ["id": slot.id, "file": slot.file, "label": slot.label,
                    "ext": "." + (slot.file as NSString).pathExtension,
                    "originalExists": FileManager.default.fileExists(atPath: original),
                    "originalPath": original, "replaced": replaced,
                    "replacement": replaced ? (cfg.sounds[slot.id] ?? slot.file) : "",
                    "replacementSize": size] as JD
        }
        return ["sounds": slots, "enabled": cfg.modOn("soundChanger")]
    }

    static func pick(_ cfg: AppConfig, _ slotId: String) throws -> JD {
        guard let slot = ModCatalog.soundSlots.first(where: { $0.id == slotId }) else { throw fail("Unknown sound slot.") }
        let ext = (slot.file as NSString).pathExtension.lowercased()
        guard let source = Dialog.pickFile(title: "Choose a replacement sound", extensions: [ext]) else {
            return ["canceled": true, "sounds": (listPayload(cfg)["sounds"] as? [Any]) ?? []]
        }
        if (source as NSString).pathExtension.lowercased() != ext { throw fail("That slot needs a ." + ext + " file.") }
        let target = modPath(slot.file)
        try FileManager.default.createDirectory(atPath: (target as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        try Util.copyAtomic(source, target)
        cfg.sounds[slot.id] = (source as NSString).lastPathComponent
        cfg.save()
        Log.info("sounds", "\(slot.id) <- \((source as NSString).lastPathComponent)")
        return ["canceled": false, "sounds": (listPayload(cfg)["sounds"] as? [Any]) ?? []]
    }

    static func clear(_ cfg: AppConfig, _ slotId: String) throws -> JD {
        guard ModCatalog.soundSlots.contains(where: { $0.id == slotId }),
              let slot = ModCatalog.soundSlots.first(where: { $0.id == slotId }) else { throw fail("Unknown sound slot.") }
        try? FileManager.default.removeItem(atPath: modPath(slot.file))
        cfg.sounds.removeValue(forKey: slot.id)
        cfg.save()
        return ["sounds": (listPayload(cfg)["sounds"] as? [Any]) ?? []]
    }

    static func audio(_ cfg: AppConfig, _ slotId: String, _ original: Bool) throws -> JD {
        guard let slot = ModCatalog.soundSlots.first(where: { $0.id == slotId }) else { throw fail("Unknown sound slot.") }
        let path = original ? originalPath(RobloxEnv.selected(cfg), slot.file) : modPath(slot.file)
        if !FileManager.default.fileExists(atPath: path) { throw fail("That audio file is not available.") }
        let uri = Util.dataUri(path, Util.mimeFor((path as NSString).pathExtension))
        if uri.isEmpty { throw fail("That audio file is too large to preview.") }
        return ["audio": uri, "original": original]
    }
}

// MARK: - cursor

enum CursorService {
    static let cursorBase = "https://raw.githubusercontent.com/pizzaboxer/bloxstrap/main/Bloxstrap/Resources/Mods/Cursor/"
    struct Style { var id: String; var label: String; var description: String; var remote: String }
    static let styles: [Style] = [
        Style(id: "default", label: "Roblox default", description: "The pointer that ships with the current client.", remote: ""),
        Style(id: "2006", label: "Classic 2006", description: "Roblox's original pointer (Bloxstrap preset).", remote: "From2006"),
        Style(id: "2013", label: "Classic 2013", description: "Roblox's 2013 pointer (Bloxstrap preset).", remote: "From2013"),
        Style(id: "custom", label: "Custom image", description: "A PNG of your own, copied as both cursor states.", remote: ""),
    ]

    static var modNear: String { AppPaths.mods + "/" + ModCatalog.cursorDirRel + "/" + ModCatalog.cursorFileNear }
    static var modFar: String { AppPaths.mods + "/" + ModCatalog.cursorDirRel + "/" + ModCatalog.cursorFileFar }

    static func getPayload(_ cfg: AppConfig) -> JD {
        let stylesJson: [Any] = styles.map { s in
            var preview = ""
            if s.id == "custom" {
                if FileManager.default.fileExists(atPath: modNear) { preview = Util.dataUri(modNear, "image/png", maxBytes: 256 * 1024) }
            } else if !s.remote.isEmpty {
                let cached = AppPaths.cursorCache + "/" + s.id + ".png"
                if FileManager.default.fileExists(atPath: cached) { preview = Util.dataUri(cached, "image/png", maxBytes: 256 * 1024) }
            }
            return ["id": s.id, "label": s.label, "description": s.description, "preview": preview, "active": s.id == cfg.cursorStyle] as JD
        }
        return ["active": cfg.cursorStyle, "lock": cfg.cursorLock, "center": cfg.cursorCenter,
                "customName": cfg.cursorName, "presets": cfg.cursorPresets, "styles": stylesJson]
    }

    static func ensureStyleFiles(_ style: String) throws {
        if style == "default" {
            try? FileManager.default.removeItem(atPath: modNear)
            try? FileManager.default.removeItem(atPath: modFar)
            return
        }
        if style == "custom" {
            if !FileManager.default.fileExists(atPath: modNear) { throw fail("Choose a custom PNG first.") }
            return
        }
        guard let preset = styles.first(where: { $0.id == style }), !preset.remote.isEmpty else { throw fail("Unknown cursor style.") }
        try FileManager.default.createDirectory(atPath: AppPaths.cursorCache, withIntermediateDirectories: true)
        let cacheNear = AppPaths.cursorCache + "/" + style + "-near.png"
        let cacheFar = AppPaths.cursorCache + "/" + style + "-far.png"
        if !FileManager.default.fileExists(atPath: cacheNear) || !FileManager.default.fileExists(atPath: cacheFar) {
            try Net.download(cursorBase + preset.remote + "/ArrowCursor.png").write(to: URL(fileURLWithPath: cacheNear))
            try Net.download(cursorBase + preset.remote + "/ArrowFarCursor.png").write(to: URL(fileURLWithPath: cacheFar))
            try? FileManager.default.copyItem(atPath: cacheNear, toPath: AppPaths.cursorCache + "/" + style + ".png")
        }
        try FileManager.default.createDirectory(atPath: (modNear as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: modNear) { try FileManager.default.removeItem(atPath: modNear) }
        try FileManager.default.copyItem(atPath: cacheNear, toPath: modNear)
        if FileManager.default.fileExists(atPath: modFar) { try FileManager.default.removeItem(atPath: modFar) }
        try FileManager.default.copyItem(atPath: cacheFar, toPath: modFar)
    }

    static func save(_ cfg: AppConfig, _ styleRaw: String, _ isLock: Bool, _ center: Bool) -> JD {
        var style = styleRaw.trimmingCharacters(in: .whitespaces)
        if style.isEmpty { style = "default" }
        var issues: [String] = []
        do { try ensureStyleFiles(style) }
        catch let e as DSFailure {
            issues.append(e.message); style = "default"
            try? ensureStyleFiles(style)
        } catch {
            issues.append(error.localizedDescription); style = "default"
            try? ensureStyleFiles(style)
        }
        cfg.cursorStyle = style
        if style != "default" { cfg.setMod("cursorChanger", true) }
        cfg.cursorLock = isLock
        cfg.cursorCenter = center
        cfg.save()
        Log.info("cursor", "saved style=\(style) lock=\(isLock ? "on" : "off") center=\(center ? "on" : "off")")
        var appliedNow = false
        var appliedVersion = ""
        var appliedFiles = 0
        let running = Util.robloxRunning()
        let version = RobloxEnv.selected(cfg)
        if cfg.modOn("cursorChanger"), let version = version, !running, style != "default", issues.isEmpty {
            do {
                appliedFiles = Overlay.applyMods(cfg, version).copied
                appliedNow = appliedFiles > 0 || Overlay.cursorFilesPresent(version)
                appliedVersion = version.label
            } catch { issues.append(error.localizedDescription) }
        }
        var node = getPayload(cfg)
        node["mods"] = ModsService.buildMods(cfg)
        node["appliedNow"] = appliedNow
        node["appliedVersion"] = appliedVersion
        node["appliedFiles"] = appliedFiles
        node["robloxRunning"] = running
        node["issues"] = issues
        return node
    }

    static let cursorImageExts = ["png", "jpg", "jpeg", "gif", "bmp", "webp", "ico", "tif", "tiff"]

    static func convertToPng(_ source: String, _ target: String) throws {
        guard let img = NSImage(contentsOfFile: source) else { throw fail("That cursor file is unreadable.") }
        let maxDim: CGFloat = 32
        let w0 = max(img.size.width, 1), h0 = max(img.size.height, 1)
        let scale = min(1.0, maxDim / max(w0, h0))
        let w = max(1, Int((w0 * scale).rounded())), h = max(1, Int((h0 * scale).rounded()))
        let out = NSImage(size: NSSize(width: w, height: h))
        out.lockFocus()
        NSColor.clear.setFill()
        NSRect(x: 0, y: 0, width: w, height: h).fill()
        img.draw(in: NSRect(x: 0, y: 0, width: w, height: h), from: NSRect(x: 0, y: 0, width: w0, height: h0), operation: .sourceOver, fraction: 1.0)
        out.unlockFocus()
        guard let tiff = out.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            throw fail("Could not read that image. Try a PNG, JPG, GIF, BMP or WEBP file.")
        }
        try FileManager.default.createDirectory(atPath: (target as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        let tmp = target + ".tmp.png"
        try png.write(to: URL(fileURLWithPath: tmp))
        if FileManager.default.fileExists(atPath: target) { try FileManager.default.removeItem(atPath: target) }
        try FileManager.default.moveItem(atPath: tmp, toPath: target)
    }

    static func pickCustom(_ cfg: AppConfig) throws -> JD {
        guard let source = Dialog.pickFile(title: "Choose a cursor image", extensions: cursorImageExts) else {
            return ["canceled": true]
        }
        let ext = (source as NSString).pathExtension.lowercased()
        if !cursorImageExts.contains(ext) { throw fail("Pick an image file (PNG, JPG, GIF, BMP, WEBP, ICO or TIFF).") }
        do {
            try convertToPng(source, modNear)
            try convertToPng(source, modFar)
        } catch let e as DSFailure { throw e }
        catch { throw fail("Could not read that image. Try a PNG, JPG, GIF, BMP or WEBP file. (\(error.localizedDescription))") }
        cfg.cursorName = (source as NSString).lastPathComponent
        cfg.cursorStyle = "custom"
        cfg.setMod("cursorChanger", true)
        cfg.save()
        Log.info("cursor", "custom image \(cfg.cursorName) converted to PNG in \((modNear as NSString).deletingLastPathComponent)")
        var node = getPayload(cfg)
        node["mods"] = ModsService.buildMods(cfg)
        return node
    }

    // ---- presets ----

    static var presetDir: String { AppPaths.cursorCache + "/presets" }
    static func slug(_ name: String) -> String {
        let s = name.trimmingCharacters(in: .whitespaces).lowercased().map { c -> Character in
            (c.isLetter || c.isNumber || c == "-" || c == "_") ? c : "-"
        }
        let t = String(s).trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return t.isEmpty ? "preset" : String(t.prefix(40))
    }
    static func withMods(_ cfg: AppConfig, _ node: JD) -> JD {
        var n = node
        n["mods"] = ModsService.buildMods(cfg)
        return n
    }

    static func presetSave(_ cfg: AppConfig, _ name: String) throws -> JD {
        let n = name.trimmingCharacters(in: .whitespaces)
        if n.isEmpty { throw fail("Give the preset a name first.") }
        if !FileManager.default.fileExists(atPath: modNear) { throw fail("Choose a custom cursor image first, then save it as a preset.") }
        try FileManager.default.createDirectory(atPath: presetDir, withIntermediateDirectories: true)
        let s = slug(n)
        if FileManager.default.fileExists(atPath: presetDir + "/" + s + ".png") { try FileManager.default.removeItem(atPath: presetDir + "/" + s + ".png") }
        try FileManager.default.copyItem(atPath: modNear, toPath: presetDir + "/" + s + ".png")
        if FileManager.default.fileExists(atPath: modFar) {
            if FileManager.default.fileExists(atPath: presetDir + "/" + s + "-far.png") { try FileManager.default.removeItem(atPath: presetDir + "/" + s + "-far.png") }
            try FileManager.default.copyItem(atPath: modFar, toPath: presetDir + "/" + s + "-far.png")
        }
        if !cfg.cursorPresets.contains(where: { $0.lowercased() == n.lowercased() }) { cfg.cursorPresets.append(n) }
        cfg.save()
        Log.info("cursor", "preset saved '\(n)'")
        var node = getPayload(cfg)
        node["message"] = "Cursor preset '\(n)' saved."
        return withMods(cfg, node)
    }

    static func presetApply(_ cfg: AppConfig, _ name: String) throws -> JD {
        let s = slug(name)
        let src = presetDir + "/" + s + ".png"
        if !FileManager.default.fileExists(atPath: src) { throw fail("That cursor preset no longer exists.") }
        try FileManager.default.createDirectory(atPath: (modNear as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: modNear) { try FileManager.default.removeItem(atPath: modNear) }
        try FileManager.default.copyItem(atPath: src, toPath: modNear)
        let far = presetDir + "/" + s + "-far.png"
        let farSrc = FileManager.default.fileExists(atPath: far) ? far : src
        if FileManager.default.fileExists(atPath: modFar) { try FileManager.default.removeItem(atPath: modFar) }
        try FileManager.default.copyItem(atPath: farSrc, toPath: modFar)
        cfg.cursorStyle = "custom"
        cfg.cursorName = name
        cfg.setMod("cursorChanger", true)
        cfg.save()
        Log.info("cursor", "preset applied '\(name)'")
        return withMods(cfg, getPayload(cfg))
    }

    static func presetDelete(_ cfg: AppConfig, _ name: String) throws -> JD {
        let s = slug(name)
        try? FileManager.default.removeItem(atPath: presetDir + "/" + s + ".png")
        try? FileManager.default.removeItem(atPath: presetDir + "/" + s + "-far.png")
        cfg.cursorPresets.removeAll { $0.lowercased() == name.lowercased() }
        cfg.save()
        return withMods(cfg, getPayload(cfg))
    }

    static func pullDesktopCursor(_ cfg: AppConfig) throws -> JD {
        throw fail("macOS doesn't expose a system cursor file like Windows does — pick a PNG in the cursor picker instead.")
    }
}
