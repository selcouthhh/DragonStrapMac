import Foundation
import CryptoKit

// Dragon Strap KeyGen for macOS — owner only. CLI twin of the Windows KeyGen
// (tools/KeyGen): same payload formats (v4 license / v5 premium), same
// universal-first machine binding, same revocation manifest signing, so keys
// minted here verify in both the Windows and Mac apps (both trust the
// original embedded SPKI and the current .ssh minting key).
//
// The EC private key lives at ~/.ssh/dragonstrap-ec-private.pkcs8
// (base64 PKCS#8 DER, same file the Windows KeyGen uses — copy it over).
// Generation/revocation state: ~/.ssh/dragonstrap-keygen-state.json
//
// Usage:
//   DragonStrapMacKeyGen <days> [label]
//     days: 0 = permanent, >0 = expires in N days. Keys work on any PC/Mac.
//     Legacy: pass a 32-char machine hash instead of a label for a bound key.
//   DragonStrapMacKeyGen premium <days> [label]
//   DragonStrapMacKeyGen machineid    -> this Mac's machine hash
//   DragonStrapMacKeyGen newkey       -> generate a new EC keypair file
//   DragonStrapMacKeyGen verify <key>
//   DragonStrapMacKeyGen restrict-all | activate-all | restrict <key>

func eprint(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }
func die(_ s: String, _ code: Int32 = 2) -> Never { eprint(s); exit(code) }

let home = FileManager.default.homeDirectoryForCurrentUser.path
func ecPrivPath() -> String {
    if let env = ProcessInfo.processInfo.environment["DRAGONSTRAP_EC_KEY"], !env.isEmpty { return env }
    return home + "/.ssh/dragonstrap-ec-private.pkcs8"
}
func statePath() -> String { home + "/.ssh/dragonstrap-keygen-state.json" }
func manifestLocalPath() -> String { home + "/.ssh/dragonstrap-revoked.json" }
let revocationUrl = "https://mantledb.sh/v2/dragonstrap/revoked"

func grouped(_ s: String) -> String {
    var out = ""
    for (i, c) in s.enumerated() {
        if i > 0 && i % 4 == 0 { out.append("-") }
        out.append(c)
    }
    return out
}

func sha256Hex(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
func sha256Hex(_ text: String) -> String { sha256Hex(Data(text.utf8)) }

func machineHash() -> String {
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
    return String(sha256Hex(uuid).prefix(32))
}

struct KeyState {
    var generation = 0
    var manifestGen = -1
    var revokedHashes: [String] = []
    var effectiveManifestGen: Int { manifestGen < 0 ? generation : manifestGen }
}

func loadState() -> KeyState {
    guard let data = FileManager.default.contents(atPath: statePath()),
          let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return KeyState() }
    var s = KeyState()
    s.generation = (o["generation"] as? NSNumber)?.intValue ?? 0
    s.manifestGen = (o["manifestGen"] as? NSNumber)?.intValue ?? -1
    s.revokedHashes = (o["revokedHashes"] as? [Any])?.compactMap { $0 as? String } ?? []
    return s
}

func saveState(_ s: KeyState) {
    let obj: [String: Any] = ["generation": s.generation, "manifestGen": s.manifestGen, "revokedHashes": s.revokedHashes]
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]) else { return }
    try? FileManager.default.createDirectory(atPath: home + "/.ssh", withIntermediateDirectories: true)
    try? data.write(to: URL(fileURLWithPath: statePath()), options: [.atomic])
}

func loadEc() -> P256.Signing.PrivateKey {
    let path = ecPrivPath()
    guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
        die("EC private key not found at \(path). Copy dragonstrap-ec-private.pkcs8 from the owner PC into ~/.ssh, or run: DragonStrapMacKeyGen newkey")
    }
    guard let der = Data(base64Encoded: text.trimmingCharacters(in: .whitespacesAndNewlines)),
          let key = try? P256.Signing.PrivateKey(derRepresentation: der) else {
        die("EC private key at \(path) could not be read (expected base64 PKCS#8).")
    }
    return key
}

func u32le(_ v: UInt32) -> [UInt8] { [UInt8(v & 0xff), UInt8((v >> 8) & 0xff), UInt8((v >> 16) & 0xff), UInt8((v >> 24) & 0xff)] }
func randomBytes(_ n: Int) -> [UInt8] { (0..<n).map { _ in UInt8.random(in: 0...255) } }

func makeEcKey(days: Int, mach: String) -> String {
    let exp: UInt32 = days == 0 ? 4102444800 : UInt32(Int64(Date().timeIntervalSince1970) + Int64(days) * 86400)
    let gen = UInt32(bitPattern: Int32(loadState().generation))
    var payload: [UInt8] = [4, 0x44, 0x53]
    payload += u32le(exp)
    payload += u32le(gen)
    if mach == "*" {
        payload.append(0)
    } else {
        var hex = mach
        while hex.count < 32 { hex.append("0") }
        hex = String(hex.prefix(32))
        var mh: [UInt8] = []
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let nxt = hex.index(idx, offsetBy: 2)
            mh.append(UInt8(hex[idx..<nxt], radix: 16) ?? 0)
            idx = nxt
        }
        payload.append(UInt8(mh.count))
        payload += mh
    }
    payload += randomBytes(8)
    let key = loadEc()
    do {
        let sig = try key.signature(for: Data(payload)).rawRepresentation
        return Data(payload).base64EncodedString() + "." + sig.base64EncodedString()
    } catch {
        die("signing failed: \(error.localizedDescription)")
    }
}

