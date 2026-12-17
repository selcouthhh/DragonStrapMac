import Foundation

// Synchronous HTTP (callers are already on background queues).

enum Net {
    static let userAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Safari/605.1.15"

    static func session(timeout: TimeInterval = 25) -> URLSession {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = timeout
        cfg.timeoutIntervalForResource = timeout * 2
        cfg.httpAdditionalHeaders = ["User-Agent": userAgent, "Accept-Language": "en-US,en;q=0.9"]
        return URLSession(configuration: cfg)
    }

    struct RawResponse {
        var status: Int
        var headers: [String: String]
        var data: Data
    }

    static func requestRaw(url: String, cookie: String = "", method: String = "GET", body: String? = nil, csrf: String? = nil, timeout: TimeInterval = 25) throws -> RawResponse {
        guard let u = URL(string: url) else { throw fail("Bad URL: " + url) }
        var req = URLRequest(url: u)
        req.httpMethod = method
        if !cookie.isEmpty { req.setValue(".ROBLOSECURITY=" + cookie, forHTTPHeaderField: "Cookie") }
        req.setValue("https://www.roblox.com", forHTTPHeaderField: "Origin")
        req.setValue("https://www.roblox.com/", forHTTPHeaderField: "Referer")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let csrf = csrf { req.setValue(csrf, forHTTPHeaderField: "X-CSRF-TOKEN") }
        if let body = body {
            req.httpBody = Data(body.utf8)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        let sem = DispatchSemaphore(value: 0)
        var result: Result<RawResponse, Error>?
        let task = session(timeout: timeout).dataTask(with: req) { data, resp, err in
            if let err = err { result = .failure(err); sem.signal(); return }
            let http = resp as? HTTPURLResponse
            var hdrs: [String: String] = [:]
            if let http = http { for (k, v) in http.allHeaderFields { hdrs[String(describing: k).lowercased()] = String(describing: v) } }
            result = .success(RawResponse(status: http?.statusCode ?? 0, headers: hdrs, data: data ?? Data()))
            sem.signal()
        }
        task.resume()
        sem.wait()
        switch result! {
        case .success(let r): return r
        case .failure(let e): throw fail(e.localizedDescription)
        }
    }

    /// Parsed JSON body, or nil for an empty body. Mirrors the Windows GetJson errors.
    static func getJSON(url: String, cookie: String, method: String = "GET", body: String? = nil) throws -> Any? {
        let r = try requestRaw(url: url, cookie: cookie, method: method, body: body)
        let text = String(data: r.data, encoding: .utf8) ?? ""
        if r.status == 401 { throw fail("Roblox rejected the login. Sign in to Roblox again.") }
        if !(200...299).contains(r.status) {
            throw fail("Roblox answered with status \(r.status): " + (text.count > 180 ? String(text.prefix(180)) : text))
        }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
        return jparse(r.data)
    }

    static func sendWithCsrf(url: String, cookie: String, method: String, body: String? = "{}") throws -> Any? {
        var token: String? = nil
        for _ in 0..<3 {
            let r = try requestRaw(url: url, cookie: cookie, method: method, body: method == "DELETE" ? nil : body, csrf: token)
            let text = String(data: r.data, encoding: .utf8) ?? ""
            if r.status == 403, let t = r.headers["x-csrf-token"], !t.isEmpty { token = t; continue }
            if r.status == 401 { throw fail("Roblox rejected the login. Sign in to Roblox again.") }
            if !(200...299).contains(r.status) {
                var detail = ""
                if let o = jparse(r.data) as? JD, let errs = o["errors"] as? [Any], let e0 = errs.first as? JD {
                    detail = jstr(e0, "message")
                }
                throw fail("Roblox answered with status \(r.status)" + (detail.isEmpty ? "." : ": " + detail) + " (The group may be closed, approval-only, or you may already be a member.)")
            }
            if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return nil }
            return jparse(r.data)
        }
        throw fail("Roblox would not issue a CSRF token. Sign in to Roblox again and retry.")
    }

    static func download(_ url: String) throws -> Data {
        let r = try requestRaw(url: url)
        if !(200...299).contains(r.status) { throw fail("Download failed (\(r.status)).") }
        return r.data
    }

    static func downloadToFile(url: String, dest: String, progress: ((Int) -> Void)?) throws {
        guard let u = URL(string: url) else { throw fail("Bad URL: " + url) }
        let sem = DispatchSemaphore(value: 0)
        var err: Error?
        let delegate = DownloadDelegate { pct in
            DispatchQueue.global().async { progress?(pct) }
        }
        let sess = URLSession(configuration: .default, delegate: delegate, delegateQueue: nil)
        let task = sess.downloadTask(with: u) { tmp, _, e in
            if let e = e { err = e; sem.signal(); return }
            if let tmp = tmp {
                try? FileManager.default.removeItem(atPath: dest)
                try? FileManager.default.copyItem(at: tmp, to: URL(fileURLWithPath: dest))
            }
            sem.signal()
        }
        task.resume()
        sem.wait()
        if let err = err { throw fail(err.localizedDescription) }
        if !FileManager.default.fileExists(atPath: dest) { throw fail("Download failed.") }
    }
}

final class DownloadDelegate: NSObject, URLSessionDownloadDelegate {
    var onProgress: ((Int) -> Void)?
    private var lastPct = -1
    init(_ onProgress: @escaping (Int) -> Void) { self.onProgress = onProgress }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 {
            let pct = Int(totalBytesWritten * 100 / totalBytesExpectedToWrite)
            if pct != lastPct && pct % 2 == 0 { lastPct = pct; onProgress?(pct) }
        }
    }
    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {}
}

func netscapeFromCookies(_ cookies: [(name: String, value: String, httpOnly: Bool, secure: Bool, domain: String, path: String)]) -> String {
    cookies.map { c in
        let domain = c.domain.isEmpty ? ".roblox.com" : c.domain
        let prefix = c.httpOnly ? "#HttpOnly_" : ""
        let df = domain.hasPrefix(".") ? domain : "." + domain
        return "\(prefix)\(df)\tTRUE\t\(c.path.isEmpty ? "/" : c.path)\t\(c.secure ? "TRUE" : "FALSE")\t0\t\(c.name)\t\(c.value)"
    }.joined(separator: "; ")
}

func extractCookie(_ netscape: String, _ name: String) -> String {
    if netscape.isEmpty { return "" }
    let marker = "\t" + name + "\t"
    guard let r = netscape.range(of: marker) else { return "" }
    let rest = netscape[r.upperBound...]
    let end = rest.firstIndex(where: { $0 == ";" || $0 == "\n" || $0 == "\r" }) ?? rest.endIndex
    return String(rest[..<end]).trimmingCharacters(in: .whitespaces)
}
