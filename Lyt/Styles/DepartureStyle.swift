import LytCore
import SwiftUI

/// The departure-board style: the song on a split-flap board. The top row is the line being sung ("boarding"); its
/// letters flap round to their place word by word as they're sung. Below it, the lines to come, each with its time in
/// the song, a platform (which sung section it's in) and a status. An instrumental gap shows as a delay. When a line is
/// done the board moves up and every changed letter flaps over to its new one.
struct DepartureStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    private var size: CGFloat { base * 0.36 }
    private var cell: CGSize { CGSize(width: size * 0.78, height: size * 1.32) }
    private var gap: CGFloat { size * 0.08 }
    private let rows = 8

    /// Worked out once per song: each line's platform (its sung section, from 1).
    @MainActor private static var cached: (lines: [LyricLine], platforms: [Int])?
    private var platforms: [Int] {
        if let c = Self.cached, c.lines == lines { return c.platforms }
        // a gap before the first sung line (an intro) doesn't start a new platform
        var out: [Int] = [], n = 1, wasGap = false, sang = false
        for l in lines {
            if l.text.isEmpty { wasGap = sang } else { if wasGap { n += 1 }; wasGap = false; sang = true }
            out.append(n)
        }
        Self.cached = (lines, out)
        return out
    }

    var body: some View {
        GeometryReader { geo in
            let kind = layout
            Group {
                switch kind {
                case .board:
                    panel(full(width: min(geo.size.width * 0.86, size * 60)))
                case .hanging:
                    // hung from the ceiling on two rods, seen from below
                    VStack(spacing: 0) {
                        HStack {
                            Spacer()
                            Rectangle().fill(Color(white: 0.25)).frame(width: size * 0.18)
                            Spacer()
                            Rectangle().fill(Color(white: 0.25)).frame(width: size * 0.18)
                            Spacer()
                        }
                        .frame(height: geo.size.height * 0.12)
                        panel(full(width: min(geo.size.width * 0.74, size * 52), rows: 5))
                            .rotation3DEffect(.degrees(14), axis: (x: 1, y: 0, z: 0), anchor: .top, perspective: 0.5)
                    }
                    .frame(maxHeight: .infinity, alignment: .top)
                case .gate:
                    HStack(alignment: .top, spacing: size * 1.2) {
                        panel(gate(width: min(geo.size.width * 0.34, size * 20)))
                        panel(upcoming(width: min(geo.size.width * 0.46, size * 32)))
                    }
                }
            }
            .id(kind)
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.easeInOut(duration: 0.7), value: kind)
        }
    }

    /// This section's board: the full board in the middle, the board hanging from the ceiling, or a gate sign with the
    /// line being sung in big letters beside a smaller board of the lines to come.
    private enum Layout: Int { case board, hanging, gate }
    private var layout: Layout { Layout(rawValue: SectionLayout.pick(lines, index: index, salt: 43, of: 3))! }

    private func panel(_ content: some View) -> some View {
        content
            .padding(size * 0.9)
            .background(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).fill(Color(white: 0.055)))
            .overlay(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).strokeBorder(Color.white.opacity(0.08)))
            .shadow(color: .black.opacity(0.4), radius: size, y: size * 0.4)
    }

    private func columns(_ usable: CGFloat) -> Int { max(16, Int(usable / (cell.width + gap))) }

    private func full(width usable: CGFloat, rows: Int = 6) -> some View {
        // time (5), destination, platform (2), status (8), with a blank column between each
        let dest = max(8, columns(usable) - 5 - 2 - 8 - 3)
        return VStack(alignment: .leading, spacing: size * 0.5) {
            header(dest: dest)
            ForEach(Array(board(dest: dest).prefix(rows).enumerated()), id: \.offset) { r, row in
                HStack(spacing: gap) {
                    flaps(row.time, 5)
                    blank
                    flaps(row.text, dest)
                    blank
                    flaps(row.platform, 2)
                    blank
                    flaps(row.status, 8, tint: row.now)
                }
                .opacity(r == 0 ? 1 : max(0.45, 0.92 - Double(r) * 0.09))
                .pickable(row.line, r == 0 ? onPick : nil)
            }
        }
    }

    /// The gate sign: the platform, then the line being sung in big flaps, a few rows of it.
    private func gate(width: CGFloat) -> some View {
        let big = size * 1.6
        let bigCell = CGSize(width: big * 0.78, height: big * 1.32)
        let n = max(6, Int(width / (bigCell.width + gap)))
        let l = lines.indices.contains(index) ? lines[index] : nil
        let text: [String] = {
            guard let l, !l.text.isEmpty else { return ["DELAYED"] }
            let words = (l.words.isEmpty ? [l.text] : l.words.map(\.text)).map { $0.trimmingCharacters(in: .whitespaces).uppercased() }
            let shown = words.enumerated().map { $0.offset < sung ? $0.element : String(repeating: " ", count: $0.element.count) }
            return Self.wrap(shown, width: n)
        }()
        return VStack(alignment: .leading, spacing: size * 0.4) {
            HStack {
                label("GATE", 4)
                Spacer()
                Text(lines.indices.contains(index) ? String(platforms[index]) : "")
                    .font(.system(size: size * 1.4, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color(rgb: colors.highlight))
            }
            label(text == ["DELAYED"] ? "INSTRUMENTAL" : "NOW BOARDING", 12)
            ForEach(Array(text.prefix(4).enumerated()), id: \.offset) { _, row in
                flaps(row, n, size: big, cell: bigCell)
            }
        }
        .frame(width: CGFloat(n) * (bigCell.width + gap), alignment: .leading)
        .pickable(index, onPick)
    }

    /// The lines to come: time and destination only.
    private func upcoming(width usable: CGFloat) -> some View {
        let dest = max(8, columns(usable) - 5 - 1)
        let rows = board(dest: dest).filter { !$0.now }
        return VStack(alignment: .leading, spacing: size * 0.5) {
            HStack(spacing: gap) { label("TIME", 5); label("", 1); label("LATER", dest) }
            ForEach(Array(rows.prefix(6).enumerated()), id: \.offset) { r, row in
                HStack(spacing: gap) {
                    flaps(row.time, 5)
                    blank
                    flaps(row.text, dest)
                }
                .opacity(max(0.45, 0.92 - Double(r) * 0.09))
            }
        }
    }

    private struct Row { var time: String, text: String, platform: String, status: String, now: Bool, line: Int }

    /// The line being sung and the lines to come. A line too long for the board carries on in the row below.
    private func board(dest: Int) -> [Row] {
        guard !lines.isEmpty else { return [] }
        var out: [Row] = []
        var i = max(0, index)
        var first = true
        while i < lines.count, out.count < rows {
            let l = lines[i]
            let time = Self.clock(l.t)
            let platform = String(format: "%2d", platforms[i])
            if l.text.isEmpty {
                // a gap: the board says so only while it's on, then skips it
                if first { out.append(Row(time: time, text: "INSTRUMENTAL", platform: platform, status: "DELAYED", now: true, line: i)) }
            } else {
                // the line being sung shows its words as they're sung; lines to come show in full
                let words = (l.words.isEmpty ? [l.text] : l.words.map(\.text)).map { $0.trimmingCharacters(in: .whitespaces).uppercased() }
                let shown = first ? words.enumerated().map { $0.offset < sung ? $0.element : String(repeating: " ", count: $0.element.count) } : words
                let parts = Self.wrap(shown, width: dest)
                for (p, part) in parts.prefix(first ? 2 : 1).enumerated() where out.count < rows {
                    let status = first ? (p == 0 ? "BOARDING" : "") : (out.count == 1 || out.allSatisfy(\.now) ? "NEXT" : "ON TIME")
                    out.append(Row(time: p == 0 ? time : "", text: part, platform: p == 0 ? platform : "", status: status, now: first, line: i))
                }
            }
            first = false
            i += 1
        }
        while out.count < rows { out.append(Row(time: "", text: "", platform: "", status: "", now: false, line: -1)) }
        return out
    }

    /// Words into board rows of `width` letters, keeping words whole (a word longer than a row is cut).
    static func wrap(_ words: [String], width: Int) -> [String] {
        var rows: [String] = [], row = ""
        for w in words {
            let word = String(w.prefix(width))
            if row.isEmpty { row = word } else if row.count + 1 + word.count <= width { row += " " + word } else { rows.append(row); row = word }
        }
        rows.append(row)
        return rows
    }

    static func clock(_ t: Double) -> String {
        let s = max(0, Int(t))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    private func header(dest: Int) -> some View {
        HStack(spacing: gap) {
            label("TIME", 5); label("", 1); label("DESTINATION", dest); label("", 1); label("PL", 2); label("", 1); label("STATUS", 8)
        }
    }

    private func label(_ s: String, _ n: Int) -> some View {
        Text(s)
            .font(.system(size: size * 0.5, weight: .semibold))
            .tracking(size * 0.08)
            .foregroundStyle(Color(rgb: colors.highlight).opacity(0.85))
            .frame(width: CGFloat(n) * cell.width + CGFloat(max(0, n - 1)) * gap, alignment: .leading)
    }

    private var blank: some View { Color.clear.frame(width: cell.width, height: cell.height) }

    private func flaps(_ s: String, _ n: Int, tint: Bool = false, size: CGFloat? = nil, cell: CGSize? = nil) -> some View {
        let size = size ?? self.size, cell = cell ?? self.cell
        let chars = Array(s.padding(toLength: n, withPad: " ", startingAt: 0).prefix(n))
        return HStack(spacing: gap) {
            ForEach(0..<n, id: \.self) { k in
                Flap(char: chars[k], size: size, cell: cell,
                     ink: Color(rgb: tint ? colors.highlight : colors.text))
            }
        }
    }
}

/// One split-flap letter: when it changes, it flaps through a few letters on the way to the new one.
private struct Flap: View {
    let char: Character
    let size: CGFloat
    let cell: CGSize
    let ink: Color

    @State private var shown: Character = " "
    @State private var flip = false

    private static let wheel = Array(" ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789'.,!?-:")

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.1, style: .continuous).fill(Color(white: 0.11))
            Text(String(shown))
                .font(.system(size: size, weight: .semibold, design: .monospaced))
                .foregroundStyle(ink)
                .scaleEffect(y: flip ? 0.55 : 1, anchor: .center)
            // the split across the middle
            Rectangle().fill(Color.black.opacity(0.7)).frame(height: max(1, size * 0.05))
        }
        .frame(width: cell.width, height: cell.height)
        .task(id: char) {
            guard shown != char else { flip = false; return }
            // a few letters on the way, each a quick flap
            let steps = shown == " " && char == " " ? 0 : Int.random(in: 2...5)
            for _ in 0..<steps {
                flip = true
                try? await Task.sleep(for: .milliseconds(28))
                // a newer letter has taken over: leave the cell to it
                if Task.isCancelled { flip = false; return }
                shown = Self.wheel.randomElement() ?? " "
                flip = false
                try? await Task.sleep(for: .milliseconds(34))
                if Task.isCancelled { return }
            }
            shown = char
        }
    }
}
