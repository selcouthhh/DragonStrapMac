import Foundation
import AppKit
import CryptoKit
import UniformTypeIdentifiers

// MARK: - errors

struct DSFailure: Error {
    let message: String
}

func fail(_ message: String) -> DSFailure { DSFailure(message: message) }

func matchesRegex(_ pattern: String, _ text: String) -> Bool {
    guard let rx = try? NSRegularExpression(pattern: pattern) else { return false }
    return rx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
}

// MARK: - JSON helpers ([String: Any] everywhere, same shape as the Windows backend replies)

typealias JD = [String: Any]

func jparse(_ data: Data) -> Any? {
    try? JSONSerialization.jsonObject(with: data, options: [])
}

func jdict(_ any: Any?) -> JD {
    (any as? JD) ?? [:]
}

func jdata(_ dict: JD, pretty: Bool = true) -> Data {
    var opts: JSONSerialization.WritingOptions = [.sortedKeys]
    if pretty { opts.insert(.prettyPrinted) }
    return (try? JSONSerialization.data(withJSONObject: dict, options: opts)) ?? Data("{}".utf8)
}

func jreadDict(_ path: String) -> JD {
    guard let data = FileManager.default.contents(atPath: path), let any = jparse(data) else { return [:] }
    return jdict(any)
}

func jwriteDict(_ path: String, _ dict: JD, pretty: Bool = true) {
    let dir = (path as NSString).deletingLastPathComponent
    if !dir.isEmpty { try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true) }
    let tmp = path + ".tmp"
    try? jdata(dict, pretty: pretty).write(to: URL(fileURLWithPath: tmp), options: [.atomic])
    // moveItem refuses to overwrite: without removing the destination first,
    // every save after the first silently keeps the old file.
    if FileManager.default.fileExists(atPath: path) { try? FileManager.default.removeItem(atPath: path) }
    try? FileManager.default.moveItem(atPath: tmp, toPath: path)
}

func jstr(_ d: JD, _ k: String) -> String {
    guard let v = d[k] else { return "" }
    if let s = v as? String { return s }
    if let n = v as? NSNumber { return valueToString(n) }
    return ""
}

func isBoolNumber(_ n: NSNumber) -> Bool {
    String(cString: n.objCType) == "c"
}

func valueToString(_ v: Any) -> String {
    if let s = v as? String { return s }
    if let n = v as? NSNumber {
        if isBoolNumber(n) { return n.boolValue ? "true" : "false" }
        let d = n.doubleValue
        if d == Double(n.int64Value) { return String(n.int64Value) }
        return String(d)
    }
    if let b = v as? Bool { return b ? "true" : "false" }
    return ""
}

func parseFlagValue(_ text: String) -> Any {
    let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if s.lowercased() == "true" { return true }
    if s.lowercased() == "false" { return false }
    if let l = Int64(s) { return l }
    if let d = Double(s), s.contains(".") || s.contains("e") || s.contains("E") { return d }
    return text
}

func jbool(_ d: JD, _ k: String) -> Bool {
    guard let v = d[k] else { return false }
    if let b = v as? Bool, !(v is NSNumber) { return b }
    if let n = v as? NSNumber { return isBoolNumber(n) ? n.boolValue : n.intValue != 0 }
    if let s = v as? String { return s.lowercased() == "true" || s == "1" }
    return false
}

func jlong(_ d: JD, _ k: String, _ fb: Int64 = 0) -> Int64 {
    guard let v = d[k] else { return fb }
    if let n = v as? NSNumber { return n.int64Value }
    if let s = v as? String, let l = Int64(s) { return l }
    if let b = v as? Bool { return b ? 1 : 0 }
    return fb
}

func jint(_ d: JD, _ k: String, _ fb: Int = 0) -> Int { Int(jlong(d, k, Int64(fb))) }

func jarr(_ d: JD, _ k: String) -> [Any] { (d[k] as? [Any]) ?? [] }
func jdictAt(_ d: JD, _ k: String) -> JD { jdict(d[k]) }

// MARK: - paths (macOS layout; DragonStrap's own data under Application Support/DragonStrap)

enum AppPaths {
    // DRAGONSTRAP_HOME redirects every home-relative path (used by --selftest in CI).
    static var home: String {
        if let o = ProcessInfo.processInfo.environment["DRAGONSTRAP_HOME"], !o.isEmpty { return o }
        return FileManager.default.homeDirectoryForCurrentUser.path
    }
    static var support: String {
        home + "/Library/Application Support/DragonStrap"
    }
    static var appData: String { support }
    static var localData: String { support }
    static var mods: String { support + "/Mods" }
    static var configFile: String { support + "/config.json" }
    static var accountsFile: String { support + "/Accounts.json" }
    static var setupsFile: String { support + "/setups.json" }
    static var flagsDir: String { support + "/ClientSettings" }
    static var flagsFile: String { flagsDir + "/ClientAppSettings.json" }
    static var backupDir: String { support + "/Backup" }
    static var logsDir: String { support + "/Logs" }
    static var cacheDir: String { support + "/Cache" }
    static var emojiCache: String { cacheDir + "/Emoji" }
    static var cursorCache: String { cacheDir + "/Cursors" }
    static var instancesRoot: String { support + "/Instances" }
    static var managedVersions: String { support + "/Versions" }

