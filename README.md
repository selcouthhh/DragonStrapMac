# Dragon Strap for macOS

A separate, brand-new Mac build of Dragon Strap. The Windows app in
`../Fallenstrap` and its UI (`ui/`) are **not modified** by this folder; the
Mac `ui/` here is a byte-for-byte copy (verified by SHA-256) and is loaded
unchanged. Only the native shell and backend are new, written in Swift
(AppKit + WKWebView), speaking the exact same JSON IPC the existing
`app.js` already sends (`window.chrome.webview.postMessage` ->
`{id, type, payload}`, replies `{ok, data, id}`).

## Build and run (on a Mac)

Requires macOS 13+ and the Xcode Command Line Tools:

```sh
xcode-select --install
cd DragonStrapMac
./build.sh            # swift build -c release, assembles build/DragonStrap.app, ad-hoc codesigns
open build/DragonStrap.app
```

Dev run without the bundle: `swift run` from this folder (the UI is found at
`./ui`). `DRAGONSTRAP_UI=/path/to/ui swift run` overrides the UI location.

This code was written on a Windows machine with no Swift toolchain, so it
has **not been compiled yet**. First `./build.sh` on a Mac is the compile
check; expect at most small fixups, and treat the checklist below as the
test plan.

## Where things live on macOS

Dragon Strap's own data: `~/Library/Application Support/DragonStrap/`
(`config.json` — same keys as Windows, `Accounts.json`, `setups.json`,
`ClientSettings/ClientAppSettings.json`, `Mods/`, `Backup/`, `Logs/`,
`Cache/`).

Roblox's own files (as used by this build):

| What | Path |
| --- | --- |
| Player bundle | `/Applications/Roblox.app` or `~/Applications/Roblox.app` |
| Player executable | `Roblox.app/Contents/MacOS/RobloxPlayer` |
| Mods overlay target | `Roblox.app/Contents/Resources/` (same `content/...` relative paths as Windows) |
| FastFlags (written to both) | `Roblox.app/Contents/MacOS/ClientSettings/ClientAppSettings.json` and `~/Library/Preferences/com.roblox.Roblox/ClientAppSettings.json` |
| Session cookie jar | `~/Library/HTTPStorages/com.roblox.RobloxPlayer.binarycookies` |
| Client logs | `~/Library/Logs/Roblox/` |
| Global settings | `~/Library/Roblox/GlobalBasicSettings_13.xml` |
| Studio | `/Applications/RobloxStudio*.app` / `~/Applications/RobloxStudio*.app` |

Roblox on Mac ships one `Roblox.app` that the bootstrapper replaces in
place, so "versions" here are the discovered `.app` bundles (label from
`CFBundleShortVersionString`), and the Windows per-version folders do not
apply. Installing a version downloads
`https://setup.rbxcdn.com/mac[/arm64]/<guid>-RobloxPlayer.zip`, swaps the
bundle, then reapplies your flags and mods (the same reapply-after-update
the Windows build does).

Protocol links: the bundle declares the `roblox-player` URL scheme, and the
"Handle Play links" setting re-registers Dragon Strap as the default
handler via LaunchServices. Browser Play clicks then resolve to a
`roblox://` join URI, apply cookie/mods/flags, and open Roblox with the link.

Saved accounts: a saved login is either the client jar's exact bytes or a
cookie string captured by the sign-in window / pasted cookie. Both are
AES-GCM encrypted at rest with a key held in the login Keychain. Switching
writes the jar while Roblox is closed, like the Windows build.

Multi-instance: each instance is a full copy of `Roblox.app` under
`Instances/<name>/Applications`, launched with its own `HOME` so cookies,
logs and settings stay separate, with the assigned account's jar written in
before launch (plus the main-jar swap the Windows build uses for staggered
launches).

