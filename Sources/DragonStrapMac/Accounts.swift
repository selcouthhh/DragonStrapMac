import Foundation

// Saved Roblox accounts. On macOS a saved login is either the client's exact
// binarycookies file bytes ("blob", captured from the client jar) or a
// netscape cookie string ("netscape", from the sign-in window / pasted
// cookie). Both are AES-GCM encrypted with a Keychain-held key at rest.

enum AccountsService {
    typealias Entry = JD

    static func loadStore() -> (active: Int64, accounts: [Entry]) {
        let d = jreadDict(AppPaths.accountsFile)
        let accounts = ((d["accounts"] as? [Any]) ?? []).map { jdict($0) }
        return (jlong(d, "active"), accounts)
    }

    static func saveStore(active: Int64, accounts: [Entry]) {
        jwriteDict(AppPaths.accountsFile, ["active": active, "accounts": accounts])
    }

    static func decryptEntry(_ e: Entry) -> Data? {
        let b64 = jstr(e, "cookie")
        if b64.isEmpty { return nil }
        return Vault.decrypt(b64)
    }

    static func netscapeFor(_ e: Entry) -> String {
        guard let data = decryptEntry(e) else { return "" }
        if jstr(e, "ck") == "blob" {
            guard let list = BinaryCookies.parse(data) else { return "" }
            return netscapeFromCookies(list.map { ($0.name, $0.value, ($0.flags & 4) != 0, ($0.flags & 1) != 0, $0.domain, $0.path) })
        }
        return String(data: data, encoding: .utf8) ?? ""
    }

    static func cookieFor(_ e: Entry?) -> String {
        guard let e = e else { return "" }
        return extractCookie(netscapeFor(e), ".ROBLOSECURITY")
    }

    static func find(_ userId: Int64) -> Entry? {
        loadStore().accounts.first { jlong($0, "userId") == userId }
    }
    static func saved() -> [Entry] { loadStore().accounts }

    static func bestCookie() -> String {
        let store = loadStore()
        let active = store.accounts.first { jlong($0, "userId") == store.active }
        let c = cookieFor(active)
        if !c.isEmpty { return c }
        return CookieJar.currentSecurityCookie()
    }

    static func localPayload(active: Int64, accounts: [Entry], message: String? = nil) -> JD {
        let cookieHere = CookieJar.fileExists
        let appUser = appStorageUserId()
        var signedIn: Int64 = 0
        if cookieHere {
            signedIn = accounts.first { jlong($0, "userId") == active }.map { jlong($0, "userId") } ?? appUser
        }
        let list: [Any] = accounts.map { a in
            ["userId": jlong(a, "userId"), "username": jstr(a, "username"), "displayName": jstr(a, "displayName"),
             "savedAt": jstr(a, "savedAt"), "headshot": jstr(a, "headshot"), "active": jlong(a, "userId") == active] as JD
        }
        var obj: JD = ["accounts": list, "activeUserId": active, "signedInId": signedIn,
                       "profileUserId": active > 0 ? active : signedIn, "cookieFile": cookieHere,
                       "robloxRunning": Util.robloxRunning(), "store": AppPaths.accountsFile]
        if let message = message { obj["message"] = message }
        return obj
    }

    static func get() -> JD {
        let s = loadStore()
        return localPayload(active: s.active, accounts: s.accounts)
    }

    /// Roblox's own app storage (~/Library/Roblox/LocalStorage/appStorage.json)
    /// records who is signed in; used when no saved account matches.
    static func appStorageUserId() -> Int64 {
        guard let data = FileManager.default.contents(atPath: AppPaths.robloxAppStorage) else { return 0 }
        if let o = jparse(data) as? JD { return jlong(o, "UserId") }
        if let pl = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? JD {
            return jlong(pl, "UserId")
        }
        return 0
    }

    static func saveCurrent() throws -> JD {
        let jar = AppPaths.robloxCookies
        guard let bytes = FileManager.default.contents(atPath: jar),
              let list = BinaryCookies.parse(bytes),
              list.contains(where: { $0.name == ".ROBLOSECURITY" && !$0.value.isEmpty }) else {
            throw fail("Roblox is not signed in on this Mac yet. Sign in first, then press Save current.")
        }
        return try saveValidated(kind: "blob", payload: bytes, makeActive: true)
    }

    static func saveNetscape(_ netscape: String, makeActive: Bool) throws -> JD {
        return try saveValidated(kind: "netscape", payload: Data(netscape.utf8), makeActive: makeActive)
    }

    static func saveBlobUnchecked(_ bytes: Data) throws -> JD {
        return try saveValidated(kind: "blob", payload: bytes, makeActive: false)
    }

