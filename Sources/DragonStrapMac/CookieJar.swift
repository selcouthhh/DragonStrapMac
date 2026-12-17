import Foundation
import CryptoKit
import Security

// macOS cookie storage: the Roblox client keeps its session in an Apple
// binarycookies file (~/Library/HTTPStorages/com.roblox.RobloxPlayer.binarycookies).
// Format: "cook" magic, BE page count + page sizes, then pages of LE cookie
// records (domain/name/path/value cstrings addressed by per-record offsets).

struct BCookie {
    var domain: String
    var name: String
    var path: String
    var value: String
    var flags: UInt32
    var expiry: Double // seconds since 2001-01-01 (Cocoa epoch)
    var creation: Double
}

enum BinaryCookies {
    private static func be32(_ d: Data, _ off: Int) -> UInt32 {
        guard off + 4 <= d.count else { return 0 }
        return d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: off, as: UInt32.self).bigEndian }
    }
    private static func le32(_ data: Data, _ off: Int) -> UInt32 {
        guard off + 4 <= data.count else { return 0 }
        return data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: off, as: UInt32.self) }
    }
    private static func leDouble(_ data: Data, _ off: Int) -> Double {
        guard off + 8 <= data.count else { return 0 }
        return data.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: off, as: Double.self) }
    }
    private static func cstring(_ data: Data, at off: Int, limit: Int) -> String? {
        guard off >= 0, off < limit, off < data.count else { return nil }
        var end = off
        while end < min(limit, data.count), data[end] != 0 { end += 1 }
        let bytes = data[off..<end]
        guard let s = String(bytes: bytes, encoding: .utf8), !s.isEmpty else { return nil }
        // Reject obvious garbage: control characters other than tab.
        for u in s.unicodeScalars where u.value < 0x20 && u.value != 0x09 { return nil }
        return s
    }

    static func parse(_ data: Data) -> [BCookie]? {
        guard data.count >= 8, String(bytes: data[0..<4], encoding: .ascii) == "cook" else { return nil }
        let pages = Int(be32(data, 4))
        guard pages >= 0, pages <= 10000, data.count >= 8 + pages * 4 else { return nil }
        var out: [BCookie] = []
        var valid = 0
        var offset = 8 + pages * 4
        for i in 0..<pages {
            let size = Int(be32(data, 8 + i * 4))
            guard size >= 8, offset + size <= data.count else { return nil }
            // Copy into a fresh Data: slices keep absolute indices, which would
            // shift every subscript in cstring()/le32 reads below.
            let page = Data(data[offset..<(offset + size)])
            let count = Int(le32(page, 4))
            if count >= 0 && count <= 100000 {
                for c in 0..<count {
                    let recOff = Int(le32(page, 8 + c * 4))
                    guard recOff >= 0, recOff + 56 <= page.count else { continue }
                    let recSize = Int(le32(page, recOff))
                    guard recSize >= 56, recOff + recSize <= page.count else { continue }
                    let flags = le32(page, recOff + 8)
                    let dOff = Int(le32(page, recOff + 16))
                    let nOff = Int(le32(page, recOff + 20))
                    let pOff = Int(le32(page, recOff + 24))
                    let vOff = Int(le32(page, recOff + 28))
                    let limit = recOff + recSize
                    guard let domain = cstring(page, at: recOff + dOff, limit: limit),
                          let name = cstring(page, at: recOff + nOff, limit: limit),
                          let path = cstring(page, at: recOff + pOff, limit: limit),
                          let value = cstring(page, at: recOff + vOff, limit: limit) else { continue }
                    out.append(BCookie(domain: domain, name: name, path: path, value: value, flags: flags,
                                       expiry: leDouble(page, recOff + 40), creation: leDouble(page, recOff + 48)))
                    valid += 1
                }
            }
            offset += size
        }
        if !out.isEmpty && valid * 2 < out.count { return nil }
        return out
    }

    static func build(_ cookies: [BCookie]) -> Data {
        func record(_ c: BCookie) -> Data {
            let strings: [String] = [c.domain, c.name, c.path, c.value]
            var body = Data()
            for s in strings { body.append(Data(s.utf8)); body.append(0) }
            var rec = Data(count: 56 + body.count)
            func put32(_ off: Int, _ v: UInt32) { rec.withUnsafeMutableBytes { $0.storeBytes(of: v, toByteOffset: off, as: UInt32.self) } }
            func putD(_ off: Int, _ v: Double) { rec.withUnsafeMutableBytes { $0.storeBytes(of: v, toByteOffset: off, as: Double.self) } }
            put32(0, UInt32(rec.count))
            put32(4, 0)
            put32(8, c.flags)
            put32(12, 0)
            var off: UInt32 = 56
            put32(16, off); off += UInt32(c.domain.utf8.count + 1)
            put32(20, off); off += UInt32(c.name.utf8.count + 1)
            put32(24, off); off += UInt32(c.path.utf8.count + 1)
            put32(28, off)
            putD(40, c.expiry)
            putD(48, c.creation)
            rec.replaceSubrange(56..<rec.count, with: body)
            return rec
        }
        let records = cookies.map(record)
        var page = Data()
        page.append(contentsOf: [0, 0, 1, 0] as [UInt8]) // page tag
        page.append(le32data(UInt32(records.count)))
        var off: UInt32 = UInt32(8 + 4 * records.count)
        for r in records { page.append(le32data(off)); off += UInt32(r.count) }
        for r in records { page.append(r) }
        page.append(contentsOf: [0, 0, 0, 0] as [UInt8]) // page footer

        var out = Data()
        out.append(Data("cook".utf8))
        out.append(be32data(1))
        out.append(be32data(UInt32(page.count)))
        out.append(page)
        out.append(contentsOf: [0, 0, 0, 0, 0, 0, 0, 0x22] as [UInt8]) // file footer
        return out
    }

    private static func le32data(_ v: UInt32) -> Data { withUnsafeBytes(of: v) { Data($0) } } // macOS is little-endian
    private static func be32data(_ v: UInt32) -> Data { withUnsafeBytes(of: v.bigEndian) { Data($0) } }

    static func cocoaNow() -> Double { Date().timeIntervalSinceReferenceDate }
}

