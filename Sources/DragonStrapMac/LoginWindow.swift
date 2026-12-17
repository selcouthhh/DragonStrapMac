import Foundation
import AppKit
import WebKit

/// Separate WKWebView window used to sign in to roblox.com and hand the
/// cookie to the Roblox client storage. Uses a non-persistent store so no
/// session lingers after the window closes.
final class LoginWindow: NSWindowController, WKNavigationDelegate {
    private var webView: WKWebView!
    private let onCookie: (String) -> Void
    private let onClosed: () -> Void
    private var done = false
    private var polling = false
    private var timer: Timer?

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    init(onCookie: @escaping (String) -> Void, onClosed: @escaping () -> Void) {
        self.onCookie = onCookie
        self.onClosed = onClosed
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 760),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.title = "Sign in to Roblox"
        window.center()
        super.init(window: window)

        let config = WKWebViewConfiguration()
        config.websiteDataStore = WKWebsiteDataStore.nonPersistent()
        webView = WKWebView(frame: window.contentView!.bounds, configuration: config)
        webView.autoresizingMask = [.width, .height]
        webView.navigationDelegate = self
        window.contentView?.addSubview(webView)
        webView.load(URLRequest(url: URL(string: "https://www.roblox.com/login")!))

        timer = Timer.scheduledTimer(withTimeInterval: 0.9, repeats: true) { [weak self] _ in
            self?.poll()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(windowClosed), name: NSWindow.willCloseNotification, object: window)
    }

    @objc private func windowClosed() {
        timer?.invalidate()
        if !done { onClosed() }
    }

    private func poll() {
        if polling || done { return }
        polling = true
        webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
            guard let self = self else { return }
            self.polling = false
            var security = ""
            var lines: [(String, String, Bool, Bool, String, String)] = []
            for c in cookies {
                if c.name == ".ROBLOSECURITY" && !c.value.isEmpty && c.value.count > 20 { security = c.value }
                lines.append((c.name, c.value, c.isHTTPOnly, c.isSecure, c.domain, c.path))
            }
            if security.isEmpty { return }
            let netscape = netscapeFromCookies(lines)
            _ = netscape
            // Hand the full captured cookie set to the client jar, then save the account.
            let jarCookies = lines.filter { $0.4.contains("roblox.com") }.map { t in
                BCookie(domain: t.4, name: t.0, path: t.5, value: t.1, flags: UInt32((t.2 ? 4 : 0) | (t.3 ? 1 : 0)),
                        expiry: BinaryCookies.cocoaNow() + 365.0 * 24 * 3600, creation: BinaryCookies.cocoaNow())
            }
            try? CookieJar.writeCookies(to: AppPaths.robloxCookies, jarCookies)
            self.done = true
            self.timer?.invalidate()
            Log.info("login", "cookie captured; closing sign-in window")
            self.onCookie(security)
            self.close()
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(.allow)
    }
}