    private static func saveValidated(kind: String, payload: Data, makeActive: Bool) throws -> JD {
        let security: String
        if kind == "blob" {
            guard let list = BinaryCookies.parse(payload) else { throw fail("That login file could not be read.") }
            security = list.first(where: { $0.name == ".ROBLOSECURITY" })?.value ?? ""
        } else {
            security = extractCookie(String(data: payload, encoding: .utf8) ?? "", ".ROBLOSECURITY")
        }
        if security.isEmpty { throw fail("That login has no .ROBLOSECURITY cookie. Sign in again and retry.") }
        let user: JD
        do {
            guard let node = try Net.getJSON(url: "https://users.roblox.com/v1/users/authenticated", cookie: security) as? JD else {
                throw fail("Roblox did not return an account for that login.")
            }
            user = node
        } catch let e as DSFailure {
            throw DSFailure(message: "Could not ask Roblox who is signed in: " + e.message)
        }
        let id = jlong(user, "id")
        let name = jstr(user, "name")
        let display = jstr(user, "displayName").isEmpty ? name : jstr(user, "displayName")
        if id == 0 { throw fail("Roblox did not return an account for that login.") }
        guard let encrypted = Vault.encrypt(payload) else { throw fail("The Mac Keychain refused to store this login.") }

        var store = loadStore()
        var accounts = store.accounts
        var entry = accounts.first(where: { jlong($0, "userId") == id }) ?? ["userId": id]
        if jstr(entry, "headshot").isEmpty {
            entry["headshot"] = thumbnail("avatar-headshot", id)
        }
        entry["userId"] = id
        entry["username"] = name
        entry["displayName"] = display
        entry["savedAt"] = Util.formatStamp(Date())
        entry["cookie"] = encrypted
        entry["ck"] = kind
        if let idx = accounts.firstIndex(where: { jlong($0, "userId") == id }) { accounts[idx] = entry } else { accounts.append(entry) }
        if makeActive { store.active = id }
        saveStore(active: store.active, accounts: accounts)
        Log.info("accounts", "saved \(name) (\(id))\(makeActive ? " (active)" : "")")
        var payload = localPayload(active: store.active, accounts: accounts, message: "Saved \(display) for this Mac.")
        payload["savedUserId"] = id
        return payload
    }

    static func extractSecurityInput(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let r = text.range(of: ".ROBLOSECURITY", options: .caseInsensitive) {
            var rest = String(text[r.upperBound...])
            rest = rest.trimmingCharacters(in: .whitespaces)
            if rest.hasPrefix("=") { rest = String(rest.dropFirst()) }
            if let end = rest.firstIndex(where: { $0 == ";" || $0 == "\n" || $0 == "\r" || $0 == "\t" || $0 == " " }) {
                rest = String(rest[..<end])
            }
            return rest.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
        }
        if let end = text.firstIndex(where: { $0 == ";" || $0 == "\n" || $0 == "\r" || $0 == "\t" || $0 == " " }) {
            text = String(text[..<end])
        }
        return text.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
    }

    static func addCookie(_ raw: String) throws -> JD {
        let security = extractSecurityInput(raw)
        if security.count < 20 { throw fail("That does not look like a .ROBLOSECURITY cookie. Paste the full cookie value.") }
        let netscape = "#HttpOnly_.roblox.com\tTRUE\t/\tTRUE\t0\t.ROBLOSECURITY\t" + security
        return try saveNetscape(netscape, makeActive: false)
    }

    static func importCookies(_ text: String) -> JD {
        var added = 0, failed = 0, skipped = 0
        var firstError = ""
        for rawLine in text.components(separatedBy: CharacterSet(charactersIn: "\n\r")) {
            let t = rawLine.trimmingCharacters(in: .whitespaces)
            if t.isEmpty || t.hasPrefix("#") { skipped += 1; continue }
            do { _ = try addCookie(t); added += 1 }
            catch let e as DSFailure { failed += 1; if firstError.isEmpty { firstError = e.message } }
            catch { failed += 1 }
        }
        let store = loadStore()
        var payload = localPayload(active: store.active, accounts: store.accounts)
        payload["added"] = added; payload["failed"] = failed; payload["skipped"] = skipped
        payload["message"] = added > 0
            ? "Imported \(added) account(s)\(failed > 0 ? ", \(failed) failed" : "")."
            : "No accounts were imported." + (firstError.isEmpty ? "" : " First error: " + firstError)
        Log.info("accounts", "cookie import: \(added) added, \(failed) failed, \(skipped) skipped")
        return payload
    }

