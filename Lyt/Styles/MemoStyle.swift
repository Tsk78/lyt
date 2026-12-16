import LytCore
import SwiftUI

/// The voice-memo style: the song as a recording being made. A waveform scrolls in from the right to a red playhead,
/// with a running clock above it, and under it a live transcript: the words appear as they're heard, the line being
/// sung at the bottom and the lines before it above, fading. The waveform follows the Mac's sound when the light is
/// already listening to it (Music Sync or Lyrics); otherwise each sung word makes a burst, so it still moves with
/// the singing. It never starts listening on its own.
struct MemoStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// The Mac's sound, when it's already being heard; nil otherwise.
    let level: (() -> Double)?
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    @State private var tape = Tape()
    /// When the last word was heard, and its time in the song: the clock runs on from there.
    @State private var heard = (at: Date.distantPast, t: 0.0)

    private var size: CGFloat { base * 0.5 }
    private let red = Color(red: 1, green: 0.27, blue: 0.23)

    var body: some View {
        GeometryReader { geo in
            let kind = layout
            let width = kind == .library ? min(geo.size.width * 0.56, size * 24) : min(geo.size.width * 0.8, size * 32)
            HStack(alignment: .center, spacing: size * 1.4) {
                if kind == .library {
                    library(height: geo.size.height * 0.72)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                VStack(spacing: size * 0.9) {
                    if kind == .transcriptFirst { transcript(width: width, big: true) }
                    TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
                        VStack(spacing: size * 0.5) {
                            if kind != .transcriptFirst { clockRow(ctx.date) }
                            wave(at: ctx.date, width: width, height: kind == .transcriptFirst ? size * 2 : size * 3.4)
                            if kind == .transcriptFirst { clockRow(ctx.date) }
                        }
                    }
                    if kind != .transcriptFirst { transcript(width: width, big: false) }
                }
                .frame(width: width)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.spring(duration: 0.8, bounce: 0.05), value: kind)
        }
        .onChange(of: sung) { mark() }
        .onChange(of: index) { mark() }
    }

    /// This section's layout: the recorder as it was, the transcript big over a thin waveform, or the recorder beside
    /// the list of recordings, one per section of the song so far.
    private enum Layout: Int { case recorder, transcriptFirst, library }
    private var layout: Layout { Layout(rawValue: SectionLayout.pick(lines, index: index, salt: 42, of: 3))! }

    private func clockRow(_ date: Date) -> some View {
        HStack(spacing: size * 0.35) {
            Circle().fill(red).frame(width: size * 0.32, height: size * 0.32)
                .opacity(Int(date.timeIntervalSinceReferenceDate * 1.6) % 2 == 0 ? 1 : 0.35)
            Text(clock(at: date))
                .font(.system(size: size * 0.9, weight: .light).monospacedDigit())
                .foregroundStyle(Color(rgb: colors.text))
        }
    }

    /// The recordings so far: one per section, named by its first line, with its length; the one being made at the
    /// bottom, red.
    private func library(height: CGFloat) -> some View {
        var sections: [(first: Int, start: Double, end: Double)] = []
        var open: (Int, Double)? = nil
        let upto = min(index, lines.count - 1)
        if upto >= 0 {
            for i in 0...upto {
                if lines[i].text.isEmpty {
                    if let o = open { sections.append((o.0, o.1, lines[i].t)); open = nil }
                } else if open == nil { open = (i, lines[i].t) }
            }
        }
        let live = open
        let past = Array(sections.suffix(4))
        func len(_ d: Double) -> String { String(format: "%d:%02d", Int(d) / 60, Int(d) % 60) }
        return VStack(alignment: .leading, spacing: 0) {
            Text("All Recordings")
                .font(.system(size: size * 0.75, weight: .bold))
                .foregroundStyle(Color(rgb: colors.text))
                .padding(.bottom, size * 0.6)
            ForEach(Array(past.enumerated()), id: \.offset) { k, sec in
                VStack(alignment: .leading, spacing: size * 0.12) {
                    Text(lines[sec.first].text).lineLimit(1)
                        .font(.system(size: size * 0.55, weight: .semibold))
                        .foregroundStyle(Color(rgb: colors.text).opacity(0.85))
                    HStack {
                        Text("Take \(sections.count - past.count + k + 1)")
                        Spacer()
                        Text(len(sec.end - sec.start)).monospacedDigit()
                    }
                    .font(.system(size: size * 0.42))
                    .foregroundStyle(Color(rgb: colors.secondary))
                }
                .padding(.vertical, size * 0.35)
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            }
            if let live {
                HStack(spacing: size * 0.3) {
                    Circle().fill(red).frame(width: size * 0.26, height: size * 0.26)
                    Text(lines[live.0].text).lineLimit(1)
                        .font(.system(size: size * 0.55, weight: .semibold))
                        .foregroundStyle(red)
                }
                .padding(.vertical, size * 0.35)
            }
            Spacer(minLength: 0)
        }
        .frame(width: size * 10, height: height, alignment: .topLeading)
        .padding(size * 0.7)
        .background(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).fill(Color.white.opacity(0.05)))
    }

    // MARK: - the clock

    /// A word (or line) was just heard: note when, so the clock and the bursts run from it.
    private func mark() {
        guard lines.indices.contains(index) else { return }
        let l = lines[index]
        let t = sung > 0 && sung <= l.words.count ? l.words[sung - 1].t : l.t
        heard = (Date(), t)
        if level == nil, sung > 0 { tape.burst(at: Date()) }
    }

    private func clock(at date: Date) -> String {
        let t = heard.at == .distantPast ? (lines.indices.contains(index) ? lines[index].t : 0) : heard.t + date.timeIntervalSince(heard.at)
        let s = max(0, t)
        return String(format: "%02d:%02d.%02d", Int(s) / 60, Int(s) % 60, Int((s * 100).truncatingRemainder(dividingBy: 100)))
    }

    // MARK: - the waveform

    private func wave(at date: Date, width: CGFloat, height: CGFloat) -> some View {
        tape.advance(to: date, level: level, singing: lines.indices.contains(index) && !lines[index].text.isEmpty)
        let samples = tape.samples
        return Canvas { ctx, s in
            let bar = max(2, size * 0.1), step = bar * 1.9
            let mid = s.height / 2, head = s.width * 0.62
            // bars already recorded run left from the playhead; the newest is at the playhead
            let count = Int(head / step)
            for k in 0..<min(count, samples.count) {
                let v = samples[samples.count - 1 - k]
                let h = max(bar, CGFloat(v) * (s.height * 0.9))
                let x = head - CGFloat(k) * step - bar
                let fade = 1 - Double(k) / Double(count) * 0.6
                ctx.fill(Path(roundedRect: CGRect(x: x, y: mid - h / 2, width: bar, height: h), cornerRadius: bar / 2),
                         with: .color(Color(rgb: colors.text).opacity(0.85 * fade)))
            }
            // still to come: a faint dotted line
            var dots = Path()
            var x = head + step
            while x < s.width { dots.addEllipse(in: CGRect(x: x, y: mid - bar / 2, width: bar, height: bar)); x += step * 1.4 }
            ctx.fill(dots, with: .color(Color(rgb: colors.secondary).opacity(0.35)))
            // the playhead
            ctx.fill(Path(CGRect(x: head, y: 0, width: max(1.5, size * 0.06), height: s.height)), with: .color(red))
            ctx.fill(Path(ellipseIn: CGRect(x: head - size * 0.16, y: -size * 0.16, width: size * 0.38, height: size * 0.38)), with: .color(red))
        }
        .frame(width: width, height: height)
    }

    // MARK: - the transcript

    private func transcript(width: CGFloat, big: Bool) -> some View {
        VStack(alignment: .leading, spacing: size * 0.45) {
            ForEach(shown, id: \.self) { i in
                heardWords(i, scale: big ? 1.6 : 1)
                    .opacity(i == index ? 1 : max(0.25, 0.6 - Double(index - i) * 0.15))
                    .pickable(i, i == index ? onPick : nil)
                    .transition(.opacity)
            }
        }
        .frame(width: width, height: size * (big ? 8 : 5.5), alignment: .bottomLeading)
        .clipped()
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.45)],
                             startPoint: .top, endPoint: .bottom))
        .animation(.easeOut(duration: 0.35), value: index)
    }

    /// The sung lines so far, the current one last.
    private var shown: [Int] {
        guard index >= 0, !lines.isEmpty else { return [] }
        let hi = min(index, lines.count - 1)
        return (max(0, hi - 3)...hi).filter { !lines[$0].text.isEmpty }
    }

    /// A line as far as it's been heard: words not sung yet aren't there at all.
    private func heardWords(_ i: Int, scale: CGFloat) -> some View {
        let l = lines[i]
        let words = (l.words.isEmpty ? [l.text] : l.words.map(\.text)).map { $0.trimmingCharacters(in: .whitespaces) }
        let n = i == index ? min(sung, words.count) : words.count
        return FlowLeft(spacing: size * 0.28, lineSpacing: size * 0.2) {
            ForEach(Array(words.prefix(n).enumerated()), id: \.offset) { _, w in
                Text(w)
                    .font(LyricType.font(font, size: size * 0.85 * scale))
                    .foregroundStyle(Color(rgb: i == index ? colors.text : colors.secondary))
                    .transition(.opacity.combined(with: .offset(y: size * 0.2)))
            }
        }
        .animation(.easeOut(duration: 0.2), value: n)
    }
}

/// The waveform's recent levels, kept outside SwiftUI's state so sampling it doesn't redraw the view.
@MainActor
private final class Tape {
    private(set) var samples: [Double] = []
    private var last = Date.distantPast
    private var bursts: [Date] = []

    func burst(at date: Date) {
        bursts.append(date)
        if bursts.count > 8 { bursts.removeFirst() }
    }

    /// One sample every 1/24 s: the Mac's sound if it's being heard, else the bursts from the words.
    func advance(to date: Date, level: (() -> Double)?, singing: Bool) {
        guard date.timeIntervalSince(last) >= 1 / 24 else { return }
        last = date
        var v: Double
        if let level {
            v = min(1, level() * 1.1)
        } else {
            let since = bursts.map { date.timeIntervalSince($0) }.filter { $0 >= 0 }.min() ?? 9
            v = (singing ? 0.12 : 0.04) + 0.85 * exp(-since / 0.22)
        }
        v *= Double.random(in: 0.65...1)
        samples.append(max(0.03, v))
        if samples.count > 400 { samples.removeFirst(samples.count - 400) }
    }
}
