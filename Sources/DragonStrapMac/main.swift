import Foundation
import AppKit
import WebKit
import CoreServices

// MARK: - UI location (ui/ sits next to the binary in dev, in Resources in the .app)

enum UiLocator {
    static func dir() -> String {
        var candidates: [String] = []
        if let env = ProcessInfo.processInfo.environment["DRAGONSTRAP_UI"], !env.isEmpty { candidates.append(env) }
        if let res = Bundle.main.resourceURL { candidates.append(res.path + "/ui") }
        let exeDir = Bundle.main.executableURL?.deletingLastPathComponent().path ?? ""
        if !exeDir.isEmpty {
            candidates.append(exeDir + "/../Resources/ui")
            candidates.append(exeDir + "/ui")
        }
        let cwd = FileManager.default.currentDirectoryPath
        candidates.append(cwd + "/ui")
        candidates.append(cwd + "/DragonStrapMac/ui")
        for c in candidates where FileManager.default.fileExists(atPath: c + "/index.html") {
            return (c as NSString).standardizingPath
        }
        let fallback = candidates.first ?? "ui"
        return (fallback as NSString).standardizingPath
    }
}

// MARK: - app lifecycle

final class AppDelegate: NSObject, NSApplicationDelegate {
    var controller: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppPaths.ensure()
        ModsService.ensureModDirs()
        let cfg = AppConfig.load()
        if cfg.claimProtocol { ProtocolClaim.set(true) }
        controller = MainWindowController()
        controller?.showWindow()
        AntiAfk.start()
        ActivityWatcher.start()
        DiscordRpc.start()
        UpdateService.start()
        LicenseService.onActivated = { [weak self] in
            DispatchQueue.main.async { self?.controller?.navigate("index.html") }
        }
        UpdateService.onInstallReady = { bundle, _ in
            UpdateService.swapIn(bundle)
        }
        DispatchQueue.global(qos: .background).async {
            LicenseService.ensureRevocationLoaded(force: true)
        }
        startVersionAutoCheck()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        !AppConfig.load().closeToTray
    }

    func application(_ app: NSApplication, open urls: [URL]) {
        for url in urls {
            handleRobloxURL(url.absoluteString)
        }
    }

    func handleRobloxURL(_ raw: String) {
        Log.info("protocol", "handler uri: " + raw)
        let cfg = AppConfig.load()
        guard let resolved = try? Launcher.resolveJoin(raw) else {
            Log.warn("protocol", "could not resolve join uri: " + raw)
            return
        }
        cfg.lastJoinUri = resolved.uri
        cfg.save()
        DispatchQueue.global(qos: .background).async {
            do {
                _ = try Launcher.launchUri(cfg, resolved.uri, placeId: resolved.placeId)
            } catch let e as DSFailure {
                Log.warn("protocol", e.message)
            } catch {
                Log.warn("protocol", error.localizedDescription)
            }
        }
        controller?.showWindow()
    }

    private func startVersionAutoCheck() {
        DispatchQueue.global(qos: .background).async {
            Thread.sleep(forTimeInterval: 20)
            while true {
                do {
                    if AppConfig.load().autoInstallVersions {
                        let latest = try VersionsInstaller.fetchLatest()
                        if VersionsInstaller.installedHash() != latest.guid {
                            let folders = RobloxEnv.scanAll().map { $0.folder }
                            if !folders.contains(latest.guid) {
                                Log.info("versions", "new Roblox version available: \(latest.guid) (client \(latest.version))")
                                Events.push("versions/newAvailable", true, "New Roblox version available (\(latest.guid)). Installing it now in the background.")
                                VersionsInstaller.startInstall(latest.guid)
                            }
                        }
                    }
                } catch { }
                Thread.sleep(forTimeInterval: 6 * 3600)
            }
        }
    }
}

// MARK: - main window + webview bridge

final class MainWindowController: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate, NSWindowDelegate {
    var window: NSWindow!
    var webView: WKWebView!
    private var loginWindow: LoginWindow?
    private var statusItem: NSStatusItem?
    private var forceExit = false
    private var dragMonitor: Any?
    private var ready = false