    static func writeCookieFileTo(_ path: String, _ entry: Entry) throws {
        if jstr(entry, "ck") == "blob", let bytes = decryptEntry(entry) {
            let dir = (path as NSString).deletingLastPathComponent
            try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            let tmp = path + ".tmp"
            try bytes.write(to: URL(fileURLWithPath: tmp))
            if FileManager.default.fileExists(atPath: path) { try FileManager.default.removeItem(atPath: path) }
            try FileManager.default.moveItem(atPath: tmp, toPath: path)
            return
        }
        let security = cookieFor(entry)
        if security.isEmpty { throw fail("That saved login could not be read on this Mac.") }
        try CookieJar.writeCookies(to: path, [CookieJar.securityCookieJar(security)])
    }

    @discardableResult
    static func applyActiveToMainCookie() -> Bool {
        if Util.robloxRunning() { return false }
        let store = loadStore()
        guard let account = store.accounts.first(where: { jlong($0, "userId") == store.active }),
              !jstr(account, "cookie").isEmpty else { return false }
        do {
            try writeCookieFileTo(AppPaths.robloxCookies, account)
            Log.info("accounts", "auto-login prepared for \(jstr(account, "username")) (\(jlong(account, "userId")))")
            return true
        } catch {
            Log.warn("accounts", "auto-login skipped: \(error.localizedDescription)")
            return false
        }
    }

    static func switchAccount(_ userId: Int64) throws -> JD {
        let store = loadStore()
        guard let account = store.accounts.first(where: { jlong($0, "userId") == userId }) else {
            throw fail("That login is not saved on this Mac.")
        }
        if Util.robloxRunning() { throw fail("Close Roblox first, then switch accounts.") }
        try writeCookieFileTo(AppPaths.robloxCookies, account)
        saveStore(active: userId, accounts: store.accounts)
        Log.info("accounts", "switched to \(jstr(account, "username")) (\(userId))")
        return localPayload(active: userId, accounts: store.accounts, message: "Now signed in as \(jstr(account, "displayName")). Start Roblox again to use it.")
    }

    static func remove(_ userId: Int64) -> JD {
        var store = loadStore()
        store.accounts.removeAll { jlong($0, "userId") == userId }
        if store.active == userId { store.active = store.accounts.first.map { jlong($0, "userId") } ?? 0 }
        saveStore(active: store.active, accounts: store.accounts)
        return localPayload(active: store.active, accounts: store.accounts)
    }

    static func thumbnail(_ kind: String, _ userId: Int64, _ size: String = "420x420") -> String {
        guard let node = try? Net.getJSON(url: "https://thumbnails.roblox.com/v1/users/\(kind)?userIds=\(userId)&size=\(size)&format=Png&isCircular=false", cookie: "") as? JD,
              let data = node["data"] as? [Any], let first = data.first as? JD else { return "" }
        return jstr(first, "imageUrl")
    }

    static func profile(_ userId: Int64, _ force: Bool) throws -> JD {
        if userId <= 0 { throw fail("No Roblox account is linked yet.") }
        let cookie = bestCookie()
        if cookie.isEmpty { throw fail("Sign in to Roblox once, then press Save current.") }
        let cacheFile = AppPaths.cacheDir + "/profile-\(userId).json"
        var profile: JD? = nil
        if !force, let data = FileManager.default.contents(atPath: cacheFile),
           let mtime = (try? FileManager.default.attributesOfItem(atPath: cacheFile)[.modificationDate] as? Date) ?? nil,
           Date().timeIntervalSince(mtime) < 600 {
            profile = jparse(data) as? JD
        }
        if profile == nil {
            guard let user = try Net.getJSON(url: "https://users.roblox.com/v1/users/\(userId)", cookie: cookie) as? JD else {
                throw fail("Roblox did not return that profile.")
            }
            var followers: Int64 = 0, following: Int64 = 0
            if let n = try? Net.getJSON(url: "https://friends.roblox.com/v1/users/\(userId)/followers/count", cookie: cookie) as? JD { followers = jlong(n, "count") }
            if let n = try? Net.getJSON(url: "https://friends.roblox.com/v1/users/\(userId)/followings/count", cookie: cookie) as? JD { following = jlong(n, "count") }
            let headshot = thumbnail("avatar-headshot", userId)
            let bust = thumbnail("avatar-bust", userId)
            var p: JD = ["id": jlong(user, "id") == 0 ? userId : jlong(user, "id"),
                         "username": jstr(user, "name"),
                         "displayName": jstr(user, "displayName").isEmpty ? jstr(user, "name") : jstr(user, "displayName"),
                         "description": jstr(user, "description"), "created": jstr(user, "created"),
                         "verified": jbool(user, "hasVerifiedBadge"),
                         "banned": jbool(user, "isBanned"), "followers": followers, "following": following,
                         "headshot": headshot, "bust": bust]
            _ = p
            try? FileManager.default.createDirectory(atPath: AppPaths.cacheDir, withIntermediateDirectories: true)
            try? jdata(p, pretty: false).write(to: URL(fileURLWithPath: cacheFile))
            Log.info("accounts", "profile loaded for \(userId)")
            var store = loadStore()
            if let idx = store.accounts.firstIndex(where: { jlong($0, "userId") == userId }),
               !headshot.isEmpty && jstr(store.accounts[idx], "headshot") != headshot {
                store.accounts[idx]["headshot"] = headshot
                saveStore(active: store.active, accounts: store.accounts)
            }
            profile = p
        }
        let store = loadStore()
        var payload = localPayload(active: store.active, accounts: store.accounts)
        payload["profile"] = profile ?? [:]
        return payload
    }

