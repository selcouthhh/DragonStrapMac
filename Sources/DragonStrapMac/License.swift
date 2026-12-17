import Foundation
import CryptoKit
import Security

// Same key scheme as the Windows build: ECDSA P-256 signed keys (v2/v4 license,
// v3/v5 premium), legacy RSA v1 license keys, and the signed revocation
// manifest. Machine binding uses this Mac's IOPlatformUUID instead of the
// Windows MachineGuid, so keys must be minted for the Mac they run on.

enum LicenseService {
    static let ecPublicSpkiB64 = "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEvl6Aq1cWVhovWFWE/k0HdQrWV4EFNpoQJkxg5swW88C72cC9olevYJanllOk0D55/HlnQmfNQBNpvr0RXrFJcQ=="
    // Second trusted key: the owner's current .ssh EC keypair (the minting key).
    // Audit (Dec 2026) found the .ssh private key had rotated away from the
    // original pair above, so freshly minted keys failed verification in both
    // apps. Trusting both SPKIs keeps existing keys valid (original key above)
    // while new keys minted from the current .ssh key verify via this one.
    static let ecPublicSpkiB64Second = "MFkwEwYHKoZIzj0CAQYIKoZIzj0DAQcDQgAEvl6Aq1cWVhovWFWE/k0HdQrTW4EFNpoQJkxg5swW88C72cC9olevYJanllOk0D55/HlnQmfNQBNpvr0RXrFJcQ=="
    static let ownerMachineHash = "5536b7c7cfe617c86a3b173bd232065c" // Windows owner PC; never matches a Mac, kept for parity
    static var onActivated: (() -> Void)?

    static var licenseFile: String { AppPaths.appData + "/license.dat" }
    static var revocationFile: String { AppPaths.appData + "/revoked.json" }
    static let revocationUrl = "https://mantledb.sh/v2/dragonstrap/revoked"

    private static let lock = NSLock()
    private static var revokedGen = 0
    private static var revokedHashes: Set<String> = []
    private static var revokedFetchedAt = Date.distantPast
    private static var revokedLoaded = false

    static var ecKeys: [P256.Signing.PublicKey] {
        [ecPublicSpkiB64, ecPublicSpkiB64Second].compactMap { b64 in
            guard let der = Data(base64Encoded: b64) else { return nil }
            return try? P256.Signing.PublicKey(derRepresentation: der)
        }
    }

    static func ecVerify(payload: Data, sig: Data) -> Bool {
        guard let s = try? P256.Signing.ECDSASignature(rawRepresentation: sig) else { return false }
        return ecKeys.contains { $0.isValidSignature(s, for: payload) }
    }

    static func machineHash() -> String {
        var uuid = ""
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/ioreg")
        p.arguments = ["-rd1", "-c", "IOPlatformExpertDevice"]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        if (try? p.run()) != nil {
            p.waitUntilExit()
            let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            if let r = out.range(of: "\"IOPlatformUUID\" = \""), let e = out[r.upperBound...].range(of: "\"") {
                uuid = String(out[r.upperBound..<e.lowerBound])
            } else if let m = try? NSRegularExpression(pattern: "[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}").firstMatch(in: out, range: NSRange(out.startIndex..., in: out)),
                      let rr = Range(m.range, in: out) {
                uuid = String(out[rr])
            }
        }
        if uuid.isEmpty { uuid = ProcessInfo.processInfo.hostName }
        return String(Util.sha256Hex(uuid).prefix(32))
    }

    static func b64UrlDecode(_ s: String) -> Data? { Data(base64Encoded: s) }

    static func normalizeKey(_ raw: String, premium: Bool) -> String {
        var cleaned = raw.filter { !$0.isWhitespace && $0 != "-" }
        if premium && cleaned.lowercased().hasPrefix("ds") { cleaned = String(cleaned.dropFirst(2)) }
        return cleaned
    }

    struct VerifyResult {
        var ok = false
        var message = ""
        var exp: Int64 = 0
        var mach = ""
        var nonce = ""
    }

