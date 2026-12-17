import Foundation

enum SocialService {
    static var loginRequested: (() -> Void)?
    private static let lock = NSLock()
    private static var authCacheId: Int64 = 0
    private static var authCacheName = ""
    private static var authCacheDisplay = ""
    private static var authCookie = ""
    private static var authAt = Date.distantPast

    static func resetCache() {
        lock.lock(); defer { lock.unlock() }
        authCacheId = 0; authCacheName = ""; authCacheDisplay = ""; authCookie = ""; authAt = .distantPast
    }

    static func auth(_ cookie: String) throws -> (id: Int64, name: String, display: String) {
        lock.lock()
        if cookie == authCookie && authCacheId != 0 && Date().timeIntervalSince(authAt) < 60 {
            let c = (authCacheId, authCacheName, authCacheDisplay); lock.unlock(); return c
        }
        lock.unlock()
        guard let node = try Net.getJSON(url: "https://users.roblox.com/v1/users/authenticated", cookie: cookie) as? JD else {
            throw fail("Roblox did not recognise the current login.")
        }
        let id = jlong(node, "id")
        if id == 0 { throw fail("Roblox did not recognise the current login.") }
        lock.lock()
        authCacheId = id; authCacheName = jstr(node, "name"); authCacheDisplay = jstr(node, "displayName")
        authCookie = cookie; authAt = Date()
        lock.unlock()
        return (id, jstr(node, "name"), jstr(node, "displayName"))
    }

    private static func headshot(_ userId: Int64, _ size: String) -> String {
        guard let node = try? Net.getJSON(url: "https://thumbnails.roblox.com/v1/users/avatar-headshot?userIds=\(userId)&size=\(size)&format=Png&isCircular=false", cookie: "") as? JD,
              let data = node["data"] as? [Any], let first = data.first as? JD else { return "" }
        return jstr(first, "imageUrl")
    }

    static func friends() -> JD {
        let cookie = AccountsService.bestCookie()
        if cookie.isEmpty {
            return ["count": 0, "online": 0, "userId": 0, "items": [Any](),
                    "error": "Sign in to Roblox to see your friends.", "needsLogin": true, "signedIn": false]
        }
        do {
            let me = try auth(cookie)
            guard let friendsNode = try Net.getJSON(url: "https://friends.roblox.com/v1/users/\(me.id)/friends", cookie: cookie) as? JD else {
                throw fail("Roblox did not return your friends list.")
            }
            let data = (friendsNode["data"] as? [Any]) ?? []
            let ids = data.map { jlong(jdict($0), "id") }.filter { $0 > 0 }

            var online: Set<Int64> = []
            if !ids.isEmpty {
                let body = (try? JSONSerialization.data(withJSONObject: ["userIds": ids.prefix(200).map { NSNumber(value: $0) }])) ?? Data("{}".utf8)
                if let pres = try? Net.getJSON(url: "https://presence.roblox.com/v1/presence/users", cookie: cookie, method: "POST", body: String(data: body, encoding: .utf8)) as? JD {
                    for p in (pres["userPresences"] as? [Any]) ?? [] {
                        let o = jdict(p)
                        let t = jlong(o, "userPresenceType")
                        if t == 2 || t == 3 { online.insert(jlong(o, "userId")) }
                    }
                }
            }

            var heads: [Int64: String] = [:]
            if !ids.isEmpty, let thumbs = try? Net.getJSON(url: "https://thumbnails.roblox.com/v1/users/avatar-headshot?userIds=" + ids.prefix(100).map(String.init).joined(separator: ",") + "&size=150x150&format=Png&isCircular=false", cookie: "") as? JD {
                for t in (thumbs["data"] as? [Any]) ?? [] {
                    let o = jdict(t); heads[jlong(o, "targetId")] = jstr(o, "imageUrl")
                }
            }

            var names: [Int64: (String, String)] = [:]
            for f in data {
                let o = jdict(f)
                let id = jlong(o, "id")
                if id > 0 && !jstr(o, "name").isEmpty { names[id] = (jstr(o, "name"), jstr(o, "displayName")) }
            }
            let missing = ids.filter { names[$0] == nil }
            for chunkStart in stride(from: 0, to: missing.count, by: 100) {
                let chunk = Array(missing[chunkStart..<min(chunkStart + 100, missing.count)])
                let bodyObj: JD = ["userIds": chunk.map { NSNumber(value: $0) }, "fields": ["names.displayName", "names.username"]]
                if let body = try? JSONSerialization.data(withJSONObject: bodyObj),
                   let profiles = try? Net.getJSON(url: "https://apis.roblox.com/user-profile-api/v1/user/profiles/get-profiles", cookie: "", method: "POST", body: String(data: body, encoding: .utf8)) as? JD {
                    for p in (profiles["profileDetails"] as? [Any]) ?? [] {
                        let o = jdict(p)
                        let id = jlong(o, "userId")
                        let nm = jdict(o["names"])
                        let uname = jstr(nm, "username")
                        if id > 0 && !uname.isEmpty { names[id] = (uname, jstr(nm, "displayName").isEmpty ? uname : jstr(nm, "displayName")) }
                    }
                }
            }

            var items: [JD] = []
            for f in data {
                let o = jdict(f)
                let id = jlong(o, "id")
                var rawName = jstr(o, "name")
                var rawDisplay = jstr(o, "displayName")
                if let looked = names[id] { rawName = looked.0; rawDisplay = looked.1 }
                items.append(["id": id, "name": rawName, "displayName": rawDisplay.isEmpty ? rawName : rawDisplay,
                              "headshot": heads[id] ?? "", "online": online.contains(id)])
            }
            items.sort {
                let ao = jbool($0, "online"), bo = jbool($1, "online")
                if ao != bo { return ao }
                return jstr($0, "displayName").lowercased() < jstr($1, "displayName").lowercased()
            }
            return ["count": items.count, "online": online.count, "userId": me.id, "items": items, "error": "", "needsLogin": false, "signedIn": true]
        } catch let e as DSFailure {
            return ["count": 0, "online": 0, "userId": 0, "items": [Any](), "error": e.message,
                    "needsLogin": e.message.contains("rejected the login"), "signedIn": true]
        } catch {
            return ["count": 0, "online": 0, "userId": 0, "items": [Any](), "error": error.localizedDescription, "needsLogin": false, "signedIn": true]
        }
    }

