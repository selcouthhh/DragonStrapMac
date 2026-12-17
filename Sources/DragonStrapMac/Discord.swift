import Foundation

// Discord Rich Presence over Discord's local IPC unix socket
// ($TMPDIR/discord-ipc-0 on macOS, named pipes on Windows). Same public
// application id as the Windows build; the loop re-reads config each cycle.

enum DiscordRpc {
    static let applicationId = "1583010410406215742"

    private static let lock = NSLock()
    private static var fd: Int32 = -1
    private static var page = ""
    private static var startedFlag = false
    private static let startedAt = Int64(Date().timeIntervalSince1970)
    private static var wakeSem = DispatchSemaphore(value: 0)

    static func start() {
        lock.lock()
        if startedFlag { lock.unlock(); return }
        startedFlag = true
        let tab = AppConfig.load().activeTab
        if !tab.isEmpty { page = tab.prefix(1).uppercased() + String(tab.dropFirst()) }
        lock.unlock()
        DispatchQueue.global(qos: .background).async { loop() }
    }

    static func setEnabled(_ enabled: Bool) {
        if enabled { wakeSem.signal() } else { disconnect() }
    }

    static func setPage(_ newPage: String) {
        lock.lock()
        if page == newPage { lock.unlock(); return }
        page = newPage
        lock.unlock()
        pushActivity()
    }

    private static func disconnect() {
        lock.lock()
        if fd >= 0 { Darwin.close(fd); fd = -1 }
        lock.unlock()
    }

    private static func loop() {
        while true {
            var enabled = true
            do { enabled = AppConfig.load().discordRpc } catch { }
            if enabled && connect() {
                readLoop()
            }
            disconnect()
            _ = wakeSem.wait(timeout: .now() + 20)
        }
    }

    private static func socketPath(_ index: Int) -> String {
        NSTemporaryDirectory() + "discord-ipc-\(index)"
    }

    private static func connect() -> Bool {
        for i in 0..<10 {
            let path = socketPath(i)
            if !FileManager.default.fileExists(atPath: path) { continue }
            var addr = sockaddr_un()
            addr.sun_family = sa_family_t(AF_UNIX)
            let cap = MemoryLayout.size(ofValue: addr.sun_path)
            withUnsafeMutablePointer(to: &addr.sun_path) { p in
                p.withMemoryRebound(to: CChar.self, capacity: cap) { base in
                    path.withCString { src in
                        var j = 0
                        while j < cap - 1 && src[j] != 0 { base[j] = src[j]; j += 1 }
                        base[j] = 0
                    }
                }
            }
            let s = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
            if s < 0 { continue }
            let len = socklen_t(MemoryLayout<sockaddr_un>.size)
            var rc: Int32 = -1
            withUnsafeMutablePointer(to: &addr) { p in
                p.withMemoryRebound(to: sockaddr.self, capacity: 1) { sp in
                    rc = Darwin.connect(s, sp, len)
                }
            }
            if rc != 0 {
                Darwin.close(s)
                continue
            }
            lock.lock(); fd = s; lock.unlock()
            let handshake: JD = ["v": 1, "client_id": applicationId]
            if sendFrame(opcode: 0, json: handshake) {
                // drain the READY frame (best effort, short read)
                _ = readFrame(timeoutFd: s, seconds: 2)
                pushActivityLocked()
                return true
            }
            disconnect()
            return false
        }
        return false
    }

    private static func readLoop() {
        lock.lock(); let f = fd; lock.unlock()
        if f < 0 { return }
        var buf = [UInt8](repeating: 0, count: 8192)
        while true {
            let n = Darwin.read(f, &buf, buf.count)
            if n <= 0 { return }
        }
    }

    private static func readFrame(timeoutFd: Int32, seconds: Int) -> Bool {
        var pfd = pollfd(fd: timeoutFd, events: Int16(POLLIN), revents: 0)
        if Darwin.poll(&pfd, 1, Int32(seconds * 1000)) > 0 {
            var hdr = [UInt8](repeating: 0, count: 8)
            if Darwin.read(timeoutFd, &hdr, 8) != 8 { return false }
            let len = Int(hdr[4]) | Int(hdr[5]) << 8 | Int(hdr[6]) << 16 | Int(hdr[7]) << 24
            if len > 0 && len < 1024 * 1024 {
                var body = [UInt8](repeating: 0, count: len)
                var got = 0
                while got < len {
                    let n = Darwin.read(timeoutFd, &body[got], len - got)
                    if n <= 0 { return false }
                    got += n
                }
            }
            return true
        }
        return false
    }

    private static func sendFrame(opcode: UInt32, json: JD) -> Bool {
        lock.lock(); let f = fd; lock.unlock()
        if f < 0 { return false }
        guard let body = try? JSONSerialization.data(withJSONObject: json) else { return false }
        var hdr = Data()
        var op = opcode.littleEndian
        var ln = UInt32(body.count).littleEndian
        hdr.append(Data(bytes: &op, count: 4))
        hdr.append(Data(bytes: &ln, count: 4))
        hdr.append(body)
        return hdr.withUnsafeBytes { Darwin.write(f, $0.baseAddress, hdr.count) == hdr.count }
    }

    private static func pushActivityLocked() {
        lock.lock()
        let p = page
        lock.unlock()
        pushActivity(pageValue: p)
    }

    private static func pushActivity(pageValue: String? = nil) {
        lock.lock()
        let p = pageValue ?? page
        let hasFd = fd >= 0
        lock.unlock()
        if !hasFd { return }
        let pid = ProcessInfo.processInfo.processIdentifier
        let activity: JD = [
            "details": "Dragon Strap",
            "state": p.isEmpty ? "In Dragon Strap" : p,
            "timestamps": ["start": startedAt] as JD,
        ]
        let frame: JD = ["cmd": "SET_ACTIVITY", "args": ["pid": Int(pid), "activity": activity] as JD, "nonce": UUID().uuidString]
        _ = sendFrame(opcode: 1, json: frame)
    }
}
