import LytCore
import SwiftUI

/// The ink style: one word at a time, very large, for slow songs. Each sung word is written in from the left behind a
/// soft brush edge, coming into focus as it goes. When the next word lands, the last one soaks into the page: it
/// blurs, spreads a little and fades to a faint stain off to one side, and a few stains build up behind the word being
/// sung before they're gone. Instrumental gaps leave only the stains, fading.
struct InkStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    private var size: CGFloat { base * 3 }
    private let stains = 4

    private struct Word: Hashable { let line: Int, word: Int, text: String, t: Double, next: Double }

    var body: some View {
        GeometryReader { geo in
            let page = layout
            ZStack {
                ForEach(Array(recent.enumerated()), id: \.element) { age, w in
                    InkWord(text: w.text, age: age, size: size * page.scale, font: font, colors: colors,
                            write: min(0.45, max(0.12, (w.next - w.t) * 0.6)),
                            drift: drift(w, age: age, page: page, in: geo.size))
                        .frame(width: geo.size.width * page.width)
                        .offset(spot(w, page: page, in: geo.size))
                        .pickable(w.line, age == 0 ? onPick : nil)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.easeInOut(duration: 0.9), value: page.kind)
        }
    }

    /// The word being sung first, then the few before it (across lines), as long as the singing hasn't stopped.
    private var recent: [Word] {
        guard lines.indices.contains(index) else { return [] }
        var out: [Word] = []
        var i = index, j = sung - 1
        while i >= 0, out.count < stains + 1 {
            let l = lines[i]
            if l.text.isEmpty {
                // a gap: the word being sung is the gap itself; the stains before it stay, fading
                if i == index { out.append(Word(line: i, word: -1, text: "", t: l.t, next: l.t)) }
                i -= 1; j = i >= 0 ? lines[i].words.count - 1 : -1
                continue
            }
            let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
            if j >= words.count { j = words.count - 1 }
            while j >= 0, out.count < stains + 1 {
                let next = j + 1 < words.count ? words[j + 1].t : (i + 1 < lines.count ? lines[i + 1].t : words[j].t + 1)
                out.append(Word(line: i, word: j, text: words[j].text.trimmingCharacters(in: .whitespaces), t: words[j].t, next: next))
                j -= 1
            }
            i -= 1
            j = i >= 0 ? Int.max : -1
        }
        return out
    }

    /// How this section's page is laid out.
    private enum Kind: Int { case centre, wander, trail, column }
    private struct Page: Equatable { let kind: Kind; let scale: CGFloat; let width: CGFloat }

    /// - centre: every word in the middle, the stains scattered round it.
    /// - wander: each line written in its own place on the page, smaller.
    /// - trail: the words step across the page and the stains are left behind them in a line, like a sentence.
    /// - column: the words come down a narrow column on one side, the stains rising above.
    private var layout: Page {
        switch Kind(rawValue: SectionLayout.pick(lines, index: index, salt: 41, of: 4))! {
        case .centre: Page(kind: .centre, scale: 1, width: 0.9)
        case .wander: Page(kind: .wander, scale: 0.72, width: 0.5)
        case .trail: Page(kind: .trail, scale: 0.78, width: 0.6)
        case .column: Page(kind: .column, scale: 0.66, width: 0.42)
        }
    }

    private func hash(_ w: Word, _ salt: Int) -> (Double, Double) {
        var h = Hasher()
        h.combine(w.line); h.combine(w.word); h.combine(salt)
        let v = UInt64(bitPattern: Int64(h.finalize()))
        return (Double(v & 0xFFFF) / 65535, Double((v >> 16) & 0xFFFF) / 65535)
    }

    /// Where a word is written.
    private func spot(_ w: Word, page: Page, in s: CGSize) -> CGSize {
        switch page.kind {
        case .centre: return .zero
        case .wander:
            // one of six places, per line, never the one before
            let spots: [CGSize] = [.init(width: -0.24, height: -0.2), .init(width: 0.22, height: -0.16), .init(width: -0.2, height: 0.18),
                                   .init(width: 0.24, height: 0.2), .init(width: 0, height: -0.26), .init(width: 0.05, height: 0.24)]
            var k = abs(w.line &* 7919) % spots.count
            if k == abs((w.line - 1) &* 7919) % spots.count { k = (k + 1) % spots.count }
            return CGSize(width: spots[k].width * s.width, height: spots[k].height * s.height)
        case .trail: return CGSize(width: s.width * 0.14, height: s.height * 0.06)
        case .column: return CGSize(width: s.width * 0.26, height: s.height * 0.12)
        }
    }

    /// Where a word's stain settles, measured from where it was written; the same place every time for the same word.
    private func drift(_ w: Word, age: Int, page: Page, in s: CGSize) -> CGSize {
        let (a, b) = hash(w, 0)
        let k = CGFloat(age)
        switch page.kind {
        case .centre, .wander:
            return CGSize(width: (a - 0.5) * s.width * 0.5, height: (b - 0.5) * s.height * 0.5)
        case .trail:
            return CGSize(width: -k * s.width * 0.17, height: -k * s.height * 0.04 + (b - 0.5) * s.height * 0.05)
        case .column:
            return CGSize(width: (a - 0.5) * s.width * 0.05, height: -k * s.height * 0.13)
        }
    }
}

/// One word in ink: written in when it arrives, then soaking away as it ages.
private struct InkWord: View {
    let text: String
    /// 0 for the word being sung; older words are stains.
    let age: Int
    let size: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// How long it takes to write.
    let write: Double
    let drift: CGSize

    @State private var written = false

    var body: some View {
        let stain = age > 0
        Text(text)
            .font(LyricType.font(font, size: stain ? size * 0.7 : size))
            .foregroundStyle(Color(rgb: stain ? colors.highlight : colors.text))
            .lineLimit(1)
            .minimumScaleFactor(0.25)
            // the brush: a soft edge sweeping left to right
            .mask(alignment: .leading) {
                GeometryReader { g in
                    LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.82), .init(color: .clear, location: 1)],
                                   startPoint: .leading, endPoint: .trailing)
                        .frame(width: g.size.width * 1.25)
                        .offset(x: written ? 0 : -g.size.width * 1.25)
                }
            }
            // soaking in: it dims at once, so the new word reads alone, then spreads and drifts off slowly
            .opacity(stain ? max(0, 0.2 - 0.05 * Double(age - 1)) : 1)
            .animation(.easeOut(duration: 0.18), value: age)
            .blur(radius: stain ? size * 0.09 * CGFloat(min(age, 3)) : (written ? 0 : size * 0.05))
            .scaleEffect(stain ? 1 + 0.05 * CGFloat(age) : 1)
            .offset(stain ? drift : .zero)
            .animation(.easeOut(duration: 1.2), value: age)
            .onAppear { withAnimation(.easeOut(duration: write)) { written = true } }
    }
}