    static func groups() throws -> JD {
        let cookie = AccountsService.bestCookie()
        if cookie.isEmpty { throw fail("Sign in to Roblox to see your groups.") }
        let me = try auth(cookie)
        guard let roles = try Net.getJSON(url: "https://groups.roblox.com/v1/users/\(me.id)/groups/roles", cookie: cookie) as? JD else {
            throw fail("Roblox did not return your groups.")
        }
        let data = (roles["data"] as? [Any]) ?? []
        let ids = data.map { jlong(jdict(jdict($0)["group"]), "id") }.filter { $0 > 0 }
        var icons: [Int64: String] = [:]
        if !ids.isEmpty, let thumbs = try? Net.getJSON(url: "https://thumbnails.roblox.com/v1/groups/icons?groupIds=" + ids.prefix(100).map(String.init).joined(separator: ",") + "&size=150x150&format=Png&isCircular=false", cookie: "") as? JD {
            for t in (thumbs["data"] as? [Any]) ?? [] { let o = jdict(t); icons[jlong(o, "targetId")] = jstr(o, "imageUrl") }
        }
        let items: [Any] = data.map { item in
            let o = jdict(item)
            let g = jdict(o["group"])
            let gid = jlong(g, "id")
            let roleName = jstr(jdict(o["role"]), "name")
            return ["id": gid, "name": jstr(g, "name"), "member": true,
                    "role": roleName.isEmpty ? "Member" : roleName,
                    "members": jlong(g, "memberCount"), "emblem": icons[gid] ?? ""] as JD
        }
        return ["count": items.count, "userId": me.id, "items": items, "error": ""]
    }