    override init() {
        super.init()
        let rect = NSRect(x: 0, y: 0, width: 1280, height: 800)
        let win = NSWindow(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                           backing: .buffered, defer: false)
        win.title = "Dragon Strap"
        win.minSize = NSSize(width: 980, height: 640)
        win.titlebarAppearsTransparent = true
        win.titleVisibility = .hidden
        win.isMovableByWindowBackground = true
        win.backgroundColor = NSColor(calibratedRed: 10.0/255, green: 10.0/255, blue: 12.0/255, alpha: 1)
        win.center()
        win.delegate = self
        window = win

        let config = WKWebViewConfiguration()
        let shim = """
        if (!window.chrome) window.chrome = {};
        window.chrome.webview = {
          _ls: [],
          postMessage: function(m) { try { window.webkit.messageHandlers.bridge.postMessage(m); } catch (e) {} },
          addEventListener: function(t, f) { if (t === 'message') this._ls.push(f); },
          removeEventListener: function(t, f) { this._ls = this._ls.filter(function(x) { return x !== f; }); }
        };
        window.__dsReceive = function(obj) { window.chrome.webview._ls.slice().forEach(function(f) { try { f({data: obj}); } catch (e) {} }); };
        (function() {
          var cache = "file://__CACHE__/";
          function fix() {
            var els = document.querySelectorAll('*');
            for (var i = 0; i < els.length; i++) {
              var st = els[i].style;
              if (st && st.backgroundImage && st.backgroundImage.indexOf('assets.dragonstrap.local') >= 0) {
                var m = st.backgroundImage.match(/assets\\.dragonstrap\\.local\\/([^"?')]+)/);
                if (m) st.backgroundImage = 'url("' + cache + m[1] + '")';
              }
            }
          }
          try {
            var obs = new MutationObserver(function() { fix(); });
            var begin = function() { try { obs.observe(document.documentElement, {subtree: true, attributes: true, attributeFilter: ['style']}); } catch (e) {} fix(); };
            if (document.documentElement) begin(); else document.addEventListener('DOMContentLoaded', begin);
          } catch (e) {}
        })();
        """
        let script = WKUserScript(source: shim.replacingOccurrences(of: "__CACHE__", with: AppPaths.cacheDir),
                                  injectionTime: .atDocumentStart, forMainFrameOnly: false)
        config.userContentController.addUserScript(script)
        config.userContentController.add(self, name: "bridge")

        let wv = WKWebView(frame: win.contentView!.bounds, configuration: config)
        wv.autoresizingMask = [.width, .height]
        wv.navigationDelegate = self
        wv.uiDelegate = self
        webView = wv
        win.contentView?.addSubview(wv)

        Events.handler = { [weak self] dict in
            self?.sendToPage(dict)
        }
        SocialService.loginRequested = { [weak self] in
            DispatchQueue.main.async { self?.openLoginWindow() }
        }
        navigate(LicenseService.isLicensed() ? "index.html" : "lock.html")
    }

    func showWindow() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private var currentPage = ""
    private var loadRetries = 0

    func navigate(_ page: String) {
        currentPage = page
        loadRetries = 0
        loadCurrentPage()
    }

    private func loadCurrentPage() {
        let rawPath = UiLocator.dir() + "/" + currentPage
        let path = (rawPath as NSString).standardizingPath
        let exists = FileManager.default.fileExists(atPath: path)
        Log.info("app", "loading \(path) exists=\(exists) licensed=\(LicenseService.isLicensed())")
        let url = URL(fileURLWithPath: path)
        // The read-access grant must cover /Applications (bundle) AND
        // ~/Library/... (bg-image cache): granting only the home directory
        // makes WKWebView silently refuse to load a bundle in /Applications
        // (blank white window). Root grant covers every install location.
        webView.loadFileURL(url, allowingReadAccessTo: URL(fileURLWithPath: "/"))
        ready = true
    }

