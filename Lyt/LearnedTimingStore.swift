import LytCore
import Foundation

/// Timing learned from the audio and from clicks, per song, in Application Support/<bundle id>/learned-timing.json;
/// and how late this listener clicks, in click-lateness.json.
@MainActor
final class LearnedTimingStore {
    private var all: [String: LearnedTiming]
    private let url: URL
    private let latenessURL: URL

    /// How late this listener clicks a line after it starts.
    var lateness: ClickLateness {
        didSet { if let data = try? JSONEncoder().encode(lateness) { try? data.write(to: latenessURL, options: .atomic) } }
    }

    init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: Bundle.main.bundleIdentifier ?? "io.github.tsk78.lyt")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        url = dir.appending(path: "learned-timing.json")
        all = (try? JSONDecoder().decode([String: LearnedTiming].self, from: Data(contentsOf: url))) ?? [:]
        latenessURL = dir.appending(path: "click-lateness.json")
        lateness = (try? JSONDecoder().decode(ClickLateness.self, from: Data(contentsOf: latenessURL))) ?? ClickLateness()
    }

    subscript(song: String) -> LearnedTiming? {
        get { all[song] }
        set {
            all[song] = newValue
            if let data = try? JSONEncoder().encode(all) { try? data.write(to: url, options: .atomic) }
        }
    }

    var count: Int { all.count }

    func removeAll() {
        all = [:]
        try? FileManager.default.removeItem(at: url)
    }
}