    static func groupsSearch(_ keywordRaw: String) throws -> JD {
        let keyword = keywordRaw.trimmingCharacters(in: .whitespaces)
        if keyword.count < 2 { throw fail("Type at least 2 characters to search groups.") }
        let cookie = AccountsService.bestCookie()
        var mine: Set<Int64> = []
        if !cookie.isEmpty, let me = try? auth(cookie),
           let roles = try? Net.getJSON(url: "https://groups.roblox.com/v1/users/\(me.id)/groups/roles", cookie: cookie) as? JD {
            for r in (roles["data"] as? [Any]) ?? [] {
                let gid = jlong(jdict(jdict(r)["group"]), "id")
                if gid > 0 { mine.insert(gid) }
            }
        }
        let enc = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        guard let node = try Net.getJSON(url: "https://groups.roblox.com/v1/groups/search?keyword=\(enc)&resultsPerPage=12", cookie: cookie) as? JD else {
            return ["count": 0, "items": [Any](), "error": ""]
        }
        var icons: [Int64: String] = [:]
        let data = (node["data"] as? [Any]) ?? []
        let ids = data.map { jlong(jdict($0), "id") }.filter { $0 > 0 }
        if !ids.isEmpty, let thumbs = try? Net.getJSON(url: "https://thumbnails.roblox.com/v1/groups/icons?groupIds=" + ids.prefix(100).map(String.init).joined(separator: ",") + "&size=150x150&format=Png&isCircular=false", cookie: "") as? JD {
            for t in (thumbs["data"] as? [Any]) ?? [] { let o = jdict(t); icons[jlong(o, "targetId")] = jstr(o, "imageUrl") }
        }
        let items: [Any] = data.compactMap { item -> JD? in
            let o = jdict(item)
            let id = jlong(o, "id")
            if id <= 0 { return nil }
            let member = mine.contains(id)
            return ["id": id, "name": jstr(o, "name"), "member": member, "role": member ? "Member" : "",
                    "members": jlong(o, "memberCount"), "emblem": icons[id] ?? ""] as JD
        }
        return ["count": items.count, "items": items, "error": ""]
    }

    static func groupJoin(_ groupId: Int64) throws -> JD {
        let cookie = AccountsService.bestCookie()
        if cookie.isEmpty { throw fail("Sign in to Roblox to join groups.") }
        if groupId <= 0 { throw fail("That group id is invalid.") }
        _ = try auth(cookie)
        Log.info("social", "joining group \(groupId)")
        _ = try Net.sendWithCsrf(url: "https://groups.roblox.com/v1/groups/\(groupId)/users", cookie: cookie, method: "POST", body: "{}")
        var payload = try groups()
        payload["message"] = "Joined the group. If it is approval-only, your request was sent instead."
        return payload
    }

    static func groupLeave(_ groupId: Int64) throws -> JD {
        let cookie = AccountsService.bestCookie()
        if cookie.isEmpty { throw fail("Sign in to Roblox to leave groups.") }
        if groupId <= 0 { throw fail("That group id is invalid.") }
        let me = try auth(cookie)
        Log.info("social", "leaving group \(groupId)")
        _ = try Net.sendWithCsrf(url: "https://groups.roblox.com/v1/groups/\(groupId)/users/\(me.id)", cookie: cookie, method: "DELETE", body: nil)
        var payload = try groups()
        payload["message"] = "Left the group."
        return payload
    }

    static func catalogSearch(_ category: Int, _ keyword: String) throws -> JD {
        let cookie = AccountsService.bestCookie()
        let enc = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        guard let node = try Net.getJSON(url: "https://catalog.roblox.com/v2/search/items/details?category=\(category)&keyword=\(enc)&sortOrder=Desc&minPriceCents=0&maxPriceCents=0&limit=28&salesType=all&includeNotForSale=true", cookie: cookie) as? JD else {
            return ["count": 0, "items": [Any](), "error": ""]
        }
        let data = (node["data"] as? [Any]) ?? []
        let ids = data.map { jlong(jdict($0), "id") }.filter { $0 > 0 }
        var thumbs: [Int64: String] = [:]
        if !ids.isEmpty, let t = try? Net.getJSON(url: "https://thumbnails.roblox.com/v1/assets?assetIds=" + ids.prefix(28).map(String.init).joined(separator: ",") + "&returnPolicy=PlaceHolder&size=150x150&format=Png&isCircular=false", cookie: "") as? JD {
            for x in (t["data"] as? [Any]) ?? [] { let o = jdict(x); thumbs[jlong(o, "targetId")] = jstr(o, "imageUrl") }
        }
        let items: [Any] = data.map { item in
            let o = jdict(item)
            let id = jlong(o, "id")
            return ["id": id, "name": jstr(o, "name"), "creator": jstr(o, "creatorName"),
                    "price": jlong(o, "price"), "priceStatus": jstr(o, "priceStatus"),
                    "itemType": jstr(o, "itemType").isEmpty ? jstr(o, "type") : jstr(o, "itemType"),
                    "thumbnail": thumbs[id] ?? ""] as JD
        }
        return ["count": items.count, "items": items, "error": ""]
    }

