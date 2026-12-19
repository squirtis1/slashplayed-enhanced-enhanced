// The app's Settings: a sheet with Done over the start screen (spstart.m opens it from its gear), stock dark
// inset-grouped, in SwiftUI. The launcher has no SwiftUI App: UIKit runs as a coroutine the launcher pumps
// by hand (spuikit.m), so the sheet is a UIHostingController the start screen presents, behind a C entry
// point (sp_settings_sheet, spswift.h). Its logic stays in Objective-C, called through spswift.h: the
// sign-in's keychain (splogin.m), and each game's build and reset (launcher.m). The sheet reads them again after every change (`Settings.reload`): no state of its own but
// whether the email shows and where it's navigated to.
//
// Battle.net: whether a sign-in is saved, Show Email, Forget My Sign-In, or Sign In…. Signing: until when the
// app opens (sp_profile_expiry), Forget Apple Token, when the app has the token it renews that with, and Sign
// In to Apple…, the launcher's own sign-in for one (spapple.m), when it has none or Apple stopped taking it. The email is the one
// value shown, only on a tap (no Face ID, Optic ID, or passcode: it's the person's own device), and only
// until the app goes to the background, the sheet closes, or a game starts (sp_settings_hide_email). The
// forgets act at the tap, after an alert whose default is Cancel. Display lists resolutions; WoW owns the
// selection. Games has a page per game (the start screen's, in its order): the build it starts with and where
// its client came from (spsource-<flavor>: from the Mac, or updated or installed on this device), its region (a
// picker for every game, sp_game_set_region: Follow Mac or Automatic, its region without a pick, first, then
// the regions), its WoW Account (splogin.m's, for a Battle.net login with several), Addons (the original's
// catalog manager, spaddonsscreen.swift's pages, for an installed game), Default Addons (this repo's pinned
// list and links, spdefaultaddons.m), Open in Files, and Reset Game Settings (after its alert). Account has
// Battle.net and Signing (until when the app opens, and the Apple token it renews that with). About: the app's version and
// Acknowledgements, the licenses of what the app ships.
import SwiftUI
import UIKit

private func say(_ s: String) { sp_launch_say("start: " + s) }

// Legacy scale preference, retained for existing defaults and developer drills. Normal selection is in WoW.
private let scaleKey = "sp_scale"
// 0 (Automatic: removes the key), 1, or 2. It applies from the next game started, from here or the home
// screen: the shim reads it after $SP_SCALE (run.sh's dev override), and through it the launcher's 50%
// render-scale seed on an iPhone.
private func setScale(_ scale: Int) {
    if scale == 1 || scale == 2 { UserDefaults.standard.set(scale, forKey: scaleKey) }
    else { UserDefaults.standard.removeObject(forKey: scaleKey) }
    say("display scale: " + (scale == 1 || scale == 2 ? "\(scale)x" : "Automatic"))
}

// Touch > Click With's key, read by the AppKit shim (spevent.m's sp_chord_resolve, which has the same
// literal): whether a two- or three-finger press clicks where the rightmost finger is, not the leftmost.
private let chordRightFingerKey = "sp_chord_right_finger"
// spevent.m's thumb overlay defaults on in this build. Its normalized position is kept on this device.
private let thumbEnabledKey = "sp_thumb_enabled"
private let thumbPositionKey = "sp_thumb_position"
// R has no size of its own any more: it shares the buttons' one size, keyboardSizeKey (spthumb.m reads it).
// spjoystick.m exposes only a virtual controller's left stick, with its own saved geometry.
private let joystickEnabledKey = "sp_joystick_enabled"
private let joystickPositionKey = "sp_joystick_position"
private let joystickSizeKey = "sp_joystick_size"
private let joystickDefaultSize = 108.0  // the slider's 69%
private let joystickPercentBase = 156.0
private let joystickSizeRange = 100.0...260.0
// Optional keyboard overlays use the same literals and size limits as spkeys.m. Tap keys (Menu, Layout, Chat) start
// shown when their key was never written; the held keys start hidden.
private let keyboardButtons = [(name: "ctrl", label: "Ctrl"), (name: "shift", label: "Shift"),
                               (name: "alt", label: "Alt"), (name: "tab", label: "Tab"),
                               (name: "space", label: "Space"),
                               (name: "menu", label: "ESC"), (name: "layout", label: "Layout"),
                               (name: "chat", label: "Chat"), (name: "wheel", label: "Scroll Wheel")]
private let keyboardTapKeys: Set<String> = ["menu", "layout", "chat"]
private let keyboardSizeKey = "sp_keyboard_size"
private let keyboardDefaultSize = 44.0  // the slider's 58%
private let keyboardPercentBase = 76.0
private let keyboardSizeRange = 22.0...152.0  // 29% to 200%: down to half the default
// The Scroll Wheel's own width, in the keys' range (spwheel.m): unset, it follows keyboardSizeKey (shown as Match);
// Match Button Size removes it again.
private let wheelSizeKey = "sp_wheel_size"
// spevent.m multiplies a finger's mouselook drag by this; 2 (double the original speed) when unset.
// The chat bar's own quick picks (spchat.m reads them when it's built): a /command runs on a tap, a phrase joins the
// line. WoW's chat line holds 255 characters.
private let chatCustomKey = "sp_chat_custom"
private let chatCustomMax = 50, chatEntryMax = 255
private let lookSpeedKey = "sp_look_speed"
private let lookSpeedDefault = 2.0
private let lookSpeedRange = 0.5...8.0
// spstats.m's two-line performance overlay at the top of the game; on when unset.
private let perfOverlayKey = "sp_perf_overlay"
// High Frame Rate: the screen's own rate (120 on ProMotion) instead of 60 (spframerate.h). Unset, on for an iPad
// (always uncapped) and off for an iPhone; the shims read it when the game loads.
private let highFrameRateKey = "sp_high_frame_rate"
// Lock Controls: the joystick and every button work but don't move (spthumb.m reads it at each touch).
private let controlsLockedKey = "sp_controls_locked"
// Opacity for every on-screen control (spthumb.m's sp_controls_opacity): below 100% fades them, above makes
// their resting fill and outline stronger, up to twice; 100% when unset, the look they've always had.
private let controlsOpacityKey = "sp_controls_opacity"
private let controlsOpacityRange = 0.2...2.0

private func setChordRightFinger(_ right: Bool) {
    if right { UserDefaults.standard.set(true, forKey: chordRightFingerKey) }
    else { UserDefaults.standard.removeObject(forKey: chordRightFingerKey) }
    say("touch: click with " + (right ? "right" : "left") + " finger")
}

// The license files in the app's licenses/ (apps/client/build.sh, the companion's ClientAssembly), by name,
// in this order; one this doesn't know comes last, under its file name.
struct License: Hashable {
    let path: String, name: String
    static func all() -> [License] {
        let dir = (Bundle.main.bundlePath as NSString).appendingPathComponent("licenses")
        let known = [("idevice.txt", "idevice"), ("rust-std.html", "Rust Standard Library"),
                     ("spapple.txt", "isideload"), ("goodmountain.txt", "Goodmountain")]
        var files = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).sorted()
        var list: [License] = []
        for (file, name) in known where files.contains(file) {
            list.append(License(path: (dir as NSString).appendingPathComponent(file), name: name))
            files.removeAll { $0 == file }
        }
        list += files.map { License(path: (dir as NSString).appendingPathComponent($0), name: ($0 as NSString).deletingPathExtension) }
        return list
    }
}