    static func signOut() -> JD {
        let store = loadStore()
        saveStore(active: 0, accounts: store.accounts)
        try? FileManager.default.removeItem(atPath: AppPaths.robloxCookies)
        SocialService.resetCache()
        Log.info("accounts", "signed out (cookie file cleared)")
        return localPayload(active: 0, accounts: store.accounts, message: "Signed out of Roblox on this Mac. Sign in to Roblox again to use another account.")
    }

    private static func headshotsFor(_ ids: [Int64], _ take: Int) -> [Int64: String] {
        var map: [Int64: String] = [:]
        if ids.isEmpty { return map }
        let url = "https://thumbnails.roblox.com/v1/users/avatar-headshot?userIds=" + ids.prefix(take).map(String.init).joined(separator: ",") + "&size=48x48&format=Png&isCircular=true"
        if let node = try? Net.getJSON(url: url, cookie: "") as? JD, let data = node["data"] as? [Any] {
            for t in data { let o = jdict(t); map[jlong(o, "targetId")] = jstr(o, "imageUrl") }
        }
        return map
    }

    private static func gameIconsFor(_ placeIds: [Int64]) -> [Int64: String] {
        var map: [Int64: String] = [:]
        if placeIds.isEmpty { return map }
        let url = "https://thumbnails.roblox.com/v1/places/gameicons?placeIds=" + placeIds.prefix(24).map(String.init).joined(separator: ",") + "&size=150x150&format=Png&isCircular=false"
        if let node = try? Net.getJSON(url: url, cookie: "") as? JD, let data = node["data"] as? [Any] {
            for t in data { let o = jdict(t); map[jlong(o, "targetId")] = jstr(o, "imageUrl") }
        }
        return map
    }

