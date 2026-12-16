import Foundation

/// Lyt was called Backlit while it was being built. On the first start under the new name, settings and saved files
/// are copied over from the old one, so nothing has to be set up again. The old copies are left where they were.
enum EarlierName {
    private static let oldID = "dev.backlit.mac"
    private static let oldPrefsKey = "backlit.prefs"

    static func importIfNeeded(prefsKey: String) {
        let defaults = UserDefaults.standard
        if defaults.data(forKey: prefsKey) == nil, let old = UserDefaults(suiteName: oldID)?.data(forKey: oldPrefsKey) {
            defaults.set(old, forKey: prefsKey)
        }
        let fm = FileManager.default
        let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let from = support.appending(path: oldID), to = support.appending(path: Bundle.main.bundleIdentifier ?? "io.github.tsk78.lyt")
        if fm.fileExists(atPath: from.path), !fm.fileExists(atPath: to.path) {
            try? fm.copyItem(at: from, to: to)
        }
    }
}