    // Roblox's own files on macOS.
    static var robloxCookies: String { home + "/Library/HTTPStorages/com.roblox.RobloxPlayer.binarycookies" }
    static var robloxAppStorage: String { home + "/Library/Roblox/LocalStorage/appStorage.json" }
    static var robloxPrefsFlags: String { home + "/Library/Preferences/com.roblox.Roblox/ClientAppSettings.json" }

    static var globalSettingsCandidates: [String] {
        [home + "/Library/Roblox/GlobalBasicSettings_13.xml",
         home + "/Library/Preferences/Roblox/GlobalBasicSettings_13.xml",
         home + "/Library/Application Support/Roblox/GlobalBasicSettings_13.xml"]
    }
    static var robloxGlobalSettings: String {
        globalSettingsCandidates.first { FileManager.default.fileExists(atPath: $0) } ?? globalSettingsCandidates[0]
    }
    static var robloxGlobalSettingsExists: Bool {
        globalSettingsCandidates.contains { FileManager.default.fileExists(atPath: $0) }
    }
    static var logsCandidates: [String] {
        [home + "/Library/Logs/Roblox",
         home + "/Library/Application Support/Roblox/logs",
         home + "/Library/Roblox/logs"]
    }
    static var robloxLogs: String {
        logsCandidates.first { fmDirHasLogs($0) } ?? logsCandidates[0]
    }

    static func ensure() {
        for dir in [appData, mods, flagsDir, backupDir, logsDir, cacheDir, emojiCache, cursorCache, managedVersions, instancesRoot] {
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        }
    }
}

func fmDirHasLogs(_ path: String) -> Bool {
    guard let items = try? FileManager.default.contentsOfDirectory(atPath: path) else { return false }
    return items.contains { $0.hasSuffix(".log") }
}

// MARK: - logging (same line shape as Windows: HH:mm:ss.SSS LEVEL [tag] message)

enum Log {
    private static let lock = NSLock()
    private static var day = ""
    private static var file = ""

    static func info(_ tag: String, _ message: String) { write("INFO", tag, message) }
    static func warn(_ tag: String, _ message: String) { write("WARN", tag, message) }

    private static func write(_ level: String, _ tag: String, _ message: String) {
        lock.lock(); defer { lock.unlock() }
        let now = Date()
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd"
        let d = df.string(from: now)
        if d != day || file.isEmpty {
            day = d
            file = AppPaths.logsDir + "/dragonstrap-" + d + ".log"
            try? FileManager.default.createDirectory(atPath: AppPaths.logsDir, withIntermediateDirectories: true)
        }
        let tf = DateFormatter(); tf.dateFormat = "HH:mm:ss.SSS"
        let line = tf.string(from: now) + " " + level.padding(toLength: 5, withPad: " ", startingAt: 0) + " [" + tag + "] " + message + "\n"
        if let h = try? FileHandle(forWritingTo: URL(fileURLWithPath: file)) {
            try? h.seekToEnd()
            try? h.write(contentsOf: Data(line.utf8))
            try? h.close()
        }
    }
}

// MARK: - misc util

enum Util {
    static func fnv1a(_ text: String) -> UInt64 {
        var hash: UInt64 = 14695981039346656037
        for b in text.lowercased().utf8 { hash ^= UInt64(b); hash &*= 1099511628211 }
        return hash
    }
    static func backupKey(_ path: String) -> String { String(fnv1a(path), radix: 16) }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
    static func sha256Hex(_ text: String) -> String { sha256Hex(Data(text.utf8)) }