func makePremiumKey(days: Int, mach: String) -> String {
    let exp: UInt32 = days == 0 ? 4102444800 : UInt32(Int64(Date().timeIntervalSince1970) + Int64(days) * 86400)
    let gen = UInt32(bitPattern: Int32(loadState().generation))
    var payload: [UInt8] = [5, 0x50, 0x52]
    payload += u32le(exp)
    payload += u32le(gen)
    if mach == "*" {
        payload.append(0)
    } else {
        var hex = mach
        while hex.count < 32 { hex.append("0") }
        hex = String(hex.prefix(32))
        var mh: [UInt8] = []
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let nxt = hex.index(idx, offsetBy: 2)
            mh.append(UInt8(hex[idx..<nxt], radix: 16) ?? 0)
            idx = nxt
        }
        payload.append(UInt8(mh.count))
        payload += mh
    }
    payload += randomBytes(4)
    let key = loadEc()
    do {
        let sig = try key.signature(for: Data(payload)).rawRepresentation
        return "DS-" + Data(payload).base64EncodedString() + "." + sig.base64EncodedString()
    } catch {
        die("signing failed: \(error.localizedDescription)")
    }
}

func machAndLabel(_ args: [String], _ machIndex: Int, _ defaultLabel: String) -> (mach: String, label: String) {
    var mach = "*"
    var label = defaultLabel
    if args.count > machIndex {
        let a = args[machIndex].trimmingCharacters(in: .whitespaces)
        let low = a.lowercased()
        if low == "*" || low == "any" {
            if args.count > machIndex + 1 { label = args[machIndex + 1] }
        } else if (try? NSRegularExpression(pattern: "^[0-9a-f]{32}$").firstMatch(in: low, range: NSRange(low.startIndex..., in: low))) != nil {
            mach = low
            if args.count > machIndex + 1 { label = args[machIndex + 1] }
        } else {
            label = args[machIndex]
        }
    }
    return (mach, label)
}

func normalizeForHash(_ raw: String) -> String {
    var cleaned = raw.filter { !$0.isWhitespace && $0 != "-" }
    if cleaned.lowercased().hasPrefix("ds") { cleaned = String(cleaned.dropFirst(2)) }
    return cleaned
}
func keyHash(_ raw: String) -> String { sha256Hex(normalizeForHash(raw)) }

func buildManifest(_ s: KeyState) -> (json: String, gen: Int) {
    let hashes = Array(Set(s.revokedHashes.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty })).sorted()
    let gen = s.effectiveManifestGen
    let canonical = "DS-REVOKE-v1|gen=\(gen)|keys=" + hashes.joined(separator: ",")
    let key = loadEc()
    do {
        let sig = try key.signature(for: Data(canonical.utf8)).rawRepresentation
        let obj: [String: Any] = ["gen": gen, "keys": hashes, "sig": sig.base64EncodedString()]
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
        return (String(data: data, encoding: .utf8) ?? "{}", gen)
    } catch {
        die("manifest signing failed: \(error.localizedDescription)")
    }
}

func publish(_ s: KeyState) -> (posted: Bool, gen: Int, error: String) {
    let (json, gen) = buildManifest(s)
    try? FileManager.default.createDirectory(atPath: home + "/.ssh", withIntermediateDirectories: true)
    try? Data(json.utf8).write(to: URL(fileURLWithPath: manifestLocalPath()), options: [.atomic])
    guard var req = try? URLRequest(url: URL(string: revocationUrl)!) else { return (false, gen, "bad manifest URL") }
    req.httpMethod = "POST"
    req.httpBody = Data(json.utf8)
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.timeoutInterval = 20
    let sem = DispatchSemaphore(value: 0)
    var status = 0
    URLSession.shared.dataTask(with: req) { _, resp, err in
        if err == nil, let http = resp as? HTTPURLResponse { status = http.statusCode }
        sem.signal()
    }.resume()
    _ = sem.wait(timeout: .now() + 25)
    if (200...299).contains(status) { return (true, gen, "") }
    return (false, gen, status == 0 ? "network error/timeout" : "server answered \(status)")
}

let args = Array(CommandLine.arguments.dropFirst())

if args.first == "machineid" {
    print(machineHash())
    exit(0)
}