    static func servers(_ placeId: Int64) throws -> JD {
        if placeId <= 0 { throw fail("Paste a place ID or a roblox.com/games link first.") }
        let cookie = AccountsService.bestCookie()
        Log.info("servers", "place \(placeId) cookie \(cookie.isEmpty ? "MISSING" : "present")")
        var universeId: Int64 = 0
        if let uni = try? Net.getJSON(url: "https://apis.roblox.com/universes/v1/places/\(placeId)/universe", cookie: cookie) as? JD {
            universeId = jlong(uni, "universeId")
        }
        if universeId <= 0, let details = try? Net.getJSON(url: "https://games.roblox.com/v1/games/multiget-place-details?placeIds=\(placeId)", cookie: cookie) as? [Any],
           let first = details.first as? JD {
            universeId = jlong(first, "universeId")
        }
        var node: JD? = nil
        if universeId > 0 {
            node = try? Net.getJSON(url: "https://games.roblox.com/v1/games/\(universeId)/servers/Public?sortOrder=Asc&limit=25", cookie: cookie) as? JD
        }
        if node == nil {
            do { node = try Net.getJSON(url: "https://games.roblox.com/v1/games/\(placeId)/servers/Public?sortOrder=Asc&limit=25", cookie: cookie) as? JD }
            catch let e as DSFailure { throw DSFailure(message: "Roblox returned no servers for that place: " + e.message) }
        }
        guard let node = node else { throw fail("Roblox returned no servers for that place.") }
        var items: [Any] = []
        for s in (node["data"] as? [Any]) ?? [] {
            let o = jdict(s)
            let jobId = jstr(o, "id")
            if jobId.isEmpty { continue }
            items.append(["jobId": jobId, "playing": jlong(o, "playing"), "maxPlayers": jlong(o, "maxPlayers"),
                          "fps": (o["fps"] as? NSNumber)?.doubleValue ?? 0, "ping": jlong(o, "ping")] as JD)
        }
        return ["placeId": placeId, "universeId": universeId, "count": items.count, "items": items, "error": ""]
    }

    static func games() -> JD {
        var found: [Int64] = []
        let dirs = AppPaths.logsCandidates
        let rx = try! NSRegularExpression(pattern: #"(?:placeIds?=|Joining game\s+)(\d{4,})"#, options: [.caseInsensitive])
        outer: for dir in dirs {
            guard let items = try? FileManager.default.contentsOfDirectory(atPath: dir) else { continue }
            let files = items.filter { $0.hasSuffix(".log") }.sorted {
                let da = (try? FileManager.default.attributesOfItem(atPath: dir + "/" + $0)[.modificationDate] as? Date) ?? nil
                let db = (try? FileManager.default.attributesOfItem(atPath: dir + "/" + $1)[.modificationDate] as? Date) ?? nil
                return (da ?? .distantPast) > (db ?? .distantPast)
            }.prefix(25)
            for f in files {
                guard let data = FileManager.default.contents(atPath: dir + "/" + f),
                      let text = String(data: data, encoding: .utf8) else { continue }
                for m in rx.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                    guard let r = Range(m.range(at: 1), in: text), let pid = Int64(text[r]) else { continue }
                    let lineStart = text[..<r.lowerBound].lastIndex(of: "\n").map { text.index(after: $0) } ?? text.startIndex
                    let lineEnd = text.index(r.lowerBound, offsetBy: 400, limitedBy: text.endIndex) ?? text.endIndex
                    let line = String(text[lineStart..<lineEnd])
                    if line.contains("multiget-place-details") && !line.contains("Joining") { continue }
                    if pid > 0 && !found.contains(pid) { found.append(pid) }
                    if found.count >= 12 { break outer }
                }
                if found.count >= 12 { break outer }
            }
            if !found.isEmpty { break }
        }
        let cookie = AccountsService.bestCookie()
        var items: [Any] = []
        for pid in found.prefix(8) {
            guard let details = try? Net.getJSON(url: "https://games.roblox.com/v1/games/multiget-place-details?placeIds=\(pid)", cookie: cookie) as? [Any],
                  let d = details.first as? JD else { continue }
            var icon = ""
            if let t = try? Net.getJSON(url: "https://thumbnails.roblox.com/v1/places/gameicons?placeIds=\(pid)&size=150x150&format=Png&isCircular=false", cookie: "") as? JD,
               let data = t["data"] as? [Any], let first = data.first as? JD {
                icon = jstr(first, "imageUrl")
            }
            items.append(["universeId": jlong(d, "universeId"), "placeId": pid,
                          "name": jstr(d, "name").isEmpty ? "Place \(pid)" : jstr(d, "name"),
                          "creator": jstr(jdict(d["creator"]), "name"), "playing": 0, "icon": icon] as JD)
        }
        return ["count": items.count, "error": "", "items": items]
    }

    static func login() throws -> JD {
        guard let req = loginRequested else { throw fail("Sign-in window is not available.") }
        req()
        return ["started": true]
    }
}