    static func verify(_ rawKey: String) -> VerifyResult {
        var r = VerifyResult()
        let key = rawKey.filter { !$0.isWhitespace && $0 != "-" }
        let parts = key.split(separator: ".").map(String.init)
        guard parts.count == 2, let payload = b64UrlDecode(parts[0]), let sig = b64UrlDecode(parts[1]) else {
            r.message = "That key format is not right. Paste the full key exactly as given."
            return r
        }
        let normalized = parts[0] + "." + parts[1]
        var keyGen: Int64 = 0
        var hasGen = false
        if !payload.isEmpty && (payload[0] == 2 || payload[0] == 4) {
            // v2 compact keys: ECDSA P-256 over a binary payload. v4 adds a generation u32.
            guard ecVerify(payload: payload, sig: sig) else { r.message = "That key is not valid for Dragon Strap."; return r }
            guard payload.count >= 16, payload[1] == 0x44 /*D*/, payload[2] == 0x53 /*S*/ else {
                r.message = "That key is for a different product."; return r
            }
            r.exp = Int64(u32le(payload, 3))
            var machOff = 8
            if payload[0] == 4 {
                guard payload.count >= 12 else { r.message = "That key could not be read: malformed payload."; return r }
                keyGen = Int64(u32le(payload, 7)); hasGen = true; machOff = 12
            }
            guard machOff >= 1 else { r.message = "malformed"; return r }
            let machLen = Int(payload[machOff - 1])
            guard machOff + machLen + 8 <= payload.count else { r.message = "That key could not be read: malformed payload."; return r }
            r.mach = machLen == 0 ? "*" : payload[machOff..<(machOff + machLen)].map { String(format: "%02x", $0) }.joined()
            r.nonce = payload[(payload.count - 8)..<payload.count].map { String(format: "%02x", $0) }.joined()
        } else {
            // v1 legacy keys: RSA-3072 (PKCS1v15 + SHA256) over a JSON payload ({... "p":"DS" ...}).
            guard rsaVerify(payload: payload, sig: sig) else { r.message = "That key is not valid for Dragon Strap."; return r }
            guard let o = jparse(payload) as? JD else { r.message = "That key could not be read: malformed payload."; return r }
            guard jstr(o, "p") == "DS" else { r.message = "That key is for a different product."; return r }
            r.exp = jlong(o, "exp")
            r.mach = jstr(o, "mach").isEmpty ? "*" : jstr(o, "mach")
            r.nonce = jstr(o, "n")
        }
        let now = Int64(Date().timeIntervalSince1970)
        if r.exp > 0 && now > r.exp { r.message = "That key has expired. Ask selcouth for a new one."; return r }
        if r.mach != "*" && r.mach.lowercased() != machineHash() {
            r.message = "That key is tied to a different Mac. Ask selcouth for a key for this machine."
            return r
        }
        if isRevoked(normalized, gen: keyGen, hasGen: hasGen) {
            r.message = "This key has been restricted by selcouth. Ask selcouth for a new key."
            return r
        }
        r.ok = true; r.message = "License valid."
        return r
    }

    static func verifyPremium(_ rawKey: String) -> (ok: Bool, message: String) {
        var r = VerifyResult()
        let cleaned = rawKey.filter { !$0.isWhitespace && $0 != "-" }
        guard cleaned.hasPrefix("DS") else { return (false, "That premium key format is not right. It should start with DS-.") }
        let parts = String(cleaned.dropFirst(2)).split(separator: ".").map(String.init)
        guard parts.count == 2, let payload = b64UrlDecode(parts[0]), let sig = b64UrlDecode(parts[1]) else {
            return (false, "That premium key format is not right. Paste the full key exactly as given.")
        }
        guard payload.count >= 12, payload[0] == 3 || payload[0] == 5 else {
            return (false, "That key is not valid for Dragon Strap Premium.")
        }
        guard ecVerify(payload: payload, sig: sig) else { return (false, "That premium key is not valid.") }
        guard payload[1] == 0x50 /*P*/, payload[2] == 0x52 /*R*/ else { return (false, "That key is for a different product.") }
        r.exp = Int64(u32le(payload, 3))
        var keyGen: Int64 = 0
        var hasGen = false
        var machOff = 8
        if payload[0] == 5 {
            guard payload.count >= 16 else { return (false, "That premium key could not be read: malformed payload.") }
            keyGen = Int64(u32le(payload, 7)); hasGen = true; machOff = 12
        }
        let machLen = Int(payload[machOff - 1])
        guard machOff + machLen + 4 <= payload.count else { return (false, "That premium key could not be read: malformed payload.") }
        r.mach = machLen == 0 ? "*" : payload[machOff..<(machOff + machLen)].map { String(format: "%02x", $0) }.joined()
        let now = Int64(Date().timeIntervalSince1970)
        if r.exp > 0 && now > r.exp { return (false, "That premium key has expired. Ask selcouth for a new one.") }
        if r.mach != "*" && r.mach.lowercased() != machineHash() {
            return (false, "That premium key is tied to a different Mac. Ask selcouth for a key for this machine.")
        }
        if isRevoked(parts[0] + "." + parts[1], gen: keyGen, hasGen: hasGen) {
            return (false, "This premium key has been restricted by selcouth. Ask selcouth for a new key.")
        }
        return (true, "Premium valid.")
    }