    static func extras(_ userId: Int64) throws -> JD {
        if userId <= 0 { throw fail("No Roblox account is linked yet.") }
        let cookie = bestCookie()
        var wearing: [Any] = []
        if let node = try? Net.getJSON(url: "https://avatar.roblox.com/v1/users/\(userId)/currently-wearing", cookie: cookie) as? JD {
            let assetIds = ((node["assetIds"] as? [Any]) ?? []).compactMap { ($0 as? NSNumber)?.int64Value }
            var details: [Int64: (String, String)] = [:]
            let detailsLock = NSLock()
            let group = DispatchGroup()
            let q = DispatchQueue.global()
            for id in assetIds {
                group.enter()
                q.async {
                    defer { group.leave() }
                    let value: (String, String)
                    if let d = try? Net.getJSON(url: "https://economy.roblox.com/v1/assets/\(id)/details", cookie: cookie) as? JD {
                        value = (jstr(d, "Name"), jstr(jdict(d["AssetType"]), "Name"))
                    } else { value = ("", "") }
                    detailsLock.lock(); details[id] = value; detailsLock.unlock()
                }
            }
            group.wait()
            wearing = assetIds.map { id in
                ["id": id, "name": details[id]?.0 ?? "", "itemType": details[id]?.1 ?? "",
                 "thumbnail": "https://www.roblox.com/asset-thumbnail/image?assetId=\(id)&width=150&height=150&format=png"] as JD
            }
        }

        var favorites: [Any] = []
        if let node = try? Net.getJSON(url: "https://games.roblox.com/v1/users/\(userId)/favorites/games?sortOrder=Desc&limit=12", cookie: cookie) as? JD {
            var rows: [(Int64, String, String, Int64)] = []
            for item in (node["data"] as? [Any]) ?? [] {
                let o = jdict(item)
                let place = jdict(o["place"])
                let pid = jlong(place, "id") != 0 ? jlong(place, "id") : jlong(o, "placeId")
                if pid <= 0 { continue }
                let name = jstr(place, "name").isEmpty ? jstr(o, "name") : jstr(place, "name")
                let creator = jstr(jdict(place["creator"]), "name")
                rows.append((pid, name.isEmpty ? "Place \(pid)" : name, creator, jlong(place, "visits")))
            }
            let icons = gameIconsFor(rows.map { $0.0 })
            favorites = rows.map { ["placeId": $0.0, "name": $0.1, "creator": $0.2, "visits": $0.3, "icon": icons[$0.0] ?? ""] as JD }
        }

        var created: [Any] = []
        if let node = try? Net.getJSON(url: "https://games.roblox.com/v1/users/\(userId)/games?accessFilter=All&sortOrder=Asc&limit=50", cookie: cookie) as? JD {
            var rows: [(Int64, String, Int64, Int64)] = []
            for item in (node["data"] as? [Any]) ?? [] {
                let o = jdict(item)
                let pid = jlong(o, "placeId")
                if pid <= 0 { continue }
                rows.append((pid, jstr(o, "name"), jlong(o, "playing"), jlong(o, "visits")))
            }
            let icons = gameIconsFor(rows.map { $0.0 })
            created = rows.map { ["placeId": $0.0, "name": $0.1, "playing": $0.2, "visits": $0.3, "icon": icons[$0.0] ?? ""] as JD }
        }

        var groups: [Any] = []
        if let node = try? Net.getJSON(url: "https://groups.roblox.com/v1/users/\(userId)/groups/roles", cookie: cookie) as? JD {
            let data = (node["data"] as? [Any]) ?? []
            let gids = data.map { jlong(jdict(jdict($0)["group"]), "id") }.filter { $0 > 0 }
            var icons: [Int64: String] = [:]
            if !gids.isEmpty, let thumbs = try? Net.getJSON(url: "https://thumbnails.roblox.com/v1/groups/icons?groupIds=" + gids.prefix(100).map(String.init).joined(separator: ",") + "&size=150x150&format=Png&isCircular=false", cookie: "") as? JD {
                for t in (thumbs["data"] as? [Any]) ?? [] { let o = jdict(t); icons[jlong(o, "targetId")] = jstr(o, "imageUrl") }
            }
            groups = data.compactMap { item -> JD? in
                let o = jdict(item)
                let g = jdict(o["group"])
                let gid = jlong(g, "id")
                if gid <= 0 { return nil }
                return ["id": gid, "name": jstr(g, "name"), "members": jlong(g, "memberCount"), "emblem": icons[gid] ?? ""] as JD
            }
        }

        var friendsPrev: [Any] = [], followersPrev: [Any] = [], followingPrev: [Any] = []
        var friendsCount: Int64 = 0, followersCount: Int64 = 0, followingCount: Int64 = 0
        if let node = try? Net.getJSON(url: "https://friends.roblox.com/v1/users/\(userId)/friends", cookie: cookie) as? JD {
            let data = (node["data"] as? [Any]) ?? []
            friendsCount = Int64(data.count)
            let ids = data.map { jlong(jdict($0), "id") }.filter { $0 > 0 }
            let heads = headshotsFor(ids, 8)
            friendsPrev = ids.prefix(8).map { ["id": $0, "headshot": heads[$0] ?? ""] as JD }
        }
        if let n = try? Net.getJSON(url: "https://friends.roblox.com/v1/users/\(userId)/followers/count", cookie: cookie) as? JD { followersCount = jlong(n, "count") }
        if let n = try? Net.getJSON(url: "https://friends.roblox.com/v1/users/\(userId)/followings/count", cookie: cookie) as? JD { followingCount = jlong(n, "count") }
        func previewList(_ kind: String) -> [Any] {
            guard let node = try? Net.getJSON(url: "https://friends.roblox.com/v1/users/\(userId)/\(kind)?limit=8&sortOrder=Desc", cookie: cookie) as? JD else { return [] }
            let ids = ((node["data"] as? [Any]) ?? []).map { jlong(jdict($0), "id") }.filter { $0 > 0 }
            let heads = headshotsFor(ids, 8)
            return ids.prefix(8).map { ["id": $0, "headshot": heads[$0] ?? ""] as JD }
        }
        followersPrev = previewList("followers")
        followingPrev = previewList("followings")

        return ["userId": userId, "wearing": wearing, "favorites": favorites, "created": created, "groups": groups,
                "preview": ["friends": friendsPrev, "followers": followersPrev, "following": followingPrev,
                            "friendsCount": friendsCount, "followersCount": followersCount, "followingCount": followingCount] as JD]
    }
}