if args.first == "newkey" {
    let path = ecPrivPath()
    if FileManager.default.fileExists(atPath: path) {
        eprint("EC key already exists at " + path)
        exit(2)
    }
    let key = P256.Signing.PrivateKey()
    try? FileManager.default.createDirectory(atPath: home + "/.ssh", withIntermediateDirectories: true)
    try? key.derRepresentation.base64EncodedString().write(toFile: path, atomically: true, encoding: .utf8)
    print("EC PRIVATE KEY SAVED (keep secret): " + path)
    print("PUBLIC SPKI BASE64 (embed in License.swift / License.cs):")
    print(key.publicKey.derRepresentation.base64EncodedString())
    exit(0)
}

if args.first == "verify" {
    guard args.count >= 2 else { die("Usage: DragonStrapMacKeyGen verify <key>") }
    var k = args[1].filter { !$0.isWhitespace && $0 != "-" }
    if k.lowercased().hasPrefix("ds") { k = String(k.dropFirst(2)) }
    let parts = k.split(separator: ".").map(String.init)
    guard parts.count == 2, let payload = Data(base64Encoded: parts[0]), let sig = Data(base64Encoded: parts[1]) else {
        print("malformed key"); exit(1)
    }
    guard !payload.isEmpty, payload[0] >= 2, payload[0] <= 5 else {
        print("legacy RSA v1 key — signature is checked by the apps (RSA path); this tool verifies EC keys.")
        exit(1)
    }
    let key = loadEc()
    let ok: Bool
    if let s = try? P256.Signing.ECDSASignature(rawRepresentation: sig) {
        ok = key.publicKey.isValidSignature(s, for: payload)
    } else { ok = false }
    let v = payload[0]
    func u32be(_ off: Int) -> UInt32 { payload.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: off, as: UInt32.self) } }
    let genStr = v >= 4 && payload.count >= 11 ? String(u32be(7)) : "legacy"
    let exp = payload.count >= 7 ? u32be(3) : 0
    print(ok ? "VALID (signature ok) EC payload v=\(v) gen=\(genStr) exp=\(exp)" : "INVALID signature")
    exit(ok ? 0 : 1)
}

if args.first == "restrict-all" {
    var s = loadState()
    s.generation += 1
    s.manifestGen = s.generation
    saveState(s)
    let r = publish(s)
    print(r.posted ? "ALL KEYS RESTRICTED (generation \(r.gen)). New keys keep working." : "Restricted locally (generation \(r.gen)) but upload failed: \(r.error). Manifest saved at \(manifestLocalPath()) — upload it to the revoked manifest URL manually.")
    exit(r.posted ? 0 : 1)
}

if args.first == "activate-all" {
    var s = loadState()
    s.manifestGen = 0
    s.revokedHashes = []
    saveState(s)
    let r = publish(s)
    print(r.posted ? "ALL KEYS ACTIVATED again. Every previously issued key works again." : "Activated locally but upload failed: \(r.error). Manifest saved at \(manifestLocalPath()) — upload it to the revoked manifest URL manually.")
    exit(r.posted ? 0 : 1)
}

if args.first == "restrict" {
    guard args.count >= 2 else { die("Usage: DragonStrapMacKeyGen restrict <key>") }
    var s = loadState()
    let h = keyHash(args[1])
    if !s.revokedHashes.contains(h) { s.revokedHashes.append(h) }
    saveState(s)
    let r = publish(s)
    print(r.posted ? "That key is now restricted (generation \(r.gen))." : "Restricted locally (generation \(r.gen)) but upload failed: \(r.error). Manifest saved at \(manifestLocalPath()).")
    exit(r.posted ? 0 : 1)
}

if !FileManager.default.fileExists(atPath: ecPrivPath()) {
    die("EC private key not found at \(ecPrivPath()). Copy dragonstrap-ec-private.pkcs8 from the owner PC into ~/.ssh, or run: DragonStrapMacKeyGen newkey")
}

if args.first == "premium" {
    guard args.count >= 2, let days = Int(args[1]) else {
        die("Usage: DragonStrapMacKeyGen premium <days> [label]")
    }
    let (mach, label) = machAndLabel(args, 2, "premium")
    let key = makePremiumKey(days: days, mach: mach)
    print("Dragon Strap PREMIUM key (\(label), \(days == 0 ? "permanent" : "\(days)d"), \(mach == "*" ? "any PC/Mac" : "machine " + mach)):")
    print(grouped(key))
    exit(0)
}

guard let first = args.first, let days = Int(first) else {
    eprint("Usage: DragonStrapMacKeyGen <days> [label]")
    eprint("  days 0 = permanent; keys work on any PC/Mac (no machine ID needed)")
    eprint("  DragonStrapMacKeyGen premium <days> [label]  -> Premium (multi-instance) key")
    eprint("  Legacy: <days> <32-char machineHash> [label] mints a machine-bound key")
    eprint("  DragonStrapMacKeyGen machineid  -> prints this Mac's machine hash")
    exit(2)
}

let (mach, label) = machAndLabel(args, 1, "key")
let key = makeEcKey(days: days, mach: mach)
print("Dragon Strap license key (\(label), \(days == 0 ? "permanent" : "\(days)d"), \(mach == "*" ? "any PC/Mac" : "machine " + mach)):")
print(grouped(key))
exit(0)