    static func u32le(_ d: Data, _ off: Int) -> UInt32 {
        guard off + 4 <= d.count else { return 0 }
        return d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: off, as: UInt32.self) }
    }

    // Legacy RSA public key (same XML modulus/exponent the Windows build ships).
    private static let rsaModulusB64 = "1AEMO/ZXYN4cXAfSAIf3glVzQeB5hcgR5S7hE6Km3hWxSblv9E1HSFjVq3iVUSZgU1h99+T1GzUaomz3oui4pzpx76EFppStc3wt8SKkowzmLPUGyS5ywAmVAqeu3dRKbZwBe0VErBjMBI1+HPCFTcpLtEjt+46o8/5goffEXIYIgZTvObc94muFvS6VJiIvdHLUSYjHmHrhN/ehQv2WdpZ+eRdJa32sXEvMRvV7F+VPUAtAFQKkgrEtkb8M0Qz7uYe4OW3Esl39dhdvXAWx282PNx2y9BzGhBjYszzU6JNL3WglvkIGZ3UFfqMCvCpNa0WybQU7niKjV6GH6/ooGqE47iCZbKyT+dT4i5K7p8Hjlj5c1/HvrZO2hX3P+N0VLSzlgaxyJpb4jbU++1jOAWajFo3E4EDwFSllEJzeyxVEUGyXO+E4RRMikrs8DrKAF1rggrOkvs9fBe+rIm+2fsmEZwjWO7+ZHjlOnZy6tZqLBqBKxLZ9JGI94aoBuE1F"
    private static let rsaExponentB64 = "AQAB"

    static func rsaVerify(payload: Data, sig: Data) -> Bool {
        guard let mod = Data(base64Encoded: rsaModulusB64), let exp = Data(base64Encoded: rsaExponentB64),
              let key = rsaPublicKey(modulus: mod, exponent: exp) else { return false }
        var error: Unmanaged<CFError>?
        return SecKeyVerifySignature(key, .rsaSignatureDigestPKCS1v15SHA256, payload as CFData, sig as CFData, &error)
    }

    static func rsaPublicKey(modulus: Data, exponent: Data) -> SecKey? {
        func derLen(_ n: Int) -> Data {
            if n < 128 { return Data([UInt8(n)]) }
            var bytes: [UInt8] = []
            var v = n
            while v > 0 { bytes.insert(UInt8(v & 0xff), at: 0); v >>= 8 }
            return Data([UInt8(0x80 | bytes.count)] + bytes)
        }
        func tlv(_ tag: UInt8, _ content: Data) -> Data { Data([tag]) + derLen(content.count) + content }
        func integer(_ v: Data) -> Data {
            var b = v
            if let f = b.first, f & 0x80 != 0 { b.insert(0, at: 0) }
            return tlv(0x02, b)
        }
        let oid: [UInt8] = [0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01]
        let algId = tlv(0x30, tlv(0x06, Data(oid)) + tlv(0x05, Data()))
        var bitStringContent = Data([0])
        bitStringContent += tlv(0x30, integer(modulus) + integer(exponent))
        let spki = tlv(0x30, algId + tlv(0x03, bitStringContent))
        let attrs: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA, kSecAttrKeyClass as String: kSecAttrKeyClassPublic]
        return SecKeyCreateWithData(spki as CFData, attrs as CFDictionary, nil)
    }

    // ---- revocation manifest ----

    static func keyHash(_ normalized: String) -> String { Util.sha256Hex(normalized) }

    private static var lastFetchAttempt = Date.distantPast

    static func ensureRevocationLoaded(force: Bool = false) {
        lock.lock(); let loaded = revokedLoaded; let at = revokedFetchedAt; let lastTry = lastFetchAttempt; lock.unlock()
        if loaded && !force && Date().timeIntervalSince(at) < 6 * 3600 { return }
        // Throttle failed fetches so an offline Mac doesn't stall every key check.
        if !loaded && !force && Date().timeIntervalSince(lastTry) < 60 { return }
        lock.lock(); lastFetchAttempt = Date(); lock.unlock()
        if !loaded, let data = FileManager.default.contents(atPath: revocationFile),
           let text = String(data: data, encoding: .utf8) {
            tryApplyRevocation(text, persist: false)
        }
        if let r = try? Net.requestRaw(url: revocationUrl, timeout: 8), r.status == 200, let text = String(data: r.data, encoding: .utf8) {
            tryApplyRevocation(text, persist: true)
        }
    }

    static func tryApplyRevocation(_ json: String, persist: Bool) -> Bool {
        guard let o = jparse(Data(json.utf8)) as? JD else { return false }
        let gen = jint(o, "gen")
        var hashes: Set<String> = []
        for k in (o["keys"] as? [Any]) ?? [] { if let s = k as? String, !s.isEmpty { hashes.insert(s.lowercased()) } }
        let sigB64 = jstr(o, "sig")
        guard let sig = Data(base64Encoded: sigB64) else { return false }
        let canonical = "DS-REVOKE-v1|gen=\(gen)|keys=" + hashes.sorted().joined(separator: ",")
        guard ecVerify(payload: Data(canonical.utf8), sig: sig) else { return false }
        lock.lock()
        revokedGen = gen; revokedHashes = hashes; revokedFetchedAt = Date(); revokedLoaded = true
        lock.unlock()
        if persist {
            try? FileManager.default.createDirectory(atPath: AppPaths.appData, withIntermediateDirectories: true)
            try? Data(json.utf8).write(to: URL(fileURLWithPath: revocationFile), options: [.atomic])
        }
        Log.info("license", "revocation manifest loaded (gen=\(gen), restricted=\(hashes.count))")
        return true
    }

    static func isRevoked(_ normalized: String, gen: Int64, hasGen: Bool) -> Bool {
        ensureRevocationLoaded()
        lock.lock(); defer { lock.unlock() }
        if revokedHashes.contains(keyHash(normalized)) { return true }
        return hasGen ? gen < Int64(revokedGen) : revokedGen > 0
    }

    static func isOwnerMachine() -> Bool { machineHash().lowercased() == ownerMachineHash }

    static func storedValid() -> Bool {
        guard let data = FileManager.default.contents(atPath: licenseFile), let o = jparse(data) as? JD else { return false }
        let key = jstr(o, "key")
        if key.isEmpty { return false }
        return verify(key).ok
    }

    static func isLicensed() -> Bool { isOwnerMachine() || storedValid() }

    static func activate(_ rawKey: String) -> (ok: Bool, message: String) {
        let r = verify(rawKey)
        if !r.ok { return (false, r.message) }
        let cleaned = rawKey.filter { !$0.isWhitespace && $0 != "-" }
        try? FileManager.default.createDirectory(atPath: AppPaths.appData, withIntermediateDirectories: true)
        let record: JD = ["key": cleaned, "exp": r.exp, "mach": r.mach, "nonce": r.nonce,
                          "activatedAt": Int64(Date().timeIntervalSince1970)]
        jwriteDict(licenseFile, record)
        Log.info("license", "activated (exp=\(r.exp), mach=\(r.mach), nonce=\(r.nonce))")
        onActivated?()
        return (true, "Dragon Strap is unlocked. Welcome, and thank you for supporting selcouth.")
    }

    static func status() -> JD {
        let ok = storedValid()
        var exp: Int64 = 0
        if let data = FileManager.default.contents(atPath: licenseFile), let o = jparse(data) as? JD { exp = jlong(o, "exp") }
        let owner = isOwnerMachine()
        let expires: String
        if owner { expires = "lifetime (owner)" }
        else if exp == 0 { expires = "never" }
        else {
            let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
            expires = f.string(from: Date(timeIntervalSince1970: TimeInterval(exp)))
        }
        return ["licensed": ok || owner, "plan": owner ? "owner" : ok ? "licensed" : "none",
                "expires": expires, "machine": machineHash()]
    }
}