Licensing: same signed-key scheme as Windows (ECDSA v2/v4 license, v3/v5
premium, legacy RSA v1, signed revocation manifest). Keys are universal by
default (your KeyGen's default), so Windows-minted keys activate on Mac;
legacy machine-bound keys check against this Mac's `IOPlatformUUID` hash
instead of the Windows MachineGuid, so a key bound to a Windows PC is
correctly rejected.

Key rotation note (Dec 2026 audit): the EC private key in
`~/.ssh/dragonstrap-ec-private.pkcs8` on the owner PC no longer matches the
public key originally embedded in the apps, so freshly minted keys failed
verification in *both* apps. The Mac verifier now trusts **both** SPKIs
(original + current minting key), so existing keys keep working and new
keys verify. The Windows app needs the same second-SPKI addition.

KeyGen for Mac (`KeyGenMac/`, shipped in each release as
`DragonStrapMacKeyGen.zip`): CLI twin of the Windows KeyGen — same v4/v5
payloads, generation/revocation state in `~/.ssh/dragonstrap-keygen-state.json`,
same private key file. Copy `dragonstrap-ec-private.pkcs8` (and the state
file, to keep generations in sync) into `~/.ssh/` on the Mac, then:
`DragonStrapMacKeyGen 0` (permanent license), `DragonStrapMacKeyGen premium 0`,
`machineid`, `verify`, `restrict-all` / `activate-all` / `restrict <key>`,
`newkey`.

## Parity with the Windows build

Ported as-is (same IPC types and payload shapes, so the unchanged UI works):

- Mods tab (emoji/sound/cursor file mods with backup+restore overlay),
  FastFlag editor (save/import/export/history/catalog refresh),
  Optimize tweaks and setups (built-ins + custom), global settings editor.
- Launch / join / rejoin / Studio, join-URI resolution incl. private-server
  share links, pre/post launch shell hooks (`/bin/zsh -c`).
- Accounts: save current, switch, add/import cookies, profile, extras,
  sign out, sign-in window (WKWebView -> jar -> saved account).
- Social: friends with presence, groups + search/join/leave, games from
  logs, servers list, catalog search, server links.
- Versions: list/select, latest check, background install from Roblox's
  CDN with progress events, clean-old (Dragon Strap-managed copies only).
- Settings: all keys stored the same; close-to-tray via a menu-bar status
  item; join/friend notifications (log watch + presence poll, toast panel);
  anti-AFK via `CGEvent.postToPid`; Discord Rich Presence over the IPC
  unix socket; self-update check + install from a zip containing the app
  (set `urlMac` in the update manifest).
- Multi-instance: create/delete/launch/close/shutdown/set-account/
  launch-many/launch-accounts/settings.

Adapted or best-effort on macOS:

- `flags/applyMemory` / `readLive`: live memory flag writing is not
  supported yet on macOS; your flags are written into the client before
  every launch instead (the UI gets a clear "not supported" event).
- Cursor lock/center: no Windows-style cursor clip helper on macOS; the
  cursor skin itself still applies.
- `cpuLimit`: stored, not applied (no affinity equivalent used).
- `cursor/pullDesktop`: no equivalent system cursor file on macOS (throws
  a clear message; pick a PNG instead).
- Instances auto-relaunch: the flag is stored; there is no background
  watcher in this build yet.
- Custom background image: WKWebView has no WebView2-style virtual host,
  so the host rewrites `assets.dragonstrap.local` URLs to the local cache
  file in a small injected observer (UI files untouched).

## Verify-on-Mac checklist

1. `./build.sh` compiles and `open build/DragonStrap.app` shows the UI.
2. Launch with Roblox installed: lands in `Roblox.app/Contents/Resources`,
   flags appear in both ClientSettings locations, game opens.
3. Toggle a sound/emoji mod, relaunch, confirm the change and that turning
   it off restores Roblox's original file.
4. Sign in via the account chip, save the account, switch accounts with
   Roblox closed, confirm the client starts on the other account.
5. Paste each join-link form (bare ID, roblox.com/games, share code) and a
   browser Play click with Dragon Strap as the handler.
6. Create an instance, assign an account, launch two instances side by side.
7. Activate a Mac-minted license/premium key; confirm a Windows-machine-bound
   key is rejected with the different-machine message.