    private func sendToPage(_ dict: JD) {
        guard ready else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            let json = String(data: jdata(dict, pretty: false), encoding: .utf8) ?? "{}"
            self.webView.evaluateJavaScript("__dsReceive(\(json))", completionHandler: nil)
        }
    }

    // MARK: bridge

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let raw = message.body as? String, let parsed = jparse(Data(raw.utf8)) as? JD else { return }
        let id = parsed["id"]
        let type = jstr(parsed, "type")
        let payload = jdict(parsed["payload"])

        if ["app/drag", "app/maximize", "app/minimize", "app/close", "app/openUrl", "app/resize"].contains(type) {
            handleWindowCommand(type, payload)
            var reply: JD = ["ok": true]
            if let id = id { reply["id"] = id }
            sendToPage(reply)
            return
        }

        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            var reply: JD
            do {
                let data = try Backend.handle(type, payload)
                reply = ["ok": true, "data": data]
            } catch let e as DSFailure {
                Log.warn("ipc", "\(type) failed: \(e.message)")
                reply = ["ok": false, "error": e.message]
            } catch {
                Log.warn("ipc", "\(type) failed: \(error.localizedDescription)")
                reply = ["ok": false, "error": error.localizedDescription]
            }
            if let id = id { reply["id"] = id }
            self?.sendToPage(reply)
        }
    }

    private func handleWindowCommand(_ type: String, _ payload: JD) {
        DispatchQueue.main.async { [weak self] in
            guard let self = self, let win = self.window else { return }
            switch type {
            case "app/drag":
                self.beginManualDrag()
            case "app/maximize":
                win.toggleFullScreen(nil)
                let isFull = win.styleMask.contains(.fullScreen)
                // zoom state follows shortly after the toggle begins
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                    let nowFull = self?.window.styleMask.contains(.fullScreen) ?? false
                    self?.sendToPage(["type": "window/maximized", "ok": nowFull, "message": nowFull ? "1" : "0"])
                }
                _ = isFull
            case "app/minimize":
                win.miniaturize(nil)
            case "app/close":
                if AppConfig.load().closeToTray && !self.forceExit {
                    self.hideToTray()
                } else {
                    win.close()
                }
            case "app/openUrl":
                self.openExternal(jstr(payload, "url"))
            case "app/resize":
                break // native window resizing via the edges is provided by AppKit
            default:
                break
            }
        }
    }

    private func beginManualDrag() {
        guard let win = window else { return }
        if dragMonitor != nil { return }
        let startMouse = NSEvent.mouseLocation
        let startOrigin = win.frame.origin
        dragMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDragged, .leftMouseUp]) { [weak self] event in
            guard let self = self else { return event }
            if event.type == .leftMouseUp {
                if let m = self.dragMonitor { NSEvent.removeMonitor(m) }
                self.dragMonitor = nil
                return event
            }
            let now = NSEvent.mouseLocation
            win.setFrameOrigin(NSPoint(x: startOrigin.x + (now.x - startMouse.x), y: startOrigin.y + (now.y - startMouse.y)))
            return event
        }
    }

    private func openExternal(_ urlString: String) {
        guard let url = URL(string: urlString), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: navigation policy

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        if url.isFileURL {
            decisionHandler(.allow)
            return
        }
        // External destinations (and target=_blank handled below) leave the app.
        if let s = url.scheme?.lowercased(), s == "http" || s == "https" {
            if navigationAction.targetFrame == nil {
                openExternal(url.absoluteString)
            }
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let u = navigationAction.request.url {
            openExternal(u.absoluteString)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Log.info("app", "nav completed title=\(webView.title ?? "") url=\(webView.url?.path ?? "")")
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        Log.warn("app", "nav provisional failed: \(error.localizedDescription)")
        retryLoadOnce()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Log.warn("app", "nav failed: \(error.localizedDescription)")
        retryLoadOnce()
    }

    private func retryLoadOnce() {
        if loadRetries >= 2 { return }
        loadRetries += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            self?.loadCurrentPage()
        }
    }

    // MARK: tray (close-to-tray uses a status item, the macOS tray equivalent)

    private func hideToTray() {
        window.orderOut(nil)
        ensureStatusItem()
        Log.info("app", "hidden to tray")
    }

    private func ensureStatusItem() {
        if statusItem != nil { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            // Prefer the app icon; fall back to a simple glyph-free symbol.
            if let img = NSImage(named: "AppIcon") {
                img.size = NSSize(width: 18, height: 18)
                button.image = img
            } else {
                button.title = "DS"
            }
            button.toolTip = "Dragon Strap"
        }
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "Open Dragon Strap", action: #selector(statusOpen), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Launch Roblox Player", action: #selector(statusLaunch), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit Dragon Strap", action: #selector(statusQuit), keyEquivalent: ""))
        item.menu = menu
        statusItem = item
    }

    @objc private func statusOpen() {
        showWindow()
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }
    @objc private func statusLaunch() {
        DispatchQueue.global(qos: .userInitiated).async {
            do { _ = try Launcher.launch(AppConfig.load()) }
            catch let e as DSFailure { Log.warn("tray", "launch failed: " + e.message) }
            catch { Log.warn("tray", "launch failed: \(error.localizedDescription)") }
        }
    }
    @objc private func statusQuit() {
        forceExit = true
        NSApp.terminate(nil)
    }

    // MARK: window delegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if AppConfig.load().closeToTray && !forceExit {
            hideToTray()
            return false
        }
        return true
    }

    // MARK: login window

    private func openLoginWindow() {
        if loginWindow != nil {
            loginWindow?.showWindow(nil)
            return
        }
        let lw = LoginWindow(onCookie: { [weak self] security in
            SocialService.resetCache()
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    do {
                        _ = try AccountsService.saveCurrent()
                    } catch {
                        // Jar write/parse hiccup: fall back to saving the captured cookie itself.
                        let netscape = "#HttpOnly_.roblox.com\tTRUE\t/\tTRUE\t0\t.ROBLOSECURITY\t" + security
                        _ = try AccountsService.saveNetscape(netscape, makeActive: true)
                    }
                    _ = try SocialService.auth(security)
                    Events.push("social/login", true, "Signed in to Roblox")
                } catch {
                    Events.push("social/login", true, "Signed in to Roblox")
                    Log.warn("social", "login probe failed: \(error.localizedDescription)")
                }
            }
            self?.loginWindow = nil
        }, onClosed: { [weak self] in
            Events.push("social/login", false, "Sign-in window closed")
            self?.loginWindow = nil
        })
        loginWindow = lw
        lw.showWindow(nil)
        lw.window?.makeKeyAndOrderFront(nil)
    }
}