    static func shaFile(_ path: String) -> String {
        guard let d = FileManager.default.contents(atPath: path) else { return "" }
        return sha256Hex(d)
    }
    static func sameFile(_ a: String, _ b: String) -> Bool {
        guard let ia = try? FileManager.default.attributesOfItem(atPath: a),
              let ib = try? FileManager.default.attributesOfItem(atPath: b) else { return false }
        if (ia[.size] as? NSNumber)?.int64Value != (ib[.size] as? NSNumber)?.int64Value { return false }
        return shaFile(a) == shaFile(b)
    }
    static func copyAtomic(_ source: String, _ target: String) throws {
        let dir = (target as NSString).deletingLastPathComponent
        if !dir.isEmpty { try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true) }
        let tmp = target + ".fs-tmp"
        try FileManager.default.copyItem(atPath: source, toPath: tmp)
        if FileManager.default.fileExists(atPath: target) { try FileManager.default.removeItem(atPath: target) }
        try FileManager.default.moveItem(atPath: tmp, toPath: target)
    }
    static func dataUri(_ path: String, _ mime: String, maxBytes: Int = 8 * 1024 * 1024) -> String {
        guard let data = FileManager.default.contents(atPath: path), data.count <= maxBytes else { return "" }
        return "data:" + mime + ";base64," + data.base64EncodedString()
    }
    static func mimeFor(_ ext: String) -> String {
        switch ext.lowercased() {
        case ".png": return "image/png"
        case ".jpg", ".jpeg": return "image/jpeg"
        case ".webp": return "image/webp"
        case ".bmp", ".tif", ".tiff": return "image/bmp"
        case ".gif": return "image/gif"
        case ".ogg": return "audio/ogg"
        case ".mp3": return "audio/mpeg"
        case ".wav": return "audio/wav"
        case ".flac": return "audio/flac"
        default: return "application/octet-stream"
        }
    }
    static func isImage(_ path: String) -> Bool {
        [".png", ".jpg", ".jpeg", ".webp", ".bmp"].contains((path as NSString).pathExtension.lowercased().prependDot())
    }
    static func formatStamp(_ date: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm"; return f.string(from: date)
    }
    static func dirSize(_ dir: String) -> Int64 {
        var total: Int64 = 0
        guard let en = FileManager.default.enumerator(atPath: dir) else { return 0 }
        for case let p as String in en {
            if let a = try? FileManager.default.attributesOfItem(atPath: dir + "/" + p),
               let n = a[.size] as? NSNumber { total += n.int64Value }
        }
        return total
    }
    static func downloadsDir() -> String {
        let d = AppPaths.home + "/Downloads"
        return FileManager.default.fileExists(atPath: d) ? d : ""
    }
    static func openInFinder(_ path: String) {
        let fm = FileManager.default
        if (try? fm.attributesOfItem(atPath: path)[.type] as? FileAttributeType) == .typeDirectory {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        } else if fm.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        } else {
            let dir = (path as NSString).deletingLastPathComponent
            if fm.fileExists(atPath: dir) { NSWorkspace.shared.open(URL(fileURLWithPath: dir)) }
        }
    }
    static func robloxRunning() -> Bool { !robloxRunningApps().isEmpty }
    static func robloxRunningApps() -> [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            let bid = $0.bundleIdentifier ?? ""
            return bid.hasPrefix("com.roblox.RobloxPlayer") || bid.hasPrefix("com.roblox.Roblox")
        }
    }
    /// Runs a shell command string through /bin/zsh -c, waiting up to timeout seconds.
    static func runShell(_ command: String, timeout: Int = 30) {
        if command.trimmingCharacters(in: .whitespaces).isEmpty { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/zsh")
        p.arguments = ["-c", command]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do {
            try p.run()
            let sem = DispatchSemaphore(value: 0)
            DispatchQueue.global().async { p.waitUntilExit(); sem.signal() }
            if sem.wait(timeout: .now() + .seconds(timeout)) == .timedOut { p.terminate() }
        } catch {
            Log.warn("shell", "hook failed: \(error.localizedDescription)")
        }
    }
    static func runProcess(_ exe: String, _ args: [String], timeout: Int = 120) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        let sem = DispatchSemaphore(value: 0)
        DispatchQueue.global().async { p.waitUntilExit(); sem.signal() }
        if sem.wait(timeout: .now() + .seconds(timeout)) == .timedOut { p.terminate() }
    }
}

extension String {
    func prependDot() -> String { hasPrefix(".") ? self : "." + self }
}

// MARK: - main-thread dialogs (backend runs on a background queue)

enum Dialog {
    static func pickFile(title: String, extensions: [String]) -> String? {
        runOnMainSync {
            let p = NSOpenPanel()
            p.title = title
            p.allowsMultipleSelection = false
            p.canChooseFiles = true
            p.canChooseDirectories = false
            let dl = Util.downloadsDir()
            if !dl.isEmpty { p.directoryURL = URL(fileURLWithPath: dl) }
            if !extensions.isEmpty { p.allowedContentTypes = extensions.compactMap { ut($0) } }
            return p.runModal() == .OK ? p.url?.path : nil
        }
    }
    static func saveFile(title: String, suggestedName: String) -> String? {
        runOnMainSync {
            let p = NSSavePanel()
            p.title = title
            p.nameFieldStringValue = suggestedName
            let dl = Util.downloadsDir()
            if !dl.isEmpty { p.directoryURL = URL(fileURLWithPath: dl) }
            return p.runModal() == .OK ? p.url?.path : nil
        }
    }
    private static func ut(_ ext: String) -> UTType? {
        UTType(filenameExtension: ext)
    }
    static func runOnMainSync<T>(_ fn: @escaping () -> T) -> T {
        if Thread.isMainThread { return fn() }
        var result: T!
        let sem = DispatchSemaphore(value: 0)
        DispatchQueue.main.async { result = fn(); sem.signal() }
        sem.wait()
        return result
    }
}

// MARK: - UI event push (set by the web host)

enum Events {
    static var handler: ((JD) -> Void)?
    static func push(_ type: String, _ ok: Bool, _ message: String) {
        handler?(["type": type, "ok": ok, "message": message])
    }
}