enum SettingsCategory: String, CaseIterable, Identifiable {
    case controls, display, games, account, about
    var id: Self { self }
    var title: String { rawValue.capitalized }
    var icon: String {
        switch self {
        case .controls: "gamecontroller"
        case .display: "display"
        case .games: "square.grid.2x2"
        case .account: "person.crop.circle"
        case .about: "info.circle"
        }
    }
    static var available: [Self] {
        #if os(visionOS)
        [.display, .games, .account, .about]
        #else
        allCases
        #endif
    }
}

// A game's Addons page and its catalog (spaddonsscreen.swift) are pages by flavor, as is its Default Addons
// page (this repo's pinned list and links, DefaultAddonsView).
enum Page: Hashable {
    case joystick, buttons, chat, game(String), addons(String), browse(String), defaultAddons(String), acknowledgements,
         license(License)
}

// The confirmations, each with Cancel as its default.
enum Confirmation: Identifiable {
    case forgetSignIn, forgetAppleToken, reset(String)
    var id: String {
        switch self {
        case .forgetSignIn: "forget-signin"
        case .forgetAppleToken: "forget-apple-token"
        case .reset(let flavor): "reset-" + flavor
        }
    }
}

// What's true now, read once per reload (the build reads files, and SwiftUI may ask for the body often).
struct Snapshot {
    // `installed`: the device has it (sp_game_has_image: its client, or game data whose client its next start
    // gets, `version` nil); `source`: where its client came from (sp_game_build).
    // `region`: its code and where it came from (sp_game_region_now's Source: picked, mac, or device);
    // `fallback`: its region without a pick, and `mac` whether that's the Mac's.
    struct Game {
        let flavor: String, name: String, version: String?, source: String?, installed: Bool
        let region: String, regionSource: String, fallback: String, mac: Bool
        let account: String?  // its WoW account (sp_game_account), nil for none: the game asks
        var picked: Bool { regionSource == "picked" }
    }
    var saved = false
    var appleToken = false  // spapple.m's: the token the app renews its own profiles with
    var needsSignIn = false  // spapple.m's: the last renewal had no token it could use
    var signedUntil: Date?  // when the app stops opening, unless it's renewed (sp_profile_expiry)
    var scale = 0
    var chordRightFinger = false
    var thumbEnabled = true
    var controlsOpacity = 1.0
    var joystickEnabled = true
    var joystickSize = joystickDefaultSize
    var keyboardEnabled: Set<String> = []
    var keyboardSize = keyboardDefaultSize
    var wheelSize: Double?  // nil: the wheel matches Button Size
    var lookSpeed = lookSpeedDefault
    var chatCustom: [String] = []
    var perfOverlay = true
    var highFrameRate = false
    var controlsLocked = false
    var games: [Game] = []
    var version = "Unknown"
    // The release this app came from (SPBuildTag, which device-kit.sh writes from SP_BUILD_TAG: the
    // prerelease's tag, companion-<version>-pre.<run>), so a player can tell builds of one version apart.
    // Nil in builds that don't set it (the Mac companion's, dev builds), and the row is hidden.
    var build: String?
}

final class Settings: ObservableObject {
    let flavors: [String]
    @Published var now = Snapshot()
    @Published var email: String?  // while shown; nil hides it
    @Published var path: [Page] = []
    // nil at first: Settings opens on its list of categories (Controls, Display, ...), not inside the first one.
    @Published var category: SettingsCategory?
    @Published var confirmation: Confirmation?
    weak var host: UIViewController?
    var drill: String?
    // Each game's Addons pages' state, made when one first opens and kept while the sheet's up.
    private var addonsByFlavor: [String: Addons] = [:]

    // The sheet that's up, for sp_settings_hide_email.
    static weak var shown: Settings?

