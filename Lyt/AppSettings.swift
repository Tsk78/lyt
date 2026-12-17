import AppKit
import LytCore
import Observation

/// The live settings. Every change is saved straight away.
@MainActor
@Observable
final class AppSettings {
    private static let key = "lyt.prefs"

    var prefs: Prefs {
        didSet {
            guard prefs != oldValue else { return }
            if !DemoSong.on, let data = try? JSONEncoder().encode(prefs) { UserDefaults.standard.set(data, forKey: Self.key) }
            if prefs.showInDock != oldValue.showInDock { applyDockPolicy() }
        }
    }

    init() {
        // the demo starts from the defaults and saves nothing, so trying it never changes your own settings
        if DemoSong.on {
            var p = Prefs()
            if let s = ProcessInfo.processInfo.environment["LYT_DEMO_STYLE"].flatMap(LyricStyle.init(rawValue:)) { p.lyrics.style = s }
            if let m = ProcessInfo.processInfo.environment["LYT_DEMO_MOTION"].flatMap(AnimationMode.init(rawValue:)) { p.motion = m }
            if let t = ProcessInfo.processInfo.environment["LYT_DEMO_SHELF"].flatMap(TurntableShelf.init(rawValue:)) { p.turntable.shelf = t }
            prefs = p
            return
        }
        EarlierName.importIfNeeded(prefsKey: Self.key)
        if let data = UserDefaults.standard.data(forKey: Self.key), let p = try? JSONDecoder().decode(Prefs.self, from: data) {
            prefs = p
        } else {
            prefs = Prefs()
        }
    }

    /// The two colours the light uses: the cover's, unless overridden or there's no cover.
    func glowColors(album: (primary: RGB, secondary: RGB)?) -> (primary: RGB, secondary: RGB) {
        if !prefs.overrideAlbumColor, let album { return album }
        return (prefs.primary.rgb, prefs.secondary.rgb)
    }

    func applyDockPolicy() {
        NSApp.setActivationPolicy(prefs.showInDock ? .regular : .accessory)
    }
}
