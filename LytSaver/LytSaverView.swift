import AppKit
import LytCore
import ScreenSaver
import SwiftUI

/// The Lyt screen saver: the playing song's cover filling the screen, blurred and drifting, the cover itself,
/// title, the line being sung, and a clock. Lyt writes the song to a folder (`SaverFeed`); this only reads it,
/// since Apple's screen saver host can't ask Spotify or Music anything. Any key or click ends a screen saver, so
/// there are no controls.
@objc(LytSaverView)
final class LytSaverView: ScreenSaverView {
    private let model = SaverModel()
    private var host: NSHostingView<SaverScene>?

    override init?(frame: NSRect, isPreview: Bool) {
        super.init(frame: frame, isPreview: isPreview)
        animationTimeInterval = 1
        let h = NSHostingView(rootView: SaverScene(model: model, small: isPreview))
        h.frame = bounds
        h.autoresizingMask = [.width, .height]
        addSubview(h)
        host = h
        // macOS keeps the screen saver host running after the saver ends; leave with it, or it keeps drawing unseen
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screensaver.willstop"), object: nil, queue: .main) { _ in
            if !isPreview { exit(0) }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func startAnimation() { super.startAnimation(); model.read() }
    override func animateOneFrame() { model.read() }
    override var hasConfigureSheet: Bool { false }
    override var configureSheet: NSWindow? { nil }
}

/// The song as Lyt last wrote it; re-read once a second, cheaply (only when the file has changed).
@MainActor
@Observable
final class SaverModel {
    private(set) var feed: SaverFeed?
    private(set) var cover: NSImage?
    private var stamp: Date?
    private var coverID: String?
    private let folder: URL = {
        // the real home folder: inside the sandbox NSHomeDirectory() is a container
        let home = getpwuid(getuid()).map { String(cString: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return SaverFeed.folder(home: home)
    }()

    func read() {
        let file = folder.appendingPathComponent("now.json")
        let modified = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
        guard modified != stamp else { return }
        stamp = modified
        guard let data = try? Data(contentsOf: file), let f = try? JSONDecoder().decode(SaverFeed.self, from: data) else {
            feed = nil; return
        }
        feed = f
        if f.coverID != coverID {
            coverID = f.coverID
            cover = f.coverID == nil ? nil : NSImage(contentsOf: folder.appendingPathComponent("cover.jpg"))
        }
    }
}

struct SaverScene: View {
    let model: SaverModel
    let small: Bool
    @State private var drift = false

    var body: some View {
        GeometryReader { g in
            let s = g.size.width / 1600 // everything is laid out for a 1600-point-wide screen, then scaled
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let now = ctx.date
                let feed = model.feed.flatMap { $0.isStale(at: now) ? nil : $0 }
                ZStack {
                    Color.black
                    if let cover = model.cover, feed != nil {
                        Image(nsImage: cover).resizable().scaledToFill()
                            .frame(width: g.size.width, height: g.size.height)
                            .scaleEffect(drift ? 1.28 : 1.15)
                            .offset(x: drift ? 30 * s : -30 * s, y: drift ? -20 * s : 20 * s)
                            .blur(radius: 70 * s)
                            .overlay(Color.black.opacity(0.42))
                            .clipped()
                    } else {
                        LinearGradient(colors: [Color(white: 0.09), .black], startPoint: .top, endPoint: .bottom)
                    }
                    if let feed {
                        playing(feed, now: now, s: s)
                    } else {
                        clock(now, big: true, s: s)
                    }
                }
                .foregroundStyle(.white)
            }
        }
        .ignoresSafeArea()
        .onAppear { withAnimation(.easeInOut(duration: 40).repeatForever(autoreverses: true)) { drift = true } }
    }

    private func playing(_ f: SaverFeed, now: Date, s: CGFloat) -> some View {
        let line = f.line(at: now)
        return ZStack(alignment: .topTrailing) {
            HStack(spacing: 70 * s) {
                Group {
                    if let c = model.cover { Image(nsImage: c).resizable().scaledToFill() } else { Color.white.opacity(0.08) }
                }
                .frame(width: 460 * s, height: 460 * s)
                .clipShape(RoundedRectangle(cornerRadius: 18 * s))
                .shadow(color: .black.opacity(0.5), radius: 40 * s, y: 20 * s)
                VStack(alignment: .leading, spacing: 14 * s) {
                    Text(f.title).font(.system(size: 54 * s, weight: .bold)).lineLimit(2)
                    Text(f.artist).font(.system(size: 30 * s)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    ZStack(alignment: .topLeading) {
                        if let line {
                            Text(f.lines[line].text)
                                .font(.system(size: 40 * s, weight: .medium, design: .serif))
                                .lineLimit(3).fixedSize(horizontal: false, vertical: true)
                                .id(line).transition(.opacity)
                        }
                    }
                    .frame(height: 170 * s, alignment: .topLeading)
                    .padding(.top, 26 * s)
                    .animation(.easeInOut(duration: 0.6), value: line)
                    progress(f, now: now, s: s)
                }
                .frame(width: 720 * s, alignment: .leading)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            clock(now, big: false, s: s).padding(60 * s)
        }
    }

    private func progress(_ f: SaverFeed, now: Date, s: CGFloat) -> some View {
        let p = f.duration > 0 ? f.position(at: now) / f.duration : 0
        return Capsule().fill(.white.opacity(0.18)).frame(height: 5 * s)
            .overlay(alignment: .leading) {
                GeometryReader { g in Capsule().fill(.white.opacity(0.85)).frame(width: g.size.width * p) }
            }
            .frame(width: 520 * s)
    }

    private func clock(_ now: Date, big: Bool, s: CGFloat) -> some View {
        VStack(alignment: big ? .center : .trailing, spacing: 6 * s) {
            Text(now, format: .dateTime.hour().minute())
                .font(.system(size: (big ? 190 : 72) * s, weight: .thin, design: .rounded)).monospacedDigit()
            Text(now, format: .dateTime.weekday(.wide).day().month(.wide))
                .font(.system(size: (big ? 30 : 22) * s)).foregroundStyle(.white.opacity(0.7))
        }
    }
}