// MARK: - vault: saved logins encrypted with a Keychain-held AES key

enum Vault {
    private static let service = "com.selcouth.dragonstrap"
    private static let account = "cookie-vault-key"

    static func keyData() -> Data? {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        if SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let d = item as? Data, d.count == 32 {
            return d
        }
        var raw = Data(count: 32)
        let st = raw.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
        if st != errSecSuccess { return nil }
        query[kSecValueData as String] = raw
        query.removeValue(forKey: kSecReturnData as String)
        query.removeValue(forKey: kSecMatchLimit as String)
        if SecItemAdd(query as CFDictionary, nil) != errSecSuccess { return nil }
        return raw
    }

    static func encrypt(_ data: Data) -> String? {
        guard let key = keyData() else { return nil }
        do {
            let sealed = try AES.GCM.seal(data, using: SymmetricKey(data: key))
            return sealed.combined?.base64EncodedString()
        } catch { return nil }
    }

    static func decrypt(_ b64: String) -> Data? {
        guard let key = keyData(), let combined = Data(base64Encoded: b64) else { return nil }
        do {
            let box = try AES.GCM.SealedBox(combined: combined)
            return try AES.GCM.open(box, using: SymmetricKey(data: key))
        } catch { return nil }
    }
}

// MARK: - the client's cookie jar

enum CookieJar {
    static var fileExists: Bool { FileManager.default.fileExists(atPath: AppPaths.robloxCookies) }

    static func cookies(at path: String) -> [BCookie] {
        guard let data = FileManager.default.contents(atPath: path) else { return [] }
        return BinaryCookies.parse(data) ?? []
    }

    static func netscape(at path: String) -> String {
        let list = cookies(at: path)
        return netscapeFromCookies(list.map { ($0.name, $0.value, ($0.flags & 4) != 0, ($0.flags & 1) != 0, $0.domain, $0.path) })
    }

    static func currentNetscape() -> String {
        if !fileExists { return "" }
        let s = netscape(at: AppPaths.robloxCookies)
        if s.isEmpty { Log.warn("accounts", "could not parse the Roblox cookie file") }
        return s
    }

    static func currentSecurityCookie() -> String { extractCookie(currentNetscape(), ".ROBLOSECURITY") }

    static func security(at path: String) -> String {
        for c in cookies(at: path) where c.name == ".ROBLOSECURITY" && !c.value.isEmpty { return c.value }
        return extractCookie(netscape(at: path), ".ROBLOSECURITY")
    }

    /// Writes cookies into a binarycookies file, keeping any existing cookies
    /// that are not being replaced. Used for pasted/login-window cookies;
    /// saved-from-client accounts keep their exact file bytes instead.
    static func writeCookies(to path: String, _ newCookies: [BCookie]) throws {
        var list = cookies(at: path)
        for nc in newCookies {
            list.removeAll { $0.domain == nc.domain && $0.name == nc.name && $0.path == nc.path }
            list.append(nc)
        }
        let dir = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let tmp = path + ".tmp"
        try BinaryCookies.build(list).write(to: URL(fileURLWithPath: tmp), options: [.atomic])
        if FileManager.default.fileExists(atPath: path) { try FileManager.default.removeItem(atPath: path) }
        try FileManager.default.moveItem(atPath: tmp, toPath: path)
    }

    static func securityCookieJar(_ value: String) -> BCookie {
        BCookie(domain: ".roblox.com", name: ".ROBLOSECURITY", path: "/", value: value, flags: 5,
                expiry: BinaryCookies.cocoaNow() + 365.0 * 24 * 3600 * 10, creation: BinaryCookies.cocoaNow())
    }
}