    init(flavors: [String], drill: String?) {
        self.flavors = flavors
        self.drill = drill
        reload()
        // The email hides when the app leaves the foreground (the app switcher's snapshot included).
        for name in [UIApplication.didEnterBackgroundNotification, UIScene.didEnterBackgroundNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(hideEmail), name: name, object: nil)
        }
    }

    deinit { NotificationCenter.default.removeObserver(self) }

    func reload() {
        var s = Snapshot()
        s.saved = sp_login_saved()
        if !s.saved { email = nil }
        s.appleToken = sp_apple_token_present()
        s.needsSignIn = sp_profiles_need_signin()
        s.signedUntil = sp_profile_expiry()
        let scale = UserDefaults.standard.integer(forKey: scaleKey)
        s.scale = scale == 1 || scale == 2 ? scale : 0
        s.chordRightFinger = UserDefaults.standard.bool(forKey: chordRightFingerKey)
        s.thumbEnabled = UserDefaults.standard.object(forKey: thumbEnabledKey) as? Bool ?? true
        s.joystickEnabled = UserDefaults.standard.object(forKey: joystickEnabledKey) as? Bool ?? true
        let joystickSize = (UserDefaults.standard.object(forKey: joystickSizeKey) as? NSNumber)?.doubleValue ?? joystickDefaultSize
        s.joystickSize = joystickSize.isFinite ? min(joystickSizeRange.upperBound, max(joystickSizeRange.lowerBound, joystickSize)) : joystickDefaultSize
        s.keyboardEnabled = Set(keyboardButtons.filter {
            UserDefaults.standard.object(forKey: "sp_\($0.name)_enabled") as? Bool ?? keyboardTapKeys.contains($0.name)
        }.map(\.name))
        let keyboardSize = (UserDefaults.standard.object(forKey: keyboardSizeKey) as? NSNumber)?.doubleValue ?? keyboardDefaultSize
        s.keyboardSize = keyboardSize.isFinite ? min(keyboardSizeRange.upperBound, max(keyboardSizeRange.lowerBound, keyboardSize)) : keyboardDefaultSize
        if let wheelSize = (UserDefaults.standard.object(forKey: wheelSizeKey) as? NSNumber)?.doubleValue, wheelSize.isFinite {
            s.wheelSize = min(keyboardSizeRange.upperBound, max(keyboardSizeRange.lowerBound, wheelSize))
        }
        let lookSpeed = (UserDefaults.standard.object(forKey: lookSpeedKey) as? NSNumber)?.doubleValue ?? lookSpeedDefault
        s.lookSpeed = lookSpeed.isFinite ? min(lookSpeedRange.upperBound, max(lookSpeedRange.lowerBound, lookSpeed)) : lookSpeedDefault
        s.chatCustom = UserDefaults.standard.stringArray(forKey: chatCustomKey) ?? []
        s.perfOverlay = UserDefaults.standard.object(forKey: perfOverlayKey) as? Bool ?? true
        s.highFrameRate = UserDefaults.standard.object(forKey: highFrameRateKey) as? Bool
            ?? (UIDevice.current.userInterfaceIdiom != .phone)
        s.controlsLocked = UserDefaults.standard.bool(forKey: controlsLockedKey)
        let opacity = (UserDefaults.standard.object(forKey: controlsOpacityKey) as? NSNumber)?.doubleValue ?? 1
        s.controlsOpacity = opacity.isFinite ? min(controlsOpacityRange.upperBound, max(controlsOpacityRange.lowerBound, opacity)) : 1
        s.games = flavors.map { flavor in
            var source: NSString?
            let version = sp_game_build(flavor, &source)?["Version"]
            let region = sp_game_region_now(flavor)
            return .init(flavor: flavor, name: sp_flavor_name(flavor), version: version, source: source as String?,
                         installed: sp_game_has_image(flavor), region: region["Region"] ?? "us",
                         regionSource: region["Source"] ?? "device", fallback: region["Default"] ?? "us", mac: region["Mac"] != nil,
                         account: sp_game_account(flavor))
        }
        s.version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "Unknown"
        s.build = Bundle.main.infoDictionary?["SPBuildTag"] as? String
        now = s
    }

    // ---- the actions

    // `region` "" deletes the pick: the game follows the Mac, or the device's region, again.
    func setRegion(_ flavor: String, _ region: String) {
        say(sp_game_set_region(flavor, region))
        reload()
    }

    // `name` "" removes the choice. What's wrong with it, for the field, or nil once it's saved.
    func setAccount(_ flavor: String, _ name: String) -> String? {
        let problem = sp_game_account_set(flavor, name)
        reload()
        return problem
    }

    // Read here, at the tap, and kept only while it shows. Never logged.
    func showEmail() { email = sp_login_email() }

    @objc func hideEmail() { if email != nil { email = nil } }

    func close() { host?.presentingViewController?.dismiss(animated: true) }

    func addons(_ flavor: String) -> Addons {
        if let a = addonsByFlavor[flavor] { return a }
        let a = Addons(flavor: flavor)
        addonsByFlavor[flavor] = a
        return a
    }

    func signIn() {
        host?.present(sp_login_screen { [weak self] _ in self?.reload() }, animated: true)
    }

    // Sign In to Apple…: spapple.m's sign-in, full screen over the sheet.
    func appleSignIn() {
        host?.present(sp_apple_signin { [weak self] _ in self?.reload() }, animated: true)
    }

    func confirm(_ c: Confirmation) {
        switch c {
        case .forgetSignIn:
            _ = sp_login_forget()
            email = nil
        case .forgetAppleToken:
            say(sp_apple_token_forget())
        case .reset(let flavor):
            say(sp_game_reset(flavor))
        }
        reload()
    }

    // The game's folder, Documents/_<flavor>_/, in the Files app (Info.plist's LSSupportsOpeningDocumentsInPlace
    // shows Documents/ there): its shareddocuments:// URL is the folder's path. Before the game's first start
    // there's no folder yet, so Files opens at the app's Documents/.
    func openInFiles(_ flavor: String) {
        let documents = (NSHomeDirectory() as NSString).appendingPathComponent("Documents")
        var folder = (documents as NSString).appendingPathComponent("_\(flavor)_")
        var directory: ObjCBool = false
        if !FileManager.default.fileExists(atPath: folder, isDirectory: &directory) || !directory.boolValue { folder = documents }
        var url = URLComponents()
        url.scheme = "shareddocuments"
        url.path = folder
        guard let target = url.url else { return }
        UIApplication.shared.open(target) { opened in
            say("open in files \(flavor): \((folder as NSString).lastPathComponent) \(opened ? "opened" : "refused")")
        }
    }

    // Pages the drill opens open without animating.
    private func push(_ category: SettingsCategory, _ pages: [Page] = []) {
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { self.category = category; path = pages }
    }

    // The drill's states open the real category/page routes: `settings`, `controls`, `joystick`,
    // `buttons` (`right-click` and `keyboard` open it too, as before), `signing`, `display`, `games`, `account`, and `about`.
    // `sign-in` opens Sign In…'s screen; `sign-in-launch`
    // (the sign-in screen as a launch with no saved sign-in shows it, full screen; it saves nothing),
    // `vpn`, `vpn-other`, `vpn-refused`, `pair`, and `pair-code` (the VPN wait's, with LocalDevVPN installed, as
    // without it, and on cellular data, and the pairing screen's, the last asking for the code; they do nothing), `acknowledgements` (its
    // page), `license-<file>` (one license's text, e.g. license-rust-std), and `alert-forget-signin`,
    // `apple-sign-in` (Sign In to Apple…'s screen: a real sign-in, as a tap's is), `apple-sign-in-code`,
    // `apple-sign-in-texts`, and `apple-sign-in-done` (its 2FA step, by device and by text with made-up
    // numbers, and its end; they sign nothing in), `alert-forget-apple-token`, and `alert-reset` (the
    // confirmations, the last for the first game, shown
    // whatever's saved, so they can be screenshotted without a credential; Cancel is what a drill expects to
    // be tapped, if anything). `reset-<flavor>` is Reset's Reset tapped: it resets that game's settings with
    // no alert, so a test can check what it deletes and the next start's seeding. `scale-<0|1|2>` picks that
    // legacy backing scale (0 is Automatic) for compatibility with existing developer runs.
    // `files-<flavor>` is that game's Open in Files tapped. `region-<flavor>-<us|eu|kr|tw|follow>` picks that game's
    // Region, saved as a pick is (follow: Follow Mac, or Automatic, which deletes the pick). `addons-<flavor>` is that game's Addons
    // page, `addons-browse-<flavor>` its catalog, and `addons-link-<flavor>` Add from GitHub's field;
    // `addon-install-<flavor>-<catalog id>`, `addon-update-` and `addon-remove-<flavor>-<id>`, and `addon-link-<flavor>-<owner/repo>`
    // are those taps (a real install or removal, as a tap's is), the install with its dependency ask, the
    // removal with no confirmation. `default-addons-<flavor>` is that game's Default Addons page. `relaunch` is a game's Exit Game:
    // the app opens again on the start screen (sp_relaunch), else it exits. Once, when the sheet has appeared.
    private func presentDrill(_ screen: UIViewController) {
        screen.modalPresentationStyle = .fullScreen
        host?.present(screen, animated: false)
    }

    // The Apple sign-in's screen in one of its steps, with blocks that do nothing.
    private func appleDrill(_ step: [String: Any]) {
        let screen = appleScreen(sp_device_noun() as NSString, "https://mac-ani.jkcoxson.com", { _, _, _ in "A drill: nothing was sent." },
                                 { _, _, _ in }, {}, {})
        appleScreenShow(screen, step as NSDictionary)
        presentDrill(screen)
    }

    func runDrill() {
        guard let state = drill else { return }
        drill = nil
        let states: [String: () -> Void] = [
            "settings": {},
            "signing": { self.push(.account) },
            "controls": { self.push(.controls) },
            "joystick": { self.push(.controls, [.joystick]) },
            "buttons": { self.push(.controls, [.buttons]) },
            "chat": { self.push(.controls, [.chat]) },
            "right-click": { self.push(.controls, [.buttons]) },
            "keyboard": { self.push(.controls, [.buttons]) },
            "account": { self.push(.account) },
            "display": { self.push(.display) },
            "games": { self.push(.games) },
            "about": { self.push(.about) },
            "sign-in": { self.signIn() },
            "sign-in-launch": { self.presentDrill(signInScreen(sp_device_noun() as NSString, { _, _ in "A drill: nothing was saved." }, nil)) },
            "vpn": { self.presentDrill(vpnScreen(sp_device_noun() as NSString, true, {})) },
            "vpn-other": { self.presentDrill(vpnScreen(sp_device_noun() as NSString, false, {})) },
            "vpn-refused": {
                let screen = vpnScreen(sp_device_noun() as NSString, false, {})
                vpnRefused(screen, true)
                self.presentDrill(screen)
            },
            "pair": { self.presentDrill(pairScreen({ _ in "A drill: nothing was sent." }, {})) },
            "pair-code": {
                let screen = pairScreen({ _ in "A drill: nothing was sent." }, {})
                screenStatus(screen, "Type the code Remote Devices shows.")
                pairAsk(screen, true)
                self.presentDrill(screen)
            },
            "apple-sign-in": { self.appleSignIn() },
            "apple-sign-in-code": { self.appleDrill(["step": "code", "numbers": [["id": 1, "number": "(•••) •••-••12"]]]) },
            "apple-sign-in-texts": {
                self.appleDrill(["step": "code", "sms": true, "selected": 1, "retry": true,
                                 "numbers": [["id": 1, "number": "(•••) •••-••12"], ["id": 2, "number": "+44 ••••• ••••34"]]])
            },
            "apple-sign-in-done": { self.appleDrill(["step": "done"]) },
            "acknowledgements": { self.push(.about, [.acknowledgements]) },
            "alert-forget-signin": { self.confirmation = .forgetSignIn },
            "alert-forget-apple-token": { self.confirmation = .forgetAppleToken },
            "alert-reset": { if let f = self.flavors.first { self.confirmation = .reset(f) } },
            "relaunch": { sp_relaunch(); exit(0) },
        ]
        var open = states[state]
        let suffix = { (prefix: String) -> String? in state.hasPrefix(prefix) ? String(state.dropFirst(prefix.count)) : nil }
        if open == nil, let f = suffix("reset-"), flavors.contains(f) {
            open = { say(sp_game_reset(f)); self.reload(); self.push(.games, [.game(f)]) }
        }
        if open == nil, let f = suffix("files-"), flavors.contains(f) { open = { self.openInFiles(f) } }
        if open == nil, let f = suffix("default-addons-"), flavors.contains(f) { open = { self.push(.games, [.game(f), .defaultAddons(f)]) } }
        if open == nil, let f = suffix("addons-browse-"), flavors.contains(f) { open = { self.push(.games, [.game(f), .addons(f), .browse(f)]) } }
        if open == nil, let f = suffix("addons-link-"), flavors.contains(f) {
            open = { self.push(.games, [.game(f), .addons(f)]); self.addons(f).linkShown = true }
        }
        if open == nil, let f = suffix("addons-"), flavors.contains(f) { open = { self.push(.games, [.game(f), .addons(f)]) } }
        // addon-<install|update|remove|link>-<flavor>-<id or link>: that tap, on the game's Addons page.
        for action in ["install", "update", "remove", "link"] where open == nil {
            guard let rest = suffix("addon-\(action)-"), let f = flavors.first(where: { rest.hasPrefix($0 + "-") }) else { continue }
            let id = String(rest.dropFirst(f.count + 1))
            open = { self.push(.games, [.game(f), .addons(f)]); self.addons(f).drill(action, id) }
        }
        if open == nil, let rest = suffix("region-"), let dash = rest.lastIndex(of: "-"), flavors.contains(String(rest[..<dash])) {
            let f = String(rest[..<dash]), r = String(rest[rest.index(after: dash)...])
            open = { self.setRegion(f, r == "follow" ? "" : r); self.push(.games, [.game(f)]) }
        }
        if open == nil, let i = ["scale-0", "scale-1", "scale-2"].firstIndex(of: state) {
            open = { setScale(i); self.reload(); self.push(.display) }
        }
        if open == nil, let name = suffix("license-") {
            open = {
                if let l = License.all().first(where: { (($0.path as NSString).lastPathComponent as NSString).deletingPathExtension == name }) {
                    self.push(.about, [.acknowledgements, .license(l)])
                } else {
                    say("drill: no license " + state)
                    self.push(.about, [.acknowledgements])
                }
            }
        }
        if let open { open() }
        else { say("drill: no state \(state) (\(states.keys.sorted())); the sheet as it opens") }
    }
}

