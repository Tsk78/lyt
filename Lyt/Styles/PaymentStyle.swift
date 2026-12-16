import LytCore
import SwiftUI

/// The payments style: each line is paid for with a card from a phone wallet, in our own design (no payment service's
/// name or look). A card comes up off the stack, the payment is confirmed while the line is sung, and the amount counts
/// up a word at a time with the line as its note. Lines differ in how they're paid: a face scan drawn in as the words
/// come, a double-click of the side button, holding the phone to a reader, a passcode filling in, or now and then a
/// card that's declined and swapped for another that goes through. The cards change too (verse, hook and a spare, each
/// with its own colours and number), and so does the way the next card arrives: up off the stack, flipped over, or
/// swiped in from the side. Paid lines go into the transactions list, each marked with how it was paid. The amounts
/// are made up from the words (a little per word, the same every time), never anything real.
struct PaymentStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    /// Worked out once per song, not on every word.
    @MainActor private static var cached: (lines: [LyricLine], plan: ThreadPlan)?
    private var plan: ThreadPlan {
        if let c = Self.cached, c.lines == lines { return c.plan }
        let p = ThreadPlan(lines: lines)
        Self.cached = (lines, p)
        return p
    }

    private var size: CGFloat { base * 0.55 }
    static let card = RGB(0.115, 0.12, 0.135)
    private var ink: Color { Color(rgb: colors.text) }
    private var dim: Color { Color(rgb: colors.secondary) }
    private var accent: Color { Color(rgb: colors.highlight) }
    private let green = Color(red: 0.3, green: 0.85, blue: 0.45)

    var body: some View {
        GeometryReader { geo in
            let s = geo.size
            let lay = arrangement
            let width = lay == .above ? min(s.width * 0.8, size * 36) : min(s.width * (lay == .alone ? 0.46 : 0.42), size * (lay == .alone ? 21 : 19))
            let listWidth = min(s.width * (lay == .above ? 0.6 : 0.36), size * (lay == .above ? 26 : 17))
            ZStack {
                sheet(width: width, wide: lay == .above)
                    .rotation3DEffect(.degrees(lay == .alone ? 6 : 0), axis: (x: 1, y: -0.4, z: 0), perspective: 0.6)
                    .position(lay.sheet(in: s))
                activity(rows: lay.rows)
                    .frame(width: listWidth)
                    .position(lay.list(in: s))
                    .opacity(lay.rows == 0 ? 0 : 1)
            }
            .frame(width: s.width, height: s.height)
            .animation(.spring(duration: 0.9, bounce: 0.08), value: lay)
        }
    }

    /// How the screen is laid out: it changes from section to section, and the parts move to their new places.
    private enum Arrangement: Equatable {
        case left, right, above, alone

        func sheet(in s: CGSize) -> CGPoint {
            switch self {
            case .left: CGPoint(x: s.width * 0.31, y: s.height * 0.5)
            case .right: CGPoint(x: s.width * 0.69, y: s.height * 0.5)
            case .above: CGPoint(x: s.width * 0.5, y: s.height * 0.36)
            case .alone: CGPoint(x: s.width * 0.5, y: s.height * 0.5)
            }
        }

        func list(in s: CGSize) -> CGPoint {
            switch self {
            case .left: CGPoint(x: s.width * 0.73, y: s.height * 0.5)
            case .right: CGPoint(x: s.width * 0.27, y: s.height * 0.5)
            case .above: CGPoint(x: s.width * 0.5, y: s.height * 0.8)
            case .alone: CGPoint(x: s.width * 0.5, y: s.height * 1.2)
            }
        }

        var rows: Int { switch self { case .left, .right: 5; case .above: 2; case .alone: 0 } }
    }

    private var arrangement: Arrangement {
        guard lines.indices.contains(index) else { return .left }
        // gaps keep the section before them
        let i = (0...index).last { !lines[$0].text.isEmpty } ?? index
        return [.left, .right, .above, .alone][roll(plan.section[i], 7, 4)]
    }

    // MARK: - choices

    private func roll(_ seed: Int, _ salt: UInt64, _ n: Int) -> Int {
        var x = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 &+ salt &* 0xBF58476D1CE4E5B9
        x ^= x >> 31; x &*= 0x94D049BB133111EB; x ^= x >> 29
        return Int(x % UInt64(max(1, n)))
    }

    private enum Auth: Int { case face, button, reader, passcode, declined }
    private enum Arrive: Int { case stack, flip, swipe }

    private func auth(_ i: Int) -> Auth {
        if plan.repeated[i] { return [.face, .reader, .button][roll(i, 1, 3)] }
        if roll(i, 2, 7) == 0 { return .declined }
        return Auth(rawValue: roll(i, 3, 4))!
    }

    private func arrive(_ i: Int) -> Arrive { Arrive(rawValue: roll(i, 4, 3))! }

    /// Which card pays: the hook has its own; verses use the everyday card, now and then the spare.
    private func cardKind(_ i: Int) -> Int {
        if plan.repeated[i] { return 1 }
        return roll(i, 5, 4) == 0 ? 2 : 0
    }

    // MARK: - the payment sheet

    @ViewBuilder private func sheet(width: CGFloat, wide: Bool) -> some View {
        if lines.indices.contains(index), !lines[index].text.isEmpty {
            payment(index, width: width, wide: wide)
                .id(index)
                .transition(arrival(index))
                .animation(.spring(duration: 0.55, bounce: 0.12), value: index)
        } else {
            VStack(spacing: size * 0.7) {
                ZStack {
                    ForEach(0..<3, id: \.self) { k in
                        cardFace(kind: 2 - k, last4: 4000 + k * 1111, label: ["Spare", "Hook", "Everyday"][k], width: width)
                            .offset(y: CGFloat(k) * size * 1.3)
                    }
                }
                .padding(.bottom, size * 2.6)
                Text("Wallet")
                    .font(.system(size: size * 0.8, weight: .semibold))
                    .foregroundStyle(dim)
            }
            .frame(width: width)
            .transition(.opacity)
        }
    }

    private func arrival(_ i: Int) -> AnyTransition {
        switch arrive(i) {
        case .stack: .asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .move(edge: .top).combined(with: .opacity))
        case .flip: .asymmetric(insertion: .modifier(active: Flip(angle: -90), identity: Flip(angle: 0)),
                                removal: .modifier(active: Flip(angle: 90), identity: Flip(angle: 0)))
        case .swipe: .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity))
        }
    }

    /// The payment being made. Upright: card over the details. Sideways (`wide`): card on the left, details beside it.
    private func payment(_ i: Int, width: CGFloat, wide: Bool) -> some View {
        let l = lines[i]
        let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
        let lit = min(sung, words.count)
        let p = Double(lit) / Double(max(1, words.count))
        let done = lit >= words.count
        let a = auth(i)
        // a declined card is swapped for the spare halfway through
        let swapped = a == .declined && p >= 0.5
        let kind = swapped ? (cardKind(i) + 1) % 3 : cardKind(i)
        let cardWidth = wide ? width * 0.44 : width
        let stack = ZStack {
            // the rest of the wallet, peeking out behind
            ForEach(1..<3, id: \.self) { k in
                RoundedRectangle(cornerRadius: cardWidth * 0.055, style: .continuous)
                    .fill(Color(rgb: Self.palette(kind: (kind + k) % 3, colors)[0]).opacity(0.5 - Double(k) * 0.15))
                    .frame(width: cardWidth * (1 - CGFloat(k) * 0.06), height: cardWidth / 1.586)
                    .offset(y: -CGFloat(k) * size * 0.55)
            }
            cardFace(kind: kind, last4: last4(i, kind: kind), label: ["Everyday", "Hook", "Spare"][kind], width: cardWidth)
                .id(kind)
                .transition(.asymmetric(insertion: .move(edge: .trailing), removal: .move(edge: .bottom).combined(with: .opacity)))
                .modifier(Shake(amount: a == .declined && p >= 0.3 && p < 0.5 ? 1 : 0))
                .animation(.spring(duration: 0.45), value: swapped)
        }
        .padding(.top, size * 1.1)
        let details = VStack(alignment: wide ? .leading : .center, spacing: size * 0.6) {
            confirm(a, p: p, done: done, swapped: swapped)
                .frame(height: size * 2.6)
            Text(Self.amount(Self.cents(l.text, words: lit)))
                .font(.system(size: size * 2.4, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ink)
                .contentTransition(.numericText())
                .animation(.snappy(duration: 0.25), value: lit)
            FlowLeft(spacing: size * 0.32, lineSpacing: size * 0.14) {
                ForEach(Array(words.enumerated()), id: \.offset) { j, w in
                    Text(w.text.trimmingCharacters(in: .whitespaces))
                        .font(LyricType.font(font, size: size * 1.05))
                        .fontWeight(.medium)
                        .foregroundStyle(ink.opacity(j < lit ? 1 : 0.3))
                        .animation(.easeOut(duration: 0.18), value: lit)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .pickable(i, onPick)
        }
        return Group {
            if wide {
                HStack(alignment: .center, spacing: size * 1.4) { stack; details }
            } else {
                VStack(spacing: size * 0.75) { stack; details }
            }
        }
        .frame(width: width)
    }

    // MARK: - confirming

    @ViewBuilder private func confirm(_ a: Auth, p: Double, done: Bool, swapped: Bool) -> some View {
        HStack(spacing: size * 0.6) {
            Group {
                if done {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: size * 1.8))
                        .foregroundStyle(green)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    switch a {
                    case .face: FaceScan(progress: p, color: ink, size: size * 2)
                    case .button: SideButton(color: ink, size: size * 2, paying: p > 0.15)
                    case .reader: Reader(color: ink, size: size * 2)
                    case .passcode: Passcode(filled: Int((p * 6).rounded(.down)), color: ink, size: size * 2)
                    case .declined:
                        if swapped { Reader(color: ink, size: size * 2) } else if p >= 0.3 {
                            Image(systemName: "xmark.circle.fill").font(.system(size: size * 1.8)).foregroundStyle(Color.red)
                        } else { Reader(color: ink, size: size * 2) }
                    }
                }
            }
            .frame(width: size * 2.2, height: size * 2.2)
            Text(caption(a, p: p, done: done, swapped: swapped))
                .font(.system(size: size * 0.8, weight: .medium))
                .foregroundStyle(a == .declined && p >= 0.3 && !swapped ? Color.red.opacity(0.9) : dim)
                .contentTransition(.opacity)
            Spacer(minLength: 0)
        }
        .animation(.spring(duration: 0.35, bounce: 0.3), value: done)
    }

    private func caption(_ a: Auth, p: Double, done: Bool, swapped: Bool) -> String {
        if done { return a == .declined ? "Paid with the spare card" : "Done" }
        switch a {
        case .face: return p < 0.2 ? "Look at your phone" : "Checking it's you"
        case .button: return p < 0.15 ? "Double-click to pay" : "Paying"
        case .reader: return "Hold near the reader"
        case .passcode: return "Enter passcode"
        case .declined: return swapped ? "Trying another card" : (p >= 0.3 ? "Declined" : "Hold near the reader")
        }
    }

    // MARK: - cards

    private static func palette(kind: Int, _ c: LyricColors) -> [RGB] {
        switch kind {
        case 0: [c.secondary.mix(RGB(0, 0, 0), 0.35), c.secondary.mix(RGB(0, 0, 0), 0.7)]
        case 1: [c.highlight, c.highlight.mix(RGB(0, 0, 0), 0.55)]
        default: [RGB(0.85, 0.83, 0.8), RGB(0.55, 0.53, 0.5)]
        }
    }

    private func last4(_ i: Int, kind: Int) -> Int { [4821, 3307, 9150][kind] }

    private func cardFace(kind: Int, last4: Int, label: String, width: CGFloat) -> some View {
        let pal = Self.palette(kind: kind, colors)
        let light = kind == 2
        let fg: Color = light ? .black.opacity(0.75) : .white.opacity(0.92)
        let h = width / 1.586
        return ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: width * 0.055, style: .continuous)
                .fill(LinearGradient(colors: pal.map { Color(rgb: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing))
            // a faint pattern so the card isn't flat
            Circle().stroke(fg.opacity(0.08), lineWidth: width * 0.03)
                .frame(width: width * 0.9).offset(x: width * 0.45, y: -h * 0.1)
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(label).font(.system(size: width * 0.055, weight: .semibold))
                    Spacer()
                    Image(systemName: "wave.3.right").font(.system(size: width * 0.05, weight: .semibold))
                }
                Spacer()
                RoundedRectangle(cornerRadius: width * 0.012)
                    .fill(LinearGradient(colors: [Color(red: 0.9, green: 0.8, blue: 0.55), Color(red: 0.7, green: 0.6, blue: 0.38)], startPoint: .top, endPoint: .bottom))
                    .frame(width: width * 0.12, height: width * 0.09)
                Spacer()
                HStack(alignment: .lastTextBaseline) {
                    Text(verbatim: "•••• \(last4)").font(.system(size: width * 0.055, weight: .medium, design: .monospaced))
                    Spacer()
                    Text("lyt").font(.system(size: width * 0.07, weight: .heavy, design: .rounded)).italic()
                }
            }
            .foregroundStyle(fg)
            .padding(width * 0.06)
        }
        .frame(width: width, height: h)
        .clipShape(RoundedRectangle(cornerRadius: width * 0.055, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: width * 0.055, style: .continuous).strokeBorder(.white.opacity(0.15)))
        .shadow(color: .black.opacity(0.45), radius: size * 0.8, y: size * 0.35)
    }

    // MARK: - transactions

    /// The sung lines before the current one, newest first.
    private var history: [Int] {
        guard index > 0 else { return [] }
        return (0..<min(index, lines.count)).reversed().filter { !lines[$0].text.isEmpty }.prefix(5).map { $0 }
    }

    private func activity(rows: Int) -> some View {
        let history = Array(self.history.prefix(max(1, rows)))
        return VStack(alignment: .leading, spacing: 0) {
            Text("Transactions")
                .font(.system(size: size * 0.85, weight: .semibold))
                .foregroundStyle(ink)
                .padding(.bottom, size * 0.5)
            ForEach(Array(history.enumerated()), id: \.element) { k, i in
                HStack(spacing: size * 0.55) {
                    RoundedRectangle(cornerRadius: size * 0.35, style: .continuous)
                        .fill(Color(rgb: Self.palette(kind: cardKind(i), colors)[0]).opacity(0.85))
                        .frame(width: size * 1.6, height: size * 1.6)
                        .overlay(Image(systemName: Self.icons[roll(i, 6, Self.icons.count)])
                            .font(.system(size: size * 0.75, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(lines[i].text)
                            .font(LyricType.font(font, size: size * 0.78))
                            .foregroundStyle(ink)
                            .lineLimit(1)
                        Text(how(i))
                            .font(.system(size: size * 0.6))
                            .foregroundStyle(dim)
                    }
                    Spacer(minLength: size * 0.5)
                    Text(Self.amount(Self.cents(lines[i].text, words: .max)))
                        .font(.system(size: size * 0.78, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(ink.opacity(0.85))
                }
                .padding(.vertical, size * 0.4)
                .opacity(1 - Double(k) * 0.16)
                .pickable(i, onPick)
                .transition(.move(edge: .top).combined(with: .opacity))
                if k < history.count - 1 { Rectangle().fill(.white.opacity(0.08)).frame(height: 1) }
            }
            if history.isEmpty {
                Text("No transactions yet")
                    .font(.system(size: size * 0.7))
                    .foregroundStyle(dim)
            }
        }
        .animation(.spring(duration: 0.45, bounce: 0.1), value: index)
    }

    private func how(_ i: Int) -> String {
        let way = switch auth(i) {
        case .face: "Face"
        case .button: "Side button"
        case .reader: "Contactless"
        case .passcode: "Passcode"
        case .declined: "Declined, then spare card"
        }
        return plan.repeated[i] ? "Recurring · \(way)" : way
    }

    static let icons = ["cup.and.saucer.fill", "cart.fill", "music.note", "tram.fill", "gift.fill", "fork.knife", "bag.fill", "ticket.fill"]

    /// A made-up amount for the first `words` words of a line: about a unit a word, with cents taken from the
    /// line's own words, so a line always "costs" the same, wherever it comes back in the song.
    static func cents(_ text: String, words: Int) -> Int {
        let parts = text.lowercased().split(separator: " ")
        return parts.prefix(max(0, words)).enumerated().reduce(0) { sum, w in
            // FNV-1a: stable across launches, unlike hashValue
            var h: UInt64 = 0xcbf2_9ce4_8422_2325
            for b in w.element.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
            return sum + 60 + Int((h &+ UInt64(w.offset)) % 140)
        }
    }

    static func amount(_ cents: Int) -> String {
        let code = Locale.current.currency?.identifier ?? "USD"
        return (Double(cents) / 100).formatted(.currency(code: code))
    }
}

// MARK: - confirming, drawn

/// A face scan in our own drawing: corner brackets, then a face drawn in as the line is sung.
private struct FaceScan: View {
    let progress: Double
    let color: Color
    let size: CGFloat

    var body: some View {
        ZStack {
            Canvas { c, s in
                let w = s.width, k = w * 0.28
                var corners = Path()
                for (x, y, dx, dy) in [(0.0, 0.0, 1.0, 1.0), (w, 0, -1, 1), (0, w, 1, -1), (w, w, -1, -1)] {
                    corners.move(to: CGPoint(x: x, y: y + dy * k)); corners.addLine(to: CGPoint(x: x, y: y))
                    corners.addLine(to: CGPoint(x: x + dx * k, y: y))
                }
                c.stroke(corners, with: .color(color.opacity(0.85)), style: StrokeStyle(lineWidth: w * 0.06, lineCap: .round))
            }
            Canvas { c, s in
                let w = s.width
                var face = Path()
                face.addEllipse(in: CGRect(x: w * 0.33, y: w * 0.35, width: w * 0.07, height: w * 0.1))
                face.addEllipse(in: CGRect(x: w * 0.6, y: w * 0.35, width: w * 0.07, height: w * 0.1))
                face.move(to: CGPoint(x: w * 0.5, y: w * 0.38)); face.addLine(to: CGPoint(x: w * 0.5, y: w * 0.55))
                face.addLine(to: CGPoint(x: w * 0.45, y: w * 0.55))
                face.move(to: CGPoint(x: w * 0.36, y: w * 0.66))
                face.addQuadCurve(to: CGPoint(x: w * 0.64, y: w * 0.66), control: CGPoint(x: w * 0.5, y: w * 0.78))
                c.stroke(face.trimmedPath(from: 0, to: max(0.05, progress)), with: .color(color),
                         style: StrokeStyle(lineWidth: w * 0.055, lineCap: .round, lineJoin: .round))
            }
            .animation(.easeOut(duration: 0.3), value: progress)
        }
        .frame(width: size, height: size)
    }
}

/// "Double-click": two pulses running out to the side, where the button is.
private struct SideButton: View {
    let color: Color
    let size: CGFloat
    let paying: Bool

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                if paying {
                    Circle().trim(from: 0, to: 0.75)
                        .stroke(color, style: StrokeStyle(lineWidth: size * 0.07, lineCap: .round))
                        .frame(width: size * 0.7, height: size * 0.7)
                        .rotationEffect(.degrees(t * 360))
                } else {
                    RoundedRectangle(cornerRadius: size * 0.05).fill(color.opacity(0.85))
                        .frame(width: size * 0.12, height: size * 0.5)
                        .offset(x: size * 0.4)
                    ForEach(0..<2, id: \.self) { k in
                        let ph = (t * 1.4 + Double(k) * 0.18).truncatingRemainder(dividingBy: 1)
                        Capsule().fill(color.opacity(ph < 0.5 ? 1 - ph * 2 : 0))
                            .frame(width: size * 0.25, height: size * 0.08)
                            .offset(x: size * (0.15 - CGFloat(ph) * 0.4))
                    }
                }
            }
            .frame(width: size, height: size)
        }
    }
}

