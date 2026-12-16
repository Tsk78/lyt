import LytCore
import SwiftUI

/// The search style: the song typed into a browser's address bar, and searched. The line being sung goes in as it's
/// sung, with the guesses dropping down over the page; when it's done, Return, the page loads, and each line gets a
/// different page: a list of results made from the song (sites, addresses and snippets of the lines to come), an
/// image search, an answer card, or a result that's clicked and opens as an article. The browser's size and side
/// change with the section.
///
/// The typing: the song typed into a search box. The line being sung types itself in a letter at a time
/// as its words are sung, now and then with a slip that's taken back, and the rest of it waits after the caret as a
/// grey guess, the way a search box finishes what you've started. Each line is changed a different way (see
/// `typeToward`). Under the box, the guesses: the whole line, then the lines to come. When a line is done it's taken and
/// moves up into the recent searches above the box, and the next one starts. Instrumental gaps leave the box empty
/// with its placeholder. The typing runs on its own small task.
struct AutocompleteStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil


    private var size: CGFloat { base * 0.5 }
    private var text: Color { Color(rgb: colors.text) }
    private var dim: Color { Color(rgb: colors.secondary) }

    var body: some View {
        GeometryReader { geo in
            let place = placement
            let width = min(geo.size.width * place.width, size * 40)
            let height = geo.size.height * 0.8
            VStack(spacing: 0) {
                toolbar
                ZStack(alignment: .top) {
                    page(width: width)
                        .frame(width: width, height: height - size * 3.2, alignment: .top)
                        .clipped()
                    // while a line is typed, the guesses drop down over the page
                    if typingLine {
                        dropdown
                            .padding(.horizontal, size * 3)
                            .transition(.opacity.combined(with: .offset(y: -size * 0.4)))
                    }
                    loadingBar
                }
                .frame(width: width, height: height - size * 3.2, alignment: .top)
            }
            .frame(width: width, height: height)
            .background(RoundedRectangle(cornerRadius: size * 0.7, style: .continuous).fill(Color(white: 0.07).opacity(0.92)))
            .overlay(RoundedRectangle(cornerRadius: size * 0.7, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
            .clipShape(RoundedRectangle(cornerRadius: size * 0.7, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: size, y: size * 0.4)
            .frame(width: geo.size.width, height: geo.size.height, alignment: place.align)
            .padding(.top, geo.size.height * 0.04)
            .animation(.spring(duration: 0.8, bounce: 0.06), value: place.width)
            .animation(.easeOut(duration: 0.2), value: typingLine)
        }
        .task(id: "\(index)/\(lineDone)") { if lineDone { await search() } }
    }

    /// The browser's size and place this section: wide in the middle, or narrower to one side.
    private var placement: (width: CGFloat, align: Alignment) {
        let gaps = (0..<max(0, min(index, lines.count))).filter { lines[$0].text.isEmpty }.count
        var x = UInt64(gaps) &* 0x9E3779B97F4A7C15 &+ 77
        x ^= x >> 31; x &*= 0x94D049BB133111EB; x ^= x >> 29
        return [(0.86, .center), (0.66, .leading), (0.66, .trailing), (0.76, .center)][Int(x % 4)]
    }

    // MARK: - the browser

    /// What the page area shows.
    private enum Page: Equatable {
        case start
        case results(Int)
        case images(Int)
        case answer(Int)
        case article(Int, Int)
    }

    @State private var page: Page = .start
    @State private var loading: Double? = nil
    @State private var hover: Int? = nil
    @State private var entered = false

    private var lineDone: Bool {
        guard let l = current, !l.text.isEmpty else { return false }
        return sung >= max(1, l.words.count)
    }

    private var typingLine: Bool {
        guard let l = current, !l.text.isEmpty else { return false }
        return !lineDone && !shown.isEmpty
    }

    /// The line's typed: Return, the page loads, and then, one way or another for each line, it's looked at.
    private func search() async {
        let i = index
        guard await waitMs(260) else { return }
        entered = true
        loading = 0
        withAnimation(.easeOut(duration: 0.5)) { loading = 0.85 }
        guard await waitMs(500) else { return }
        entered = false
        let kind = roll(30, 5)
        withAnimation(.easeOut(duration: 0.3)) {
            loading = nil
            page = kind == 3 ? .images(i) : (kind == 4 ? .answer(i) : .results(i))
        }
        // sometimes a result is opened
        guard kind < 2 else { return }
        guard await waitMs(700) else { return }
        let pick = roll(31, 3)
        hover = pick
        guard await waitMs(450) else { return }
        loading = 0
        withAnimation(.easeOut(duration: 0.4)) { loading = 0.9 }
        guard await waitMs(420) else { return }
        withAnimation(.spring(duration: 0.5, bounce: 0.05)) {
            loading = nil; hover = nil
            page = .article(i, pick)
        }
    }

    private func waitMs(_ ms: Int) async -> Bool {
        try? await Task.sleep(for: .milliseconds(ms))
        return !Task.isCancelled
    }

    private var toolbar: some View {
        HStack(spacing: size * 0.6) {
            HStack(spacing: size * 0.3) {
                ForEach(0..<3, id: \.self) { _ in Circle().fill(Color.white.opacity(0.18)).frame(width: size * 0.42, height: size * 0.42) }
            }
            Image(systemName: "chevron.left").foregroundStyle(dim.opacity(page == .start ? 0.3 : 0.8))
            Image(systemName: "chevron.right").foregroundStyle(dim.opacity(0.3))
            field
                .background(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).fill(Color.white.opacity(entered ? 0.16 : 0.08)))
                .overlay(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).strokeBorder(Color(rgb: colors.highlight).opacity(typingLine ? 0.6 : 0), lineWidth: 1.5))
        }
        .font(.system(size: size * 0.6, weight: .semibold))
        .padding(.horizontal, size * 0.7)
        .padding(.vertical, size * 0.5)
        .background(Color.white.opacity(0.04))
    }

    private var loadingBar: some View {
        GeometryReader { g in
            Rectangle().fill(Color(rgb: colors.highlight))
                .frame(width: g.size.width * (loading ?? 0), height: 2.5)
                .opacity(loading == nil ? 0 : 1)
        }
        .frame(height: 2.5)
        .allowsHitTesting(false)
    }

    private var dropdown: some View {
        VStack(alignment: .leading, spacing: 0) {
            suggestions
            if !taken.isEmpty {
                Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
                recent.padding(.vertical, size * 0.35)
            }
        }
        .background(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).fill(Color(white: 0.12).opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.5), radius: size * 0.6, y: size * 0.2)
        .padding(.top, size * 0.2)
    }

    // MARK: - pages

    @ViewBuilder private func page(width: CGFloat) -> some View {
        switch page {
        case .start: startPage.transition(.opacity)
        case .results(let i): results(i).id(i).transition(.opacity)
        case .images(let i): images(i, width: width).id(i).transition(.opacity)
        case .answer(let i): answer(i).id(i).transition(.opacity)
        case .article(let i, let k): article(i, result: k).id("a\(i)").transition(.move(edge: .trailing).combined(with: .opacity))
        }
    }

    private var startPage: some View {
        VStack(spacing: size * 0.8) {
            Spacer()
            Text("lyt").font(.system(size: size * 2.6, weight: .heavy, design: .rounded)).italic()
                .foregroundStyle(Color(rgb: colors.highlight))
            Text("Search the song").font(.system(size: size * 0.7)).foregroundStyle(dim)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }

    /// The text of line `i` and of the sung lines after it.
    private func after(_ i: Int, _ n: Int) -> [String] {
        Array(lines.indices.filter { $0 > i && !lines[$0].text.isEmpty }.prefix(n).map { lines[$0].text })
    }

    private func stable(_ s: String, _ salt: Int) -> Int {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325 &+ UInt64(salt)
        for b in s.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
        return Int(h % 1_000_000)
    }

    /// A made-up site for a result, from the line's words.
    private func site(_ text: String, _ k: Int) -> String {
        let w = text.lowercased().split(separator: " ").map { $0.filter(\.isLetter) }.filter { $0.count > 3 }
        let stem = w.isEmpty ? "song" : w[min(k, w.count - 1)]
        return stem + ["notes.fm", "diary.blog", "atlas.page", "letters.net"][(stable(text, k)) % 4]
    }

    private struct Result { let site: String; let path: String; let title: String; let snippet: String }

    private func resultList(_ i: Int) -> [Result] {
        let line = lines[i].text, next = after(i, 3)
        let a = next.first ?? line, b = next.dropFirst().first ?? line
        return [
            Result(site: site(line, 0), path: "lyrics › line-\(i + 1)", title: line, snippet: "\(a). \(b)…"),
            Result(site: site(line, 1), path: "meaning", title: "What \"\(line.split(separator: " ").prefix(3).joined(separator: " "))\" means", snippet: "Read on and it says: \(a.lowercased())…"),
            Result(site: site(a, 2), path: "next", title: a, snippet: (next.dropFirst(2).first ?? line) + "…"),
        ]
    }

    private func results(_ i: Int) -> some View {
        let list = resultList(i)
        let n = 1000 + stable(lines[i].text, 9) * 7
        return VStack(alignment: .leading, spacing: size * 0.9) {
            Text("About \(n.formatted()) results (0.\(30 + stable(lines[i].text, 3) % 60) seconds)")
                .font(.system(size: size * 0.5)).foregroundStyle(dim.opacity(0.8))
            ForEach(Array(list.enumerated()), id: \.offset) { k, r in
                VStack(alignment: .leading, spacing: size * 0.15) {
                    HStack(spacing: size * 0.35) {
                        Circle().fill(Color(rgb: colors.highlight).opacity(0.6 - Double(k) * 0.15)).frame(width: size * 0.6, height: size * 0.6)
                        Text(r.site).foregroundStyle(text.opacity(0.85))
                        Text("› " + r.path).foregroundStyle(dim.opacity(0.7))
                    }
                    .font(.system(size: size * 0.5))
                    Text(r.title)
                        .font(.system(size: size * 0.95, weight: k == 0 ? .semibold : .regular))
                        .foregroundStyle(Color(rgb: colors.highlight.mix(RGB(1, 1, 1), 0.35)))
                        .underline(hover == k)
                        .lineLimit(1)
                    Text(r.snippet)
                        .font(.system(size: size * 0.58))
                        .foregroundStyle(dim)
                        .lineLimit(2)
                }
                .padding(size * 0.3)
                .background(RoundedRectangle(cornerRadius: size * 0.3).fill(Color.white.opacity(hover == k ? 0.07 : 0)))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, size * 1.4)
        .padding(.top, size * 0.9)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func images(_ i: Int, width: CGFloat) -> some View {
        let words = lines[i].text.split(separator: " ").map(String.init).filter { $0.count > 2 }
        let pal = [colors.highlight, colors.secondary, colors.text].map { Color(rgb: $0) }
        let cols = 3
        let tile = (width - size * 2.8 - CGFloat(cols - 1) * size * 0.4) / CGFloat(cols)
        return VStack(alignment: .leading, spacing: size * 0.6) {
            HStack(spacing: size * 1) {
                ForEach(["All", "Images", "News", "Videos"], id: \.self) { t in
                    Text(t).font(.system(size: size * 0.55, weight: t == "Images" ? .semibold : .regular))
                        .foregroundStyle(t == "Images" ? text : dim)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(tile), spacing: size * 0.4), count: cols), spacing: size * 0.4) {
                ForEach(0..<6, id: \.self) { k in
                    let a = pal[stable(lines[i].text, k) % 3], b = pal[(stable(lines[i].text, k + 7)) % 3]
                    VStack(alignment: .leading, spacing: size * 0.15) {
                        RoundedRectangle(cornerRadius: size * 0.25)
                            .fill(LinearGradient(colors: [a.opacity(0.8), b.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(Circle().fill(Color.white.opacity(0.25)).frame(width: tile * 0.25).offset(x: tile * 0.2, y: -tile * 0.1))
                            .frame(height: tile * 0.62)
                        Text(words.isEmpty ? lines[i].text : words[k % words.count].lowercased())
                            .font(.system(size: size * 0.48)).foregroundStyle(dim).lineLimit(1)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, size * 1.4)
        .padding(.top, size * 0.9)
    }

    private func answer(_ i: Int) -> some View {
        let next = after(i, 1).first
        return VStack(alignment: .leading, spacing: size * 0.6) {
            Text("From the song · line \(i + 1)").font(.system(size: size * 0.5)).foregroundStyle(dim)
            Text(lines[i].text)
                .font(LyricType.font(font, size: size * 1.4)).fontWeight(.semibold)
                .foregroundStyle(text)
            if let next {
                Text("Comes next").font(.system(size: size * 0.5, weight: .semibold)).foregroundStyle(dim.opacity(0.8))
                Text(next).font(.system(size: size * 0.8)).foregroundStyle(dim)
            }
            Spacer(minLength: 0)
        }
        .padding(size * 1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: size * 0.5).fill(Color.white.opacity(0.05)))
        .padding(size * 1.2)
    }

    private func article(_ i: Int, result k: Int) -> some View {
        let r = resultList(i)[min(k, 2)]
        let body = after(i, 3)
        return VStack(alignment: .leading, spacing: size * 0.6) {
            HStack {
                Text(r.site).font(.system(size: size * 0.6, weight: .bold)).foregroundStyle(text)
                Spacer()
                Text("About   Archive   Subscribe").font(.system(size: size * 0.48)).foregroundStyle(dim)
            }
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
            Text(lines[i].text)
                .font(.system(size: size * 1.5, weight: .semibold, design: .serif))
                .foregroundStyle(text)
                .lineLimit(2)
            Text("by the song · \(2 + k) min read").font(.system(size: size * 0.48)).foregroundStyle(dim.opacity(0.8))
            RoundedRectangle(cornerRadius: size * 0.3)
                .fill(LinearGradient(colors: [Color(rgb: colors.highlight).opacity(0.6), Color(rgb: colors.secondary).opacity(0.25)], startPoint: .leading, endPoint: .trailing))
                .frame(height: size * 2.6)
            ForEach(Array(body.enumerated()), id: \.offset) { _, p in
                Text(p + ".")
                    .font(.system(size: size * 0.62, design: .serif))
                    .foregroundStyle(dim)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, size * 1.6)
        .padding(.top, size * 0.9)
    }

    // MARK: - the box

    private var current: LyricLine? { lines.indices.contains(index) ? lines[index] : nil }

    /// What the box should hold: the words sung so far of the line being sung (nothing in a gap).
    private var target: String {
        guard let l = current, !l.text.isEmpty else { return "" }
        return words(l).prefix(sung).joined(separator: " ")
    }

    /// The whole line, for the grey guess after the caret.
    private var whole: String { current.map { words($0).joined(separator: " ") } ?? "" }

    private var field: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.55) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: size * 0.8, weight: .medium))
                .foregroundStyle(dim)
            TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                let on = Int(ctx.date.timeIntervalSinceReferenceDate * 2) % 2 == 0 || typing
                line(caret: on)
            }
            .pickable(index, onPick)
            Spacer(minLength: 0)
            if !shown.isEmpty {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: size * 0.7))
                    .foregroundStyle(dim.opacity(clearLit ? 1 : 0.4))
                    .scaleEffect(clearLit ? 0.82 : 1)
                    .animation(.easeOut(duration: 0.1), value: clearLit)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, size * 0.6)
        .padding(.vertical, size * 0.35)
        .task(id: target) { await typeToward(target) }
    }

    private func words(_ l: LyricLine) -> [String] {
        (l.words.isEmpty ? [l.text] : l.words.map(\.text)).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private var accent: Color { Color(rgb: colors.highlight) }

    /// What's typed, the caret, and the rest of the line as a grey guess (only while what's typed is the start of it).
    /// Text typed ahead of the singing (taken from a guess) is fainter until it's sung; selected text is highlighted.
    private func line(caret on: Bool) -> some View {
        let guess = whole.hasPrefix(shown) && !whole.isEmpty ? String(whole.dropFirst(shown.count)) : ""
        var out = AttributedString()
        func add(_ s: String, _ color: Color, back: Color? = nil) {
            guard !s.isEmpty else { return }
            var a = AttributedString(s)
            a.foregroundColor = color
            if let back { a.backgroundColor = back }
            out += a
        }
        func caret() {
            // the caret takes no room of its own: what's typed runs straight into the guess, as in a real box
            var c = AttributedString("|")
            c.foregroundColor = accent.opacity(on && selFrom == nil ? 1 : 0)
            c.kern = -size * 0.21
            out += c
        }
        if shown.isEmpty && guess.isEmpty {
            caret()
            add(" Search lyrics", dim.opacity(0.6))
        } else {
            let chars = Array(shown)
            let firm = shown.hasPrefix(target) ? target.count : chars.count
            let sel = min(selFrom ?? chars.count, chars.count)
            add(String(chars[0..<min(firm, sel)]), text)
            add(String(chars[min(firm, sel)..<sel]), text.opacity(0.55))
            add(String(chars[sel...]), text, back: accent.opacity(0.4))
            caret()
            add(guess, dim.opacity(0.42))
        }
        return Text(out)
            .font(.system(size: size))
            .lineLimit(3)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - typing

    /// What the box holds now, as it's typed and deleted.
    @State private var shown = ""
    /// Keys are being pressed: the caret stays lit, as it does while you type.
    @State private var typing = false
    /// Selected text runs from here to the end: everything (Command-A) or one word picked to retype.
    @State private var selFrom: Int? = nil
    /// The clear button, the Tab-accepted guess and a recent search being clicked, each lit for a moment.
    @State private var clearLit = false
    @State private var tabLit = false
    @State private var recentLit: Int? = nil
    /// How the last line was cleared, so the next one is cleared some other way.
    @State private var lastClear = -1

    /// Ways to empty the box for a new line.
    private enum Clear: Int, CaseIterable { case byWord, held, selectAll, button }

    /// A choice for this line, fixed by the line and `salt`: in 0..<n.
    private func roll(_ salt: UInt64, _ n: Int) -> Int {
        var x = UInt64(bitPattern: Int64(index)) &* 0x9E3779B97F4A7C15 &+ salt &* 0xBF58476D1CE4E5B9
        x ^= x >> 31; x &*= 0x94D049BB133111EB; x ^= x >> 29
        return Int(x % UInt64(n))
    }

    private func wait(_ ms: Int) async -> Bool {
        try? await Task.sleep(for: .milliseconds(ms))
        return !Task.isCancelled
    }

    /// Brings the box to `goal` the way a person would, and never the same way twice in a row. Whatever doesn't belong
    /// goes first: only the words that differ when the new line starts like the old one; otherwise the box is cleared
    /// word by word, by holding Delete, by selecting it all and typing over it, or with the clear button. A line
    /// searched before can be picked from the recent searches instead. Then the words go in, steadily, in bursts or
    /// with a pause before long words, with the odd slip (a neighbouring key, two letters swapped, a doubled letter)
    /// taken back; once a line, a word may be misheard, selected and typed over, or the guess taken with Tab.
    private func typeToward(_ goal: String) async {
        typing = true
        defer { typing = false }
        let line = whole

        // Command-A was pressed in the gap: the first letter typed replaces it all
        if selFrom == 0 {
            guard !goal.isEmpty else { return }
            shown = ""; selFrom = nil
        }
        let fits = goal.hasPrefix(shown) || (shown.hasPrefix(goal) && line.hasPrefix(shown))
        if !fits {
            if !line.isEmpty, roll(1, 2) == 0,
               let r = taken.last(where: { words(lines[$0]).joined(separator: " ") == line }) {
                // searched before: click it in the recent list
                recentLit = r
                guard await wait(320) else { return }
                shown = line; recentLit = nil
                return
            }
            let common = Self.sharedWords(shown, line)
            if common > 0 {
                // only the end differs: take back just that
                while shown.count > common {
                    shown.removeLast()
                    guard await wait(26) else { return }
                }
            } else {
                var way = Clear(rawValue: roll(2, Clear.allCases.count))!
                if way.rawValue == lastClear { way = Clear(rawValue: (way.rawValue + 1) % Clear.allCases.count)! }
                lastClear = way.rawValue
                switch way {
                case .byWord:
                    while !shown.isEmpty {
                        if let space = shown.dropLast().lastIndex(of: " ") { shown = String(shown[..<space]) } else { shown = "" }
                        guard await wait(70) else { return }
                    }
                case .held:
                    var pause = 60.0
                    while !shown.isEmpty {
                        shown.removeLast()
                        guard await wait(Int(pause)) else { return }
                        pause = max(9, pause * 0.86)
                    }
                case .selectAll:
                    selFrom = 0
                    if goal.isEmpty { return }
                    guard await wait(380) else { return }
                    shown = ""; selFrom = nil
                case .button:
                    clearLit = true
                    guard await wait(170) else { return }
                    shown = ""
                    guard await wait(90) else { return }
                    clearLit = false
                }
            }
        }
        guard goal.count > shown.count else { return }

        // then type the rest
        let mood = roll(3, 3) // 0 steady, 1 bursts, 2 hesitant
        let all = line.split(separator: " ").map(String.init)
        let misheard = all.count > 2 && roll(4, 3) == 0 ? 1 + roll(5, all.count - 1) : -1
        let accept = all.count > 3 && roll(6, 4) == 0 ? all.count / 2 : -1
        let rest = Array(goal.dropFirst(shown.count))
        let pace = max(16, min(55, 260 / max(1, rest.count)))
        var burst = 0
        for ch in rest {
            let startsWord = ch != " " && (shown.isEmpty || shown.last == " ")
            if startsWord {
                let w = shown.split(separator: " ").count
                let word = w < all.count ? all[w] : ""
                if mood == 2, word.count > 5 { guard await wait(170) else { return } }
                if w == accept, word.count > 2 {
                    // a couple of letters, then Tab takes the guess
                    shown.append(contentsOf: word.prefix(2))
                    guard await wait(140) else { return }
                    tabLit = true
                    guard await wait(130) else { return }
                    shown = line; tabLit = false
                    return
                }
                if w == misheard, word.count >= 3, let wrong = misheardAs(word) {
                    let from = shown.count
                    for c in wrong { shown.append(c); guard await wait(pace) else { return } }
                    guard await wait(260) else { return }
                    selFrom = from
                    guard await wait(330) else { return }
                    shown = String(shown.prefix(from)); selFrom = nil
                }
            }
            if ch.isLetter, Self.slips(at: shown.count, in: goal) {
                switch roll(UInt64(shown.count) + 10, 3) {
                case 0: // a neighbouring key
                    shown.append(Self.neighbour(of: ch))
                    guard await wait(pace + 80) else { return }
                    shown.removeLast()
                case 1: // a doubled letter
                    shown.append(ch); shown.append(ch)
                    guard await wait(pace + 90) else { return }
                    shown.removeLast(2)
                default: // the next letter first
                    let at = shown.count + 1
                    if at < goal.count, let next = Array(goal)[at] as Character?, next.isLetter {
                        shown.append(next); shown.append(ch)
                        guard await wait(pace + 110) else { return }
                        shown.removeLast(2)
                    }
                }
                guard await wait(pace + 30) else { return }
            }
            shown.append(ch)
            if mood == 1 {
                burst += 1
                guard await wait(burst % 3 == 0 ? pace * 3 : 12) else { return }
            } else {
                guard await wait(pace + Int.random(in: 0...18)) else { return }
            }
        }
    }

    /// How many characters `a` and `b` share as whole words from the start (with the space after them).
    private static func sharedWords(_ a: String, _ b: String) -> Int {
        let x = a.split(separator: " ", omittingEmptySubsequences: false), y = b.split(separator: " ", omittingEmptySubsequences: false)
        var n = 0, count = 0
        while n < x.count - 1, n < y.count, x[n] == y[n] { count += x[n].count + 1; n += 1 }
        return count
    }

    /// A word it could be misheard as: another word in the song with the same first letter, else the word with its
    /// middle letters scrambled.
    private func misheardAs(_ word: String) -> String? {
        let lower = word.lowercased()
        let pool = Set(lines.flatMap { $0.text.split(separator: " ") }.map {
            $0.trimmingCharacters(in: .punctuationCharacters)
        }).filter { $0.count >= 3 && $0.lowercased() != lower && $0.first?.lowercased() == lower.first.map(String.init) }
        if let pick = pool.sorted().first { return pick }
        guard word.count >= 4 else { return nil }
        var c = Array(word); c.swapAt(1, 2)
        return String(c)
    }

    /// Whether the letter at `position` gets a typo first: about one word in six, on its third letter; the same
    /// every time for the same line.
    private static func slips(at position: Int, in goal: String) -> Bool {
        let chars = Array(goal)
        guard position >= 2, position < chars.count, chars[position - 1].isLetter, chars[position - 2].isLetter,
              position < 3 || chars[position - 3] == " " else { return false }
        var h = Hasher()
        h.combine(goal.prefix(position))
        return abs(h.finalize()) % 6 == 0
    }

    /// A key next to `c` on a QWERTY keyboard.
    private static func neighbour(of c: Character) -> Character {
        let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map(Array.init)
        let lower = Character(c.lowercased())
        for row in rows {
            if let i = row.firstIndex(of: lower) {
                let n = row[i + 1 < row.count ? i + 1 : i - 1]
                return c.isUppercase ? Character(n.uppercased()) : n
            }
        }
        return c
    }

    // MARK: - the guesses

    /// The whole line first, then the next sung lines.
    private var guesses: [Int] {
        guard index >= -1, !lines.isEmpty else { return [] }
        var out: [Int] = []
        if let l = current, !l.text.isEmpty { out.append(index) }
        var i = index + 1
        while i < lines.count, out.count < 3 {
            if !lines[i].text.isEmpty { out.append(i) }
            i += 1
        }
        return out
    }

    private var suggestions: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(guesses.enumerated()), id: \.element) { n, i in
                suggestion(i, first: n == 0 && i == index)
                    .transition(.opacity)
            }
        }
        .padding(.vertical, size * 0.25)
    }

    /// A guess: what's typed so far plain, the rest of the guess bold, as search boxes show them.
    private func suggestion(_ i: Int, first: Bool) -> some View {
        let list = words(lines[i])
        let done = first ? min(shown.split(separator: " ").count, list.count) : 0
        let typedPart = list.prefix(done).joined(separator: " ")
        let rest = list.dropFirst(done).joined(separator: " ")
        let small = size * 0.62
        return HStack(spacing: size * 0.5) {
            Image(systemName: first ? "magnifyingglass" : "arrow.up.forward")
                .font(.system(size: small * 0.85, weight: .medium))
                .foregroundStyle(dim.opacity(0.8))
                .frame(width: size * 0.8)
            (Text(typedPart.isEmpty ? "" : typedPart + " ").foregroundColor(dim)
                + Text(rest).fontWeight(.semibold).foregroundColor(text.opacity(first ? 1 : 0.75)))
                .font(.system(size: small))
                .lineLimit(1)
            Spacer(minLength: 0)
            if first {
                Image(systemName: "return")
                    .font(.system(size: small * 0.8, weight: .semibold))
                    .foregroundStyle(dim.opacity(0.7))
            }
        }
        .padding(.horizontal, size * 0.8)
        .padding(.vertical, size * 0.36)
        .background(first && tabLit ? accent.opacity(0.3) : Color.white.opacity(first ? 0.07 : 0))
        .animation(.easeOut(duration: 0.12), value: tabLit)
    }

    // MARK: - recent searches

    /// The two lines taken before this one, the latest last (nearest the box).
    private var taken: [Int] {
        guard index > 0 else { return [] }
        var out: [Int] = []
        var i = min(index, lines.count) - 1
        while i >= 0, out.count < 2 {
            if !lines[i].text.isEmpty { out.insert(i, at: 0) }
            i -= 1
        }
        return out
    }

    private var recent: some View {
        VStack(alignment: .leading, spacing: size * 0.28) {
            ForEach(Array(taken.enumerated()), id: \.element) { n, i in
                HStack(spacing: size * 0.45) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: size * 0.5))
                    Text(lines[i].text)
                        .font(.system(size: size * 0.55))
                        .lineLimit(1)
                }
                .foregroundStyle(recentLit == i ? text : dim.opacity(n == taken.count - 1 ? 0.85 : 0.5))
                .padding(.horizontal, size * 0.8)
                .padding(.vertical, size * 0.1)
                .background(RoundedRectangle(cornerRadius: size * 0.3).fill(accent.opacity(recentLit == i ? 0.3 : 0)))
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}