// ---- the views

struct DoneButton: ToolbarContent {
    let settings: Settings
    var body: some ToolbarContent {
        // .confirm: the system's Done, a checkmark, as UIKit's UIBarButtonSystemItemDone draws it.
        ToolbarItem(placement: .confirmationAction) { Button(role: .confirm) { settings.close() } }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: Settings
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var chatDraft = ""
    @State private var chatProblem: String?
    @State private var columns: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: Binding(get: { settings.category }, set: {
                settings.category = $0
                settings.path = []
            })) {
                ForEach(SettingsCategory.available) { category in
                    NavigationLink(value: category) {
                        Label {
                            Text(category.title).lineLimit(1)
                        } icon: {
                            Image(systemName: category.icon)
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Settings")
            .navigationSplitViewColumnWidth(min: 260, ideal: 280, max: 320)
            // On an iPhone the list is the whole screen at first, so it needs Done; on an iPad the detail's has it.
            .toolbar { if sizeClass == .compact { DoneButton(settings: settings) } }
        } detail: {
            if settings.category == nil {
                // An iPad shows the list beside this at first: a prompt until a category is picked.
                NavigationStack {
                    ContentUnavailableView("Settings", systemImage: "gearshape", description: Text("Choose a category."))
                        .toolbar { DoneButton(settings: settings) }
                }
            } else {
                NavigationStack(path: $settings.path) {
                    List { categoryContent(settings.category ?? SettingsCategory.available[0]) }
                        .listStyle(.insetGrouped)
                        .navigationTitle((settings.category ?? SettingsCategory.available[0]).title)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar { DoneButton(settings: settings) }
                        .navigationDestination(for: Page.self) { page in
                            switch page {
                            case .acknowledgements: AcknowledgementsView(settings: settings)
                            case .addons(let f): AddonsView(addons: settings.addons(f), settings: settings)
                            case .browse(let f): AddonBrowseView(addons: settings.addons(f), settings: settings)
                            case .defaultAddons(let flavor): DefaultAddonsView(settings: settings, flavor: flavor)
                            case .license(let license):
                                LicenseView(license: license).navigationTitle(license.name).toolbar { DoneButton(settings: settings) }
                            default:
                                List { pageContent(page) }
                                    .listStyle(.insetGrouped)
                                    .navigationTitle(pageTitle(page))
                                    .navigationBarTitleDisplayMode(.inline)
                                    .toolbar { DoneButton(settings: settings) }
                            }
                        }
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .alert(title, isPresented: Binding(get: { settings.confirmation != nil }, set: { if !$0 { settings.confirmation = nil } }),
               presenting: settings.confirmation) { c in
            Button("Cancel", role: .cancel) {}.keyboardShortcut(.defaultAction)
            Button(button(c), role: .destructive) { settings.confirm(c) }
        } message: { c in
            Text(message(c))
        }
    }

    @ViewBuilder private func categoryContent(_ category: SettingsCategory) -> some View {
        switch category {
        case .controls:
            #if !os(visionOS)
            controls
            #else
            EmptyView()
            #endif
        case .display: display
        case .games:
            Section("Games") {
                ForEach(settings.now.games, id: \.flavor) { selected in
                    NavigationLink(value: Page.game(selected.flavor)) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(selected.name)
                            Text(selected.installed ? (selected.version ?? "Installed") : "Not installed")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        case .account:
            battleNet
            signing
        case .about: about
        }
    }

    private func pageTitle(_ page: Page) -> String {
        switch page {
        case .joystick: "Joystick"
        case .buttons: "Buttons"
        case .chat: "Chat"
        case .game(let flavor): sp_flavor_name(flavor)
        case .addons: "Addons"
        case .browse: "Catalog"
        case .defaultAddons: "Default Addons"
        case .acknowledgements: "Acknowledgements"
        case .license(let license): license.name
        }
    }

    @ViewBuilder private func pageContent(_ page: Page) -> some View {
        switch page {
        #if !os(visionOS)
        case .joystick: joystick
        case .buttons: buttons
        case .chat: chat
        #endif
        case .game(let flavor):
            if let selected = settings.now.games.first(where: { $0.flavor == flavor }) { game(selected) }
        default: EmptyView()
        }
    }

    #if !os(visionOS)
    // Controls: the two kinds of on-screen control, each its own page, and what applies to all of them
    // (lock, opacity, and the two sizes) here, so nothing global hides on one control's page.
    private var controls: some View {
        Group {
            Section {
                controlLink("Joystick", icon: "circle.circle", page: .joystick, value: settings.now.joystickEnabled ? "On" : "Off")
                controlLink("Buttons", icon: "square.grid.2x2", page: .buttons, value: "\(shownButtons) shown")
                controlLink("Chat", icon: "bubble.left", page: .chat, value: "\(settings.now.chatCustom.count) saved")
            } header: {
                Text("On-screen Controls")
            }
            Section {
                Toggle("Lock Controls", isOn: Binding(get: { settings.now.controlsLocked }, set: {
                    settings.now.controlsLocked = $0
                    UserDefaults.standard.set($0, forKey: controlsLockedKey)
                }))
                VStack(alignment: .leading) {
                    LabeledContent("Opacity", value: "\(Int((settings.now.controlsOpacity * 100).rounded()))%")
                    Slider(value: Binding(get: { settings.now.controlsOpacity }, set: {
                        settings.now.controlsOpacity = $0
                        UserDefaults.standard.set($0, forKey: controlsOpacityKey)
                    }), in: controlsOpacityRange, step: 0.05)
                    .accessibilityLabel("Control Opacity")
                }
                Button("Reset Opacity") {
                    settings.now.controlsOpacity = 1
                    UserDefaults.standard.removeObject(forKey: controlsOpacityKey)
                }
                .disabled(settings.now.controlsOpacity == 1)
            } header: {
                Text("All Controls")
            } footer: {
                Text("Lock Controls keeps the joystick and every button working, but none can be moved, so a sliding thumb can't drag one away. Opacity below 100% fades them so more of the game shows; above 100% makes them easier to see. A pressed button always shows solid.")
            }
            Section {
                VStack(alignment: .leading) {
                    LabeledContent("Joystick Size", value: "\(Int((settings.now.joystickSize / joystickPercentBase * 100).rounded()))%")
                    Slider(value: Binding(get: { settings.now.joystickSize }, set: {
                        settings.now.joystickSize = $0
                        UserDefaults.standard.set($0, forKey: joystickSizeKey)
                    }), in: joystickSizeRange, step: 4)
                    .accessibilityLabel("Joystick Size")
                }
                .disabled(!settings.now.joystickEnabled)
                VStack(alignment: .leading) {
                    LabeledContent("Button Size", value: "\(Int((settings.now.keyboardSize / keyboardPercentBase * 100).rounded()))%")
                    Slider(value: Binding(get: { settings.now.keyboardSize }, set: {
                        settings.now.keyboardSize = $0
                        UserDefaults.standard.set($0, forKey: keyboardSizeKey)
                    }), in: keyboardSizeRange, step: 2)
                    .accessibilityLabel("Button Size")
                }
                .disabled(shownButtons == 0)
                if settings.now.keyboardEnabled.contains("wheel") {
                    VStack(alignment: .leading) {
                        LabeledContent("Scroll Wheel Size", value: settings.now.wheelSize.map {
                            "\(Int(($0 / keyboardPercentBase * 100).rounded()))%"
                        } ?? "Match")
                        Slider(value: Binding(get: { settings.now.wheelSize ?? settings.now.keyboardSize }, set: {
                            settings.now.wheelSize = $0
                            UserDefaults.standard.set($0, forKey: wheelSizeKey)
                        }), in: keyboardSizeRange, step: 2)
                        .accessibilityLabel("Scroll Wheel Size")
                    }
                    Button("Match Button Size") {
                        settings.now.wheelSize = nil
                        UserDefaults.standard.removeObject(forKey: wheelSizeKey)
                    }
                    .disabled(settings.now.wheelSize == nil)
                }
            } header: {
                Text("Size")
            } footer: {
                Text(settings.now.keyboardEnabled.contains("wheel")
                     ? "Button Size sets R and the keyboard buttons together. Scroll Wheel Size follows Button Size (Match) until you change it. Sizes are saved on this device."
                     : "Button Size sets R and the keyboard buttons together. Turn on the Scroll Wheel under Buttons to size it separately. Sizes are saved on this device.")
            }
            Section {
                LabeledContent("Click With") {
                    Picker("Click With", selection: Binding(get: { settings.now.chordRightFinger },
                                                            set: { setChordRightFinger($0); settings.reload() })) {
                        Text("Left Finger").tag(false)
                        Text("Right Finger").tag(true)
                    }
                    .pickerStyle(.segmented)
                }
                VStack(alignment: .leading) {
                    LabeledContent("Look Speed", value: String(format: "%g×", settings.now.lookSpeed))
                    Slider(value: Binding(get: { settings.now.lookSpeed }, set: {
                        settings.now.lookSpeed = $0
                        UserDefaults.standard.set($0, forKey: lookSpeedKey)
                    }), in: lookSpeedRange, step: 0.25)
                    .accessibilityLabel("Look Speed")
                }
            } header: {
                Text("Touch Gestures")
            } footer: {
                Text("Two fingers right-click; three middle-click. Click With chooses which finger sets the click position. Hold two fingers still for a moment, then lift them, for Copy, Paste, and Keyboard. With Accessibility Zoom on, three-finger presses lag. Look Speed is how fast the camera turns when you drag a finger to look around; a mouse, trackpad, or Apple Pencil isn't affected.")
            }
        }
    }

    // R and every keyboard button shown, for the Buttons row and the Button Size slider.
    private var shownButtons: Int { settings.now.keyboardEnabled.count + (settings.now.thumbEnabled ? 1 : 0) }

    private func controlLink(_ title: String, icon: String, page: Page, value: String) -> some View {
        NavigationLink(value: page) {
            HStack {
                Label(title, systemImage: icon)
                Spacer()
                Text(value).foregroundStyle(.secondary)
            }
        }
    }
    #endif

    private var title: String {
        switch settings.confirmation {
        case .forgetSignIn: "Forget Your Battle.net Sign-In?"
        case .forgetAppleToken: "Forget the Apple Token?"
        case .reset(let flavor): "Reset \(sp_flavor_name(flavor)) Settings?"
        case nil: ""
        }
    }

    private func button(_ c: Confirmation) -> String {
        if case .reset = c { return "Reset" }
        return "Forget"
    }

    private func message(_ c: Confirmation) -> String {
        switch c {
        case .forgetSignIn: "You’re asked to sign in the next time a game starts."
        case .forgetAppleToken: "Slashplayed stops renewing its own signing. To renew it again, sign in to Apple here, or run Slashplayed Companion on a computer."
        case .reset: "Graphics, sound, and other game settings go back to their defaults. Keybindings, macros, and addon settings are kept."
        }
    }

    @ViewBuilder private var battleNet: some View {
        if !settings.now.saved {
            Section("Battle.net") {
                Text("Not saved: you’re asked when a game starts.")
                Button("Sign In…") { settings.signIn() }
            }
        } else {
            Section {
                Text("A Battle.net sign-in is saved.")
                if let email = settings.email {
                    LabeledContent("Email", value: email)
                    Button("Hide Email") { settings.hideEmail() }
                } else {
                    Button("Show Email") { settings.showEmail() }
                }
                Button("Forget My Sign-In", role: .destructive) { settings.confirmation = .forgetSignIn }
            } header: {
                Text("Battle.net")
            } footer: {
                Text("To switch accounts, forget the saved sign-in, then sign in again.")
            }
        }
    }

    // Signing: until when the app opens, and the Apple token it renews that with (spapple.m), which
    // slashplayed-companion pushes or the launcher's own sign-in makes: Sign In to Apple… when there's none
    // (or Apple stopped taking it), opt-in, its screen saying what it is. The token's forget acts at the tap,
    // after an alert whose default is Cancel.
    private var signing: some View {
        Section {
            if let until = settings.now.signedUntil {
                LabeledContent("Signed Until", value: until.formatted(date: .abbreviated, time: .omitted))
                    .id("signing")
            }
            if !settings.now.appleToken || settings.now.needsSignIn {
                Button("Sign In to Apple…") { settings.appleSignIn() }
            }
            if settings.now.appleToken {
                Button("Forget Apple Token", role: .destructive) { settings.confirmation = .forgetAppleToken }
            }
        } header: {
            Text("Signing")
        } footer: {
            Text(settings.now.appleToken && !settings.now.needsSignIn
                 ? "Slashplayed renews its signing itself in the last 3 days, when a game starts, with an Apple token kept on this device. It isn’t your Apple ID password."
                 : settings.now.appleToken
                 ? "Apple no longer takes this device’s Apple token. Sign in to Apple again, or run Slashplayed Companion before then, to keep Slashplayed opening."
                 : "Run Slashplayed Companion again before then to keep Slashplayed opening. Or sign in to Apple here, optionally, so Slashplayed renews its signing itself: a second sign-in to your Apple ID, through a third-party server.")
        }
    }

    private struct DisplayChoice: Identifiable {
        let id: Int
        let pixels: CGSize
        let description: String
        var dimensions: String { "\(Int(pixels.width)) × \(Int(pixels.height))" }
    }

    private var displayChoices: [DisplayChoice] {
        #if os(visionOS)
        let points = CGSize(width: 2560, height: 1440)
        let fullScale = 2.0
        #else
        guard let screen = settings.host?.view.window?.windowScene?.screen
                        ?? UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.screen }).first else { return [] }
        let size = screen.bounds.size
        let points = CGSize(width: max(size.width, size.height), height: min(size.width, size.height))
        let fullScale = screen.scale
        #endif
        let defaultScale = settings.now.scale == 1 || settings.now.scale == 2 ? CGFloat(settings.now.scale)
                         : UIDevice.current.userInterfaceIdiom == .phone ? 2.0 : 1.0
        let candidates: [(Int, CGFloat, String)] = [
            (0, defaultScale, defaultScale == 1 ? "Lower power · Initial default" : "Initial default"),
            (2, 1, "Lower power"),
            (1920, 1920 / points.width, "Balanced detail"),
            (2560, 2560 / points.width, "Higher detail"),
            (1, fullScale, "Full screen detail · More GPU work"),
        ]
        var choices: [DisplayChoice] = []
        for (id, scale, description) in candidates {
            let width = points.width * scale, height = points.height * scale
            let pixels = id == 0 ? CGSize(width: width.rounded(), height: height.rounded())
                       : CGSize(width: (width / 2).rounded() * 2, height: (height / 2).rounded() * 2)
            if !choices.contains(where: { $0.pixels == pixels }) {
                choices.append(DisplayChoice(id: id, pixels: pixels, description: description))
            }
        }
        return choices.sorted { $0.pixels.width < $1.pixels.width }
    }

    @ViewBuilder private var display: some View {
        #if !os(visionOS)
        Section {
            Toggle("Performance Overlay", isOn: Binding(get: { settings.now.perfOverlay }, set: {
                settings.now.perfOverlay = $0
                UserDefaults.standard.set($0, forKey: perfOverlayKey)
            }))
        } footer: {
            Text("Shows frame rate, GPU and CPU use, memory, and heat in the top-left corner of the game, updated every second. Heat is iOS’s thermal state (nominal, fair, serious, critical): iOS doesn’t give apps a temperature.")
        }
        if UIScreen.main.maximumFramesPerSecond > 60 {
            Section {
                Toggle("High Frame Rate", isOn: Binding(get: { settings.now.highFrameRate }, set: {
                    settings.now.highFrameRate = $0
                    UserDefaults.standard.set($0, forKey: highFrameRateKey)
                }))
            } footer: {
                Text("Lets the game run at up to \(UIScreen.main.maximumFramesPerSecond) fps instead of 60. Raise the game’s own frame-rate limit to match. The device gets hotter: watch Heat in the overlay, and lower the game’s graphics settings if it climbs. Takes effect the next time the game starts.")
            }
        }
        #endif
        Section {
            ForEach(displayChoices) { choice in
                VStack(alignment: .leading, spacing: 4) {
                    #if os(visionOS)
                    Text(choice.dimensions + " pixels")
                    #else
                    Text(UIDevice.current.userInterfaceIdiom == .phone ? choice.description : choice.dimensions + " pixels")
                    #endif
                    Text(choice.description).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .id("display")
        } header: {
            Text("Resolutions in WoW")
        } footer: {
            VStack(alignment: .leading, spacing: 12) {
                Text("All resolutions are available in WoW’s Graphics menu. Choose there; your last selection is remembered for the next launch. The initial default stays at the device’s recommended resolution.")
                Text("Lower resolutions reduce GPU work and are better suited to battery life; higher resolutions add detail and usually use more power.")
                Text(UIDevice.current.userInterfaceIdiom == .phone
                     ? "WoW shows the exact dimensions for your game window."
                     : "Dimensions shown are for landscape and swap in portrait.")
            }
        }
    }

    #if !os(visionOS)
    private var joystick: some View {
        Section {
            Toggle("Show Joystick", isOn: Binding(get: { settings.now.joystickEnabled }, set: {
                UserDefaults.standard.set($0, forKey: joystickEnabledKey)
                settings.reload()
            }))
            Button("Reset Position") {
                UserDefaults.standard.removeObject(forKey: joystickPositionKey)
            }
            .disabled(!settings.now.joystickEnabled)
        } footer: {
            VStack(alignment: .leading, spacing: 12) {
                Text("Drag the stick to move your character. To move the joystick, hold the ↔ handle on its ring for two seconds until its outline fills, then drag it. Lift to drop it there.")
                Text("An invisible margin absorbs stray finger touches. The game needs controller support enabled. If the joystick shows !, turn it off and on. Its size is under Controls; size and position are saved on this device.")
            }
        }
    }

    // Chat: the person's own entries for the chat bar's quick row, saved in order (sp_chat_custom).
    @ViewBuilder private var chat: some View {
        Section {
            if settings.now.chatCustom.isEmpty { Text("No saved entries yet").foregroundStyle(.secondary) }
            ForEach(settings.now.chatCustom, id: \.self) { item in
                Label(item, systemImage: item.hasPrefix("/") ? "command" : "text.bubble")
            }
            .onDelete { at in
                var list = settings.now.chatCustom
                list.remove(atOffsets: at)
                setChatCustom(list)
            }
            .onMove { from, to in
                var list = settings.now.chatCustom
                list.move(fromOffsets: from, toOffset: to)
                setChatCustom(list)
            }
            TextField("A /command or a phrase", text: $chatDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit(addChat)
            Button("Add", action: addChat).disabled(chatDraft.trimmingCharacters(in: .whitespaces).isEmpty)
            if let chatProblem { Text(chatProblem).font(.footnote).foregroundStyle(.red) }
        } header: {
            Text("Saved Entries")
        } footer: {
            Text("Your entries show first in the chat bar’s quick row, after the channels. One starting with / runs as soon as it’s tapped, like /sit or /cast Hearthstone; anything else is added to the line, so you can point it at a channel first. Swipe left to delete; touch and hold, then drag, to reorder.")
        }
    }

    private func addChat() {
        let item = chatDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !item.isEmpty else { return }
        if item.count > chatEntryMax { chatProblem = "That’s longer than a chat line (\(chatEntryMax) characters)."; return }
        if settings.now.chatCustom.contains(item) { chatProblem = "That’s already saved."; return }
        if settings.now.chatCustom.count >= chatCustomMax { chatProblem = "That’s the most entries (\(chatCustomMax)); delete one first."; return }
        setChatCustom(settings.now.chatCustom + [item])
        chatDraft = ""
        chatProblem = nil
    }

    private func setChatCustom(_ list: [String]) {
        settings.now.chatCustom = list
        UserDefaults.standard.set(list, forKey: chatCustomKey)
    }

    // R and the keyboard buttons, one list: they're the same kind of square, sized together and moved the
    // same way (SPMoveHold, spthumb.m).
    @ViewBuilder private var buttons: some View {
        Section {
            Toggle("R (Right-click)", isOn: Binding(get: { settings.now.thumbEnabled }, set: {
                UserDefaults.standard.set($0, forKey: thumbEnabledKey)
                settings.reload()
            }))
            ForEach(keyboardButtons, id: \.name) { button in
                Toggle(button.label, isOn: Binding(get: { settings.now.keyboardEnabled.contains(button.name) }, set: {
                    UserDefaults.standard.set($0, forKey: "sp_\(button.name)_enabled")
                    settings.reload()
                }))
            }
        } header: {
            Text("Show Buttons")
        } footer: {
            Text("To move any button, hold it with one finger, with no other finger on the screen, for two seconds until its outline fills, then drag it. Lift to drop it there. Button Size is under Controls.")
        }
        Section {
            Button("Reset Button Positions") {
                UserDefaults.standard.removeObject(forKey: thumbPositionKey)
                for button in keyboardButtons { UserDefaults.standard.removeObject(forKey: "sp_\(button.name)_position") }
            }
            .disabled(shownButtons == 0)
        } footer: {
            VStack(alignment: .leading, spacing: 12) {
                Text("R: hold it while tapping or dragging with a finger or Apple Pencil to right-click. The right button stays held until that touch lifts, even if you release R first.")
                Text("Ctrl, Shift, Alt, Tab, and Space: hold to press the key, as on a keyboard, while using a finger, Apple Pencil, R, or another button. Tab does whatever Tab is bound to.")
                Text("ESC presses Esc: it closes windows and clears your target first, then opens the game menu. Layout opens the touch-bar layout editor (/sptouch, Forever only).")
                Text("Chat opens the on-screen keyboard: Chat sends a message or /command, Type types into the game text box you tapped first, Paste pastes the clipboard into it, and Clear empties that box. The row underneath points the line at a channel (/p, /g, and more), runs common commands like /sit at once, and adds phrases like gg to the line.")
                Text("Scroll Wheel: drag a finger up on it to scroll up, down to scroll down, like a mouse wheel. Scrolls go where you last tapped: the camera zooms when that was the world, and a map addon's map zooms when it was the map. Camera zoom is also a slider under the minimap, from the touch-bar layout editor (Forever).")
            }
        }
    }
    #endif

    private func game(_ g: Snapshot.Game) -> some View {
        Section {
            VStack(alignment: .leading, spacing: 2) {
                if g.installed, let version = g.version {
                    Text("Build " + version)
                    Text(sourceText(g)).font(.subheadline).foregroundStyle(.secondary)
                } else if g.installed {
                    Text("Not Ready")
                    Text("Its next start gets it ready.").font(.subheadline).foregroundStyle(.secondary)
                } else {
                    Text("Not Installed")
                    Text("Install \(g.name) on the start screen to play it.").font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .id("game-" + g.flavor)
            // "" is no pick: the Mac's region (Follow Mac) or the device's (Automatic), named.
            LabeledContent("Region") {
                Picker("Region", selection: Binding(get: { g.picked ? g.region : "" }, set: { settings.setRegion(g.flavor, $0) })) {
                    Text("\(g.mac ? "Follow Mac" : "Automatic") (\(sp_region_name(g.fallback)))").tag("")
                    ForEach(sp_regions(), id: \.self) { Text(sp_region_name($0)).tag($0) }
                }
                .pickerStyle(.menu)
                .labelsHidden()  // LabeledContent's is the label
            }
            GameAccountField(settings: settings, flavor: g.flavor, saved: g.account ?? "")
            if g.installed { NavigationLink("Addons", value: Page.addons(g.flavor)) }
            NavigationLink("Default Addons", value: Page.defaultAddons(g.flavor))
            Button("Open in Files") { settings.openInFiles(g.flavor) }
            Button("Reset Game Settings", role: .destructive) { settings.confirmation = .reset(g.flavor) }
        } header: {
            Text(g.name)
        } footer: {
            // About the region only: the build row above says where the client came from.
            Text("Region is where your realms are: \(sp_region_name(g.region)), \(regionSourceText(g)). "
                 + (g.region == g.fallback && g.mac ? "The game’s language follows your Mac’s." : "The game’s language follows this \(sp_device_noun())’s.")
                 + " A change applies the next time the game starts."
                 + " WoW Account is the one this game signs in to when your Battle.net account has several, by the name the game’s account list shows, such as WoW1. Leave it empty to choose in the game.")
        }
    }

    // Where the region came from, after its name in the footer.
    private func regionSourceText(_ g: Snapshot.Game) -> String {
        switch g.regionSource {
        case "picked": "picked on this \(sp_device_noun())"
        case "mac": "from Battle.net on your Mac"
        default: "from this \(sp_device_noun())’s region"
        }
    }

    // Where the game's client came from. One with no word (none of today's writers leaves it out) reads as
    // the device's own: installed for a game the Mac has no region for, else updated.
    private func sourceText(_ g: Snapshot.Game) -> String {
        switch g.source {
        case "mac": "From your Mac"
        case "updated": "Updated on this device"
        case "installed": "Installed on this device"
        default: g.mac ? "Updated on this device" : "Installed on this device"
        }
    }

    private var about: some View {
        Section("About") {
            LabeledContent("Version", value: settings.now.version).id("about")
            if let build = settings.now.build { LabeledContent("Build", value: build) }
            NavigationLink("Acknowledgements", value: Page.acknowledgements)
        }
    }
}

// A game's Default Addons page (this repo's addon manager, spdefaultaddons.m, beside the original's catalog
// manager, spaddonsscreen.swift's AddonsView): its downloaded addons, in two sections that look and work alike: Default (the pinned catalog) and
// Added (links the person pastes). Each row has the addon's name, where it comes from and its status, a
// switch, and swipe to delete. Nothing downloads here: the launcher reads these keys when the game next
// starts (launcher.m's place_addons) and writes statuses back. sp_addons_off_<flavor> holds the switched-off
// Default labels, sp_addons_deleted_<flavor> the deleted ones (hidden, and off, until Restore), and
// sp_addons_status_<flavor> their last status; sp_addon_links_<flavor> the links (url and enabled, then
// sha256, names, file, and status once tried); sp_addon_links_removed_<flavor> what a deleted link
// installed, for the next start to remove.
struct DefaultAddonsView: View {
    let settings: Settings
    let flavor: String
    @State private var off: Set<String> = []
    @State private var deleted: Set<String> = []
    @State private var statuses: [String: String] = [:]
    @State private var links: [[String: Any]] = []
    @State private var draft = ""
    @State private var problem: String?

    private var offKey: String { "sp_addons_off_\(flavor)" }
    private var deletedKey: String { "sp_addons_deleted_\(flavor)" }
    private var linksKey: String { "sp_addon_links_\(flavor)" }
    private var removedKey: String { "sp_addon_links_removed_\(flavor)" }
    private var defaults: [String] { sp_addon_catalog(flavor).filter { !deleted.contains($0) } }

    var body: some View {
        List {
            Section {
                if defaults.isEmpty { Text("None").foregroundStyle(.secondary) }
                ForEach(defaults, id: \.self) { label in
                    row(name: label, source: sp_addon_catalog_source(label),
                        status: off.contains(label) ? "Off" : statuses[label] ?? "Downloads the next time the game starts",
                        on: Binding(get: { !off.contains(label) }, set: { on in
                            if on { off.remove(label) } else { off.insert(label) }
                            UserDefaults.standard.set(off.sorted(), forKey: offKey)
                        }))
                }
                .onDelete { at in
                    let shown = defaults
                    for i in at { deleted.insert(shown[i]) }
                    UserDefaults.standard.set(deleted.sorted(), forKey: deletedKey)
                }
                if !deleted.isEmpty {
                    Button("Restore Deleted (\(deleted.count))") {
                        off.subtract(deleted)
                        deleted = []
                        UserDefaults.standard.set(off.sorted(), forKey: offKey)
                        UserDefaults.standard.removeObject(forKey: deletedKey)
                    }
                }
            } header: {
                Text("Default")
            } footer: {
                Text("The addons Slashplayed downloads for \(sp_flavor_name(flavor)). Turn one off, or swipe left to delete it, and its folder is removed the next time the game starts; its saved settings are kept. Restore Deleted brings deleted ones back.")
            }
            Section {
                ForEach(links.indices, id: \.self) { i in
                    let link = links[i]
                    row(name: link["label"] as? String ?? (link["names"] as? [String])?.joined(separator: ", ") ?? "New addon",
                        source: sp_addon_source(link["url"] as? String ?? ""),
                        status: (link["enabled"] as? Bool) == false ? "Off" : link["status"] as? String ?? "Downloads the next time the game starts",
                        on: Binding(get: { i < links.count && (links[i]["enabled"] as? Bool) != false }, set: { on in
                            // Bounds-checked: a swiped-away row's binding can still be read once.
                            guard i < links.count else { return }
                            links[i]["enabled"] = on
                            UserDefaults.standard.set(links, forKey: linksKey)
                        }))
                }
                .onDelete(perform: remove)
                TextField("Paste a download link", text: $draft)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .onSubmit(add)
                Button("Add Link", action: add).disabled(draft.trimmingCharacters(in: .whitespaces).isEmpty)
                if let problem { Text(problem).font(.footnote).foregroundStyle(.red) }
            } header: {
                Text("Added")
            } footer: {
                Text("On CurseForge, tap Download on the addon, then the download button (a down arrow, toward the bottom right). When Safari asks whether to download the .zip, close that popup, then press and hold Try Again and copy its link. A forgecdn.net file link or a GitHub release’s .zip works too. Each top folder in the ZIP must be an addon with its own .toc. The first download is kept: to update, delete the link (swipe left) and add the new file’s. An added addon that’s also a Default replaces it.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Default Addons")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { DoneButton(settings: settings) }
        .onAppear {
            sp_addon_links_seed(UserDefaults.standard, flavor)
            off = Set(UserDefaults.standard.stringArray(forKey: offKey) ?? [])
            deleted = Set(UserDefaults.standard.stringArray(forKey: deletedKey) ?? [])
            statuses = UserDefaults.standard.dictionary(forKey: "sp_addons_status_\(flavor)") as? [String: String] ?? [:]
            links = (UserDefaults.standard.array(forKey: linksKey) as? [[String: Any]]) ?? []
        }
    }

    // One addon, the same in both sections: its name, then where it's from and its status, and its switch.
    private func row(name: String, source: String, status: String, on: Binding<Bool>) -> some View {
        Toggle(isOn: on) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                Text([source, status].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func add() {
        var why: NSString?
        guard let url = sp_addon_link_url(draft, &why) else { problem = why as String?; return }
        if links.contains(where: { ($0["url"] as? String) == url.absoluteString }) { problem = "That link is already added."; return }
        links.append(["url": url.absoluteString, "enabled": true])
        UserDefaults.standard.set(links, forKey: linksKey)
        draft = ""
        problem = nil
    }

    private func remove(_ at: IndexSet) {
        var removed = UserDefaults.standard.array(forKey: removedKey) ?? []
        for i in at {
            // Only what the launcher installed (it saved names and file) has anything to delete.
            if let names = links[i]["names"] as? [String], let file = links[i]["file"] as? String {
                removed.append(["names": names, "file": file])
            }
        }
        links.remove(atOffsets: at)
        UserDefaults.standard.set(removed, forKey: removedKey)
        UserDefaults.standard.set(links, forKey: linksKey)
    }
}

// A game's WoW Account (splogin.m's sp_game_account): saved on Return or when the field loses focus, "" for
// none. The name shows only here, the person's own typing; nothing logs it.
struct GameAccountField: View {
    @ObservedObject var settings: Settings
    let flavor: String
    let saved: String
    @State private var text = ""
    @State private var problem: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            LabeledContent("WoW Account") {
                TextField("Ask in the Game", text: $text)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .focused($focused)
                    .onSubmit(save)
            }
            if let problem { Text(problem).font(.subheadline).foregroundStyle(.red) }
        }
        .onChange(of: saved, initial: true) { _, now in text = now }
        .onChange(of: focused) { _, now in if !now { save() } }
    }

    private func save() {
        guard text.trimmingCharacters(in: .whitespacesAndNewlines) != saved else { problem = nil; return }
        problem = settings.setAccount(flavor, text)
    }
}

// The licenses of what the app ships, each opening its text.
struct AcknowledgementsView: View {
    let settings: Settings
    private let licenses = License.all()

    var body: some View {
        List {
            Section {
                ForEach(licenses, id: \.self) { NavigationLink($0.name, value: Page.license($0)) }
            } footer: {
                Text("Slashplayed includes these open-source components and the Goodmountain typeface.")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Acknowledgements")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { DoneButton(settings: settings) }
    }
}

// One license's text, scrolling. A UITextView, not a Text: the Rust standard library's notices are 1.5 MB,
// more than SwiftUI's Text lays out quickly, and the text view finds the links in them.
struct LicenseView: UIViewRepresentable {
    let license: License

    func makeUIView(context: Context) -> UITextView {
        let text = UITextView()
        text.isEditable = false
        text.backgroundColor = .clear
        text.textColor = .label
        text.font = .preferredFont(forTextStyle: .body)
        text.adjustsFontForContentSizeCategory = true
        text.textContainerInset = UIEdgeInsets(top: 16, left: 16, bottom: 24, right: 16)
        text.dataDetectorTypes = .link
        let raw = try? String(contentsOfFile: license.path, encoding: .utf8)
        text.text = raw.map { (license.path as NSString).pathExtension == "html" ? sp_html_text($0) : $0 } ?? "This license can’t be read."
        return text
    }

    func updateUIView(_ view: UITextView, context: Context) {}
}

// The sheet's controller: it runs the drill once it's up, and hides the email when the sheet closes (Done,
// a swipe) or the start screen goes (a game starts).
final class SettingsHost: UIHostingController<SettingsView> {
    let settings: Settings
    var closed: (() -> Void)?

    init(settings: Settings) {
        self.settings = settings
        super.init(rootView: SettingsView(settings: settings))
    }

    @MainActor required dynamic init?(coder: NSCoder) { fatalError("not from a storyboard") }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // After this pass, so the navigation columns are ready for the drill's route.
        DispatchQueue.main.async { [settings] in settings.runDrill() }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController?.isBeingDismissed == true || presentingViewController == nil {
            settings.hideEmail()
            closed?()
        }
    }
}

@_cdecl("sp_settings_sheet")
public func settingsSheet(_ flavors: NSArray, _ drill: NSString?, _ closed: @escaping @convention(block) () -> Void) -> UIViewController {
    let settings = Settings(flavors: flavors.compactMap { $0 as? String }, drill: drill as String?)
    let host = SettingsHost(settings: settings)
    host.closed = closed
    settings.host = host
    Settings.shown = settings
    // Pinned Dark, as every launcher screen, so its stock controls suit the start screen.
    host.overrideUserInterfaceStyle = .dark
    if UIDevice.current.userInterfaceIdiom == .pad {
        host.modalPresentationStyle = .formSheet
        host.preferredContentSize = CGSize(width: 900, height: 760)
    }
    return host
}

@_cdecl("sp_settings_hide_email")
public func settingsHideEmail() { Settings.shown?.hideEmail() }