/// Holding near a reader: waves going out from the phone.
private struct Reader: View {
    let color: Color
    let size: CGFloat

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            ZStack {
                ForEach(0..<3, id: \.self) { k in
                    let ph = (t * 0.9 + Double(k) / 3).truncatingRemainder(dividingBy: 1)
                    Circle().trim(from: 0.38, to: 0.62)
                        .stroke(color.opacity(1 - ph), style: StrokeStyle(lineWidth: size * 0.06, lineCap: .round))
                        .frame(width: size * (0.3 + CGFloat(ph) * 0.9), height: size * (0.3 + CGFloat(ph) * 0.9))
                        .rotationEffect(.degrees(180))
                }
                RoundedRectangle(cornerRadius: size * 0.06).stroke(color, lineWidth: size * 0.05)
                    .frame(width: size * 0.28, height: size * 0.48)
                    .offset(x: -size * 0.3)
            }
            .frame(width: size, height: size)
        }
    }
}

/// A passcode: six dots filling in.
private struct Passcode: View {
    let filled: Int
    let color: Color
    let size: CGFloat

    var body: some View {
        HStack(spacing: size * 0.08) {
            ForEach(0..<6, id: \.self) { k in
                Circle()
                    .fill(k < filled ? color : .clear)
                    .overlay(Circle().stroke(color.opacity(0.7), lineWidth: 1))
                    .frame(width: size * 0.16, height: size * 0.16)
            }
        }
        .frame(width: size, height: size)
        .animation(.easeOut(duration: 0.15), value: filled)
    }
}

private struct Flip: ViewModifier {
    let angle: Double
    func body(content: Content) -> some View {
        content.rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.5).opacity(abs(angle) > 80 ? 0 : 1)
    }
}

private struct Shake: GeometryEffect {
    var amount: CGFloat
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: sin(amount * .pi * 6) * 10, y: 0))
    }
}