// MARK: - menu bar (standard items; also gives the webview working Edit shortcuts)

func buildMainMenu() {
    let mainMenu = NSMenu()
    let appMenu = NSMenuItem()
    let appSub = NSMenu(title: "Dragon Strap")
    appSub.addItem(NSMenuItem(title: "About Dragon Strap", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: ""))
    appSub.addItem(NSMenuItem.separator())
    appSub.addItem(NSMenuItem(title: "Quit Dragon Strap", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    appMenu.submenu = appSub
    mainMenu.addItem(appMenu)

    let editMenu = NSMenuItem()
    let editSub = NSMenu(title: "Edit")
    editSub.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
    editSub.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
    editSub.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
    editSub.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
    editMenu.submenu = editSub
    mainMenu.addItem(editMenu)

    let windowMenu = NSMenuItem()
    let windowSub = NSMenu(title: "Window")
    windowSub.addItem(NSMenuItem(title: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m"))
    windowSub.addItem(NSMenuItem(title: "Zoom", action: #selector(NSWindow.performZoom(_:)), keyEquivalent: ""))
    windowMenu.submenu = windowSub
    mainMenu.addItem(windowMenu)

    NSApp.mainMenu = mainMenu
}

// MARK: - entry point

if CommandLine.arguments.contains("--selftest") {
    let code = SelfTest.run()
    exit(code)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
buildMainMenu()
app.run()
