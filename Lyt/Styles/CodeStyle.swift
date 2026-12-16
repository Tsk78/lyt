import LytCore
import SwiftUI

/// The code style: the song written as Swift source. Each section of the song becomes a piece of code of its own
/// kind (a function, an async function, a class overriding `sing()`, an extension, a loop or condition inside a
/// function), and the hook a `struct Hook: Chorus` with a `body`, kept in a file of its own, Hook.swift, whose tab
/// opens beside Song.swift when the hook first comes. Each line becomes a statement, a different one from line to
/// line, with the lyric as its string. A line sung before calls back with `echo(…) // from line N`; a whole chorus
/// coming back is sometimes shown as a diff instead, its rows added under a hunk header. Finished sections fold
/// away to one line. Gaps become `await rest(seconds:)`.
///
/// The words go into the string as they're sung; the code around them goes in one of four ways: typed, picked from
/// the completion list, pasted, or taken from a faint suggestion with Tab. The layout changes with the section: the
/// editor alone, beside a live preview, with a minimap, over a console where the song prints, or paused in a
/// debugger stepping over each word.
struct CodeStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    /// Characters of the current row's code typed so far; the completion list, paste flash and suggestion, while they show.
    @State private var typed = Int.max
    @State private var popup = false
    @State private var flash = false
    @State private var ghost = false

    private var size: CGFloat { base * 0.46 }
    private var ink: Color { Color(rgb: colors.text) }
    private var dim: Color { Color(rgb: colors.secondary) }
    private var accent: Color { Color(rgb: colors.highlight) }
    /// A diff's added rows.
    private let added = Color(red: 0.36, green: 0.78, blue: 0.47)

    @MainActor private static var cached: (lines: [LyricLine], plan: ThreadPlan, rows: [Row])?
    private var plan: ThreadPlan { built.plan }
    private var rows: [Row] { built.rows }
    private var built: (plan: ThreadPlan, rows: [Row]) {
        if let c = Self.cached, c.lines == lines { return (c.plan, c.rows) }
        let p = ThreadPlan(lines: lines)
        let r = Self.program(lines, plan: p)
        Self.cached = (lines, p, r)
        return (p, r)
    }

    // MARK: - the program

    /// A row of one of the files. A lyric row is `before` + the line as a string + `after`; `shownAt` is the lyric
    /// index at which the row appears (-1: from the start); `line` its line number in its file; `block` the section
    /// it belongs to, for folding.
    struct Row: Equatable {
        var before: String
        var lyric: Int? = nil
        var quoted = true
        var after = ""
        var indent = 0
        var shownAt = -1
        var gap = false
        var file = 0
        var block: Int? = nil
        var line = 0
        var added = false
        var hunk = false
    }

    static let files = ["Song.swift", "Hook.swift"]

    private static func roll(_ seed: Int, _ salt: UInt64, _ n: Int) -> Int {
        var x = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 &+ salt &* 0xBF58476D1CE4E5B9
        x ^= x >> 31; x &*= 0x94D049BB133111EB; x ^= x >> 29
        return Int(x % UInt64(max(1, n)))
    }

    /// A name from a line: its first two words, camel-cased, letters only.
    private static func name(_ text: String, upper: Bool) -> String {
        let parts = text.split(separator: " ").prefix(2).map { $0.filter(\.isLetter).lowercased() }.filter { !$0.isEmpty }
        guard !parts.isEmpty else { return upper ? "Night" : "night" }
        let joined = parts.enumerated().map { $0.offset == 0 && !upper ? $0.element : $0.element.capitalized }.joined()
        return joined
    }

    static func program(_ lines: [LyricLine], plan: ThreadPlan) -> [Row] {
        var rows: [Row] = []
        var count = [0, 0]
        func add(_ r: Row) {
            var r = r
            count[r.file] += 1
            r.line = count[r.file]
            rows.append(r)
        }
        add(Row(before: "import Feelings")); add(Row(before: ""))
        var hookStarted = false
        var file = 0
        var open: (section: Int, depth: Int, file: Int)? = nil
        var firstRow: [String: Int] = [:]
        // a chorus shown as a diff: its header row, where the first time began, where the rows start, how many
        var hunk: (row: Int, old: Int, new: Int?, n: Int)? = nil
        func close(at i: Int) {
            guard let o = open else { return }
            for d in stride(from: o.depth - 1, through: 0, by: -1) {
                add(Row(before: "}", indent: d, shownAt: i, file: o.file, block: o.section))
            }
            add(Row(before: "", shownAt: i, file: o.file))
            if let h = hunk {
                rows[h.row].before = "@@ -\(h.old),\(h.n) +\(h.new ?? rows[h.row].line),\(h.n) @@ again"
            }
            hunk = nil
            open = nil
        }
        for (i, l) in lines.enumerated() {
            if l.text.isEmpty {
                let end = i + 1 < lines.count ? lines[i + 1].t : l.t + 4
                let secs = max(1, Int((end - l.t).rounded()))
                add(Row(before: "await rest(seconds: \(secs))", indent: open?.depth ?? 0, shownAt: i, gap: true,
                        file: open?.file ?? file, block: open?.section))
                continue
            }
            let sec = plan.section[i]
            let key = l.text.lowercased()
            if open?.section != sec {
                close(at: i)
                file = plan.repeated[i] ? 1 : 0
                if file == 1 && !hookStarted {
                    hookStarted = true
                    add(Row(before: "import Feelings", shownAt: i, file: 1))
                    add(Row(before: "", shownAt: i, file: 1))
                }
                let n = name(l.text, upper: false), N = name(l.text, upper: true)
                let openers: [String]
                if plan.repeated[i] {
                    openers = ["struct Hook: Chorus {", "var body: some Song {"]
                } else {
                    switch roll(sec, 1, 7) {
                    case 0: openers = ["func \(n)() {"]
                    case 1: openers = ["func \(n)() async {"]
                    case 2: openers = ["class \(N): Verse {", "override func sing() {"]
                    case 3: openers = ["extension Night {", "func \(n)() {"]
                    // a verse sung over and over, or only while something holds
                    case 4: openers = ["func \(n)() async {", "for star in sky {"]
                    case 5: openers = ["func \(n)() {", "while heart.isBeating {"]
                    default: openers = ["func \(n)() {", "if you.areHere {"]
                    }
                }
                for (d, o) in openers.enumerated() { add(Row(before: o, indent: d, shownAt: i, file: file, block: sec)) }
                open = (sec, openers.count, file)
                // a chorus coming back, half the time: a diff against the first time
                if let first = firstRow[key], roll(sec, 5, 2) == 0 {
                    add(Row(before: "@@", indent: openers.count, shownAt: i, file: file, block: sec, hunk: true))
                    hunk = (rows.count - 1, rows[first].line, nil, 0)
                }
            }
            let depth = open!.depth
            if let first = firstRow[key] {
                if hunk != nil {
                    add(Row(before: rows[first].before, lyric: i, after: rows[first].after, indent: depth, shownAt: i,
                            file: file, block: sec, added: true))
                    hunk!.n += 1
                    if hunk!.new == nil { hunk!.new = rows[rows.count - 1].line }
                } else {
                    let from = rows[first].file == file ? "line \(rows[first].line)" : "\(files[rows[first].file]):\(rows[first].line)"
                    add(Row(before: "echo(", lyric: i, after: ") // from \(from)", indent: depth, shownAt: i, file: file, block: sec))
                }
            } else {
                firstRow[key] = rows.count
                let k = count[file] + 1
                var pick = roll(i, 2, 12)
                if i > 0, pick == roll(i - 1, 2, 12) { pick = (pick + 5) % 12 }
                let shape: (String, String) = switch pick {
                case 0: ("print(", ")")
                case 1: ("let line\(k) = ", "")
                case 2: ("sing(", ")")
                case 3: ("lines.append(", ")")
                case 4: ("await whisper(", ")")
                case 5: ("if heart.isOpen { say(", ") }")
                case 6: ("guard love.isReal else { return ", " }")
                case 7: ("while night.isYoung { hum(", ") }")
                case 8: ("for _ in 0..<2 { echo(", ") }")
                case 9: ("repeat { sing(", ") } while !dawn")
                case 10: ("switch mood { case .high: shout(", ") }")
                default: ("verses += [", "]")
                }
                add(Row(before: shape.0, lyric: i, after: shape.1, indent: depth, shownAt: i, file: file, block: sec))
            }
        }
        close(at: lines.count)
        return rows
    }

    // MARK: - choices

    private enum Entry: Int { case typed, completed, pasted, suggested }
    private enum Pane: Int { case alone, preview, minimap, console, debugger }

    private func entry(_ i: Int) -> Entry { Entry(rawValue: Self.roll(i, 3, 4))! }

    /// The section of the line being sung, or of the last one sung before a gap.
    private var section: Int {
        guard lines.indices.contains(index) else { return 0 }
        let i = (0...index).last { !lines[$0].text.isEmpty } ?? index
        return plan.section[i]
    }

    private var pane: Pane {
        guard lines.indices.contains(index) else { return .alone }
        return Pane(rawValue: Self.roll(section, 20, 5))!
    }

    // MARK: - body

    var body: some View {
        GeometryReader { geo in
            let s = geo.size
            let p = pane
            ZStack {
                if p == .console {
                    // the editor over a console, where the song prints as it runs
                    VStack(spacing: size * 0.7) {
                        editor(width: s.width * 0.84, height: s.height * 0.5)
                        console(width: s.width * 0.84, height: s.height * 0.22)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    .transition(.opacity)
                } else {
                    HStack(spacing: size * 1.2) {
                        editor(width: s.width * (p == .preview ? 0.6 : p == .minimap ? 0.74 : p == .debugger ? 0.58 : 0.84),
                               height: s.height * 0.74)
                        if p == .preview {
                            preview(width: s.width * 0.27, height: s.height * 0.62)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                        if p == .minimap {
                            minimap(height: s.height * 0.74)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                        if p == .debugger {
                            debugger(width: s.width * 0.28, height: s.height * 0.5)
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                    }
                    .transition(.opacity)
                }
            }
            .frame(width: s.width, height: s.height)
            .offset(y: s.height * 0.03)
            .animation(.spring(duration: 0.8, bounce: 0.06), value: p)
        }
        .task(id: index) { await enter() }
    }

    /// The row being written: the lyric row of the line being sung, or the gap's row.
    private var currentRow: Int? { rows.firstIndex { $0.shownAt == index && ($0.lyric == index || $0.gap) } }

    /// The file open in the editor: the current row's, or the last one written to.
    private var fileNow: Int {
        if let c = currentRow { return rows[c].file }
        return rows.last { $0.shownAt <= index }?.file ?? 0
    }

    /// Puts the current row's code in, its own way.
    private func enter() async {
        guard let r = currentRow else { typed = .max; return }
        let code = rows[r].before
        popup = false; flash = false; ghost = false
        let way = rows[r].gap || rows[r].added ? .typed : entry(index)
        func wait(_ ms: Int) async -> Bool { try? await Task.sleep(for: .milliseconds(ms)); return !Task.isCancelled }
        switch way {
        case .typed:
            typed = 0
            for k in 1...max(1, code.count) {
                guard await wait(22 + Self.roll(k, 9, 22)) else { return }
                typed = k
            }
        case .completed:
            typed = min(3, code.count)
            guard await wait(120) else { return }
            popup = true
            guard await wait(380) else { return }
            popup = false
            typed = code.count
        case .pasted:
            typed = code.count
            flash = true
            guard await wait(260) else { return }
            flash = false
        case .suggested:
            // two letters typed, the rest offered faintly, then taken with Tab
            typed = min(2, code.count)
            guard await wait(90) else { return }
            ghost = true
            guard await wait(520) else { return }
            ghost = false
            typed = code.count
        }
        typed = .max
    }

    // MARK: - the editor

    /// What the editor lists: a row, or a finished section folded to one line (by its first row).
    private enum Item: Hashable { case row(Int), fold(Int) }

    private func editor(width: CGFloat, height: CGFloat) -> some View {
        let file = fileNow
        let shown = rows.indices.filter { rows[$0].file == file && rows[$0].shownAt <= index }
        let cur = currentRow
        // finished sections fold away, all but the last one and the one being written
        let curBlock = cur.flatMap { rows[$0].block }
        var blocks: [Int] = []
        for r in shown { if let b = rows[r].block, !blocks.contains(b) { blocks.append(b) } }
        let folded = Set(blocks.dropLast().filter { $0 != curBlock })
        var items: [Item] = []
        var foldedSeen: Set<Int> = []
        for r in shown {
            if let b = rows[r].block, folded.contains(b) {
                if foldedSeen.insert(b).inserted { items.append(.fold(r)) }
            } else {
                items.append(.row(r))
            }
        }
        // rows wrap, so count each one's height in text lines: the newest that fit, and whether the file overflows
        let cols = max(10, Int((width - gutter - size * 3.6) / (size * 0.62)))
        func itemHeight(_ item: Item) -> CGFloat {
            guard case .row(let r) = item else { return size * 1.81 }
            let row = rows[r]
            let chars = row.indent * 4 + row.before.count + (row.lyric.map { lines[$0].text.count + 2 } ?? 0) + row.after.count
            let wraps = min(r == cur ? 4 : 3, max(1, Int((Double(chars) / Double(cols)).rounded(.up))))
            return CGFloat(wraps) * size * 1.25 + size * 0.56
        }
        let room = height - size * 4.4
        var used: CGFloat = 0
        var visible: [Item] = []
        for item in items.reversed() {
            used += itemHeight(item)
            if used > room, !visible.isEmpty { break }
            visible.insert(item, at: 0)
        }
        // a short file starts at the top, as a new file does; a long one keeps its newest rows in view at the bottom
        let full = visible.count < items.count || used > room
        let opened = Self.files.indices.filter { f in rows.contains { $0.file == f && $0.shownAt <= index } }
        return VStack(alignment: .leading, spacing: 0) {
            // the tabs, one per file opened so far
            HStack(spacing: 0) {
                ForEach(opened, id: \.self) { f in
                    tab(f, active: f == file)
                        .transition(.move(edge: .leading).combined(with: .opacity))
                }
                Spacer()
            }
            .background(Color.white.opacity(0.04))
            .animation(.spring(duration: 0.45, bounce: 0.1), value: opened)
            .animation(.easeInOut(duration: 0.25), value: file)
            VStack(alignment: .leading, spacing: size * 0.4) {
                ForEach(visible, id: \.self) { item in
                    switch item {
                    case .row(let r):
                        row(r, now: r == cur)
                            .transition(.opacity.combined(with: .offset(y: size * 0.4)))
                    case .fold(let r):
                        foldRow(r)
                            .transition(.opacity)
                    }
                }
            }
            .padding(.vertical, size * 0.6)
            .frame(maxWidth: .infinity)
            .frame(height: max(0, height - size * 3), alignment: full ? .bottomLeading : .topLeading)
            .clipped()
            .mask(LinearGradient(stops: [.init(color: full ? .clear : .black, location: 0), .init(color: .black, location: 0.25)],
                                 startPoint: .top, endPoint: .bottom))
            .animation(.spring(duration: 0.4, bounce: 0.05), value: index)
            .id(file)
            // the status bar
            HStack {
                Text(cur.map { (pane == .debugger ? "Paused · " : "") + "Ln \(rows[$0].line), Col \(column($0))" } ?? "Ready")
                Spacer()
                Text("Swift · UTF-8")
            }
            .font(.system(size: size * 0.52).monospacedDigit())
            .foregroundStyle(dim.opacity(0.8))
            .padding(.horizontal, size * 0.8)
            .padding(.vertical, size * 0.35)
            .background(Color.white.opacity(0.04))
        }
        .frame(width: width, height: height)
        .background(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).fill(Color.black.opacity(0.4)))
        .overlay(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
        .clipShape(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous))
    }

    private func tab(_ f: Int, active: Bool) -> some View {
        HStack(spacing: size * 0.4) {
            Image(systemName: "swift").font(.system(size: size * 0.6)).foregroundStyle(accent.opacity(active ? 1 : 0.5))
            Text(Self.files[f]).font(.system(size: size * 0.62, weight: .medium)).foregroundStyle(ink.opacity(active ? 0.9 : 0.45))
        }
        .padding(.horizontal, size * 0.8)
        .padding(.vertical, size * 0.45)
        .background(active ? Color.white.opacity(0.07) : .clear)
        .overlay(alignment: .bottom) { if active { Rectangle().fill(accent).frame(height: 2) } }
    }

    private func column(_ r: Int) -> Int {
        let row = rows[r]
        let words = row.lyric.map { lines[$0].words.prefix(sung).map(\.text).joined(separator: " ").count } ?? 0
        return row.indent * 4 + min(typed, row.before.count) + words + 1
    }

    private var gutter: CGFloat { size * 2.2 }

    private func number(_ row: Row, now: Bool) -> some View {
        Text(row.hunk ? "" : "\(row.line)")
            .font(.system(size: size * 0.78, design: .monospaced))
            .foregroundStyle(now && pane == .debugger ? Color.white : dim.opacity(now ? 0.9 : 0.4))
            .frame(width: gutter - size * 0.6, alignment: .trailing)
            .padding(.trailing, size * 0.9)
            .background(alignment: .trailing) {
                // paused on this line: the breakpoint's tag behind the number
                if now && pane == .debugger {
                    Breakpoint().fill(accent).frame(width: gutter - size * 0.1, height: size * 1.15).offset(x: -size * 0.2)
                }
            }
    }

    private func row(_ r: Int, now: Bool) -> some View {
        let row = rows[r]
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            number(row, now: now)
            if row.hunk {
                Text(row.before).font(.system(size: size * 0.8, design: .monospaced)).foregroundStyle(accent.opacity(0.75))
            } else {
                Text(row.added ? "+" : " ").font(.system(size: size, weight: .bold, design: .monospaced)).foregroundStyle(added)
                    .frame(width: size * 0.7, alignment: .leading)
                Text(String(repeating: "    ", count: row.indent)).font(.system(size: size, design: .monospaced))
                code(row, now: now)
                    // long lines wrap, as an editor with soft wrap on does, rather than being cut off
                    .lineLimit(now ? 4 : 3)
                    .truncationMode(.tail)
                    .fixedSize(horizontal: false, vertical: true)
                    .pickable(row.lyric ?? -1, row.lyric == nil ? nil : onPick)
                    .overlay(alignment: .topLeading) {
                        if now && popup { completion(row).offset(x: size * 1.5, y: size * 1.45) }
                    }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, size * 0.08)
        // text wraps short of the editor's edge, with the same margin as the gutter side
        .padding(.trailing, size * 0.9)
        .background(Rectangle().fill(
            now ? (flash ? accent.opacity(0.3) : Color.white.opacity(0.06))
                : row.added ? added.opacity(0.09) : row.hunk ? accent.opacity(0.08) : .clear))
        .zIndex(now ? 1 : 0)
    }

    /// A finished section folded to its first line: `func name() { ⋯ }`.
    private func foldRow(_ r: Int) -> some View {
        let row = rows[r]
        let head = row.before.hasSuffix("{") ? String(row.before.dropLast()).trimmingCharacters(in: .whitespaces) : row.before
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            number(row, now: false)
            Text(" ").font(.system(size: size, design: .monospaced)).frame(width: size * 0.7)
            Text(String(repeating: "    ", count: row.indent)).font(.system(size: size, design: .monospaced))
            (tokens(head) + Text(" {").font(.system(size: size, design: .monospaced)).foregroundColor(dim.opacity(0.75)))
                .lineLimit(1)
            Text("⋯")
                .font(.system(size: size * 0.8, weight: .bold, design: .monospaced))
                .foregroundStyle(ink.opacity(0.7))
                .padding(.horizontal, size * 0.35)
                .background(Capsule().fill(Color.white.opacity(0.12)))
                .padding(.horizontal, size * 0.25)
            Text("}").font(.system(size: size, design: .monospaced)).foregroundStyle(dim.opacity(0.75))
            Spacer(minLength: 0)
        }
        .padding(.vertical, size * 0.08)
        .padding(.trailing, size * 0.9)
        .opacity(0.75)
    }

    /// A row's code, coloured: keywords, names, types and the lyric string each their own colour.
    private func code(_ row: Row, now: Bool) -> Text {
        let mono: (String, Color) -> Text = { s, c in Text(s).font(.system(size: size, design: .monospaced)).foregroundColor(c) }
        let before = now ? String(row.before.prefix(typed)) : row.before
        var t = tokens(before)
        let codeDone = !now || typed >= row.before.count
        if now, ghost, !codeDone {
            // the rest of the statement offered faintly, waiting for Tab
            return t + caret + mono(String(row.before.dropFirst(before.count)), ink.opacity(0.25))
                + Text("  ⇥ tab").font(.system(size: size * 0.6, weight: .semibold)).foregroundColor(dim.opacity(0.8))
        }
        guard let i = row.lyric, codeDone else { return now && !codeDone ? t + caret : t }
        let words = (lines[i].words.isEmpty ? [lines[i].text] : lines[i].words.map(\.text)).map { $0.trimmingCharacters(in: .whitespaces) }
        let lit = now ? min(sung, words.count) : words.count
        let said = words.prefix(lit).joined(separator: " ")
        let rest = words.dropFirst(lit).joined(separator: " ")
        let string = ink
        if row.quoted {
            t = t + mono("\"", string.opacity(0.8)) + Text(said).font(.system(size: size * 1.06, weight: .semibold, design: .monospaced)).foregroundColor(string)
            if now { t = t + caret }
            if now, lit == 0 {
                t = t + Text(" lyric ").font(.system(size: size * 0.85, design: .monospaced)).foregroundColor(ink.opacity(0.6))
            } else if now, !rest.isEmpty {
                t = t + Text(" " + rest).font(.system(size: size * 1.06, design: .monospaced)).foregroundColor(string.opacity(0.18))
            }
            t = t + mono("\"", string.opacity(0.8))
        }
        return t + tokens(row.after)
    }

    // MARK: - console and debugger

    /// The words of a line, trimmed.
    private func words(_ i: Int) -> [String] {
        guard lines.indices.contains(i), !lines[i].text.isEmpty else { return [] }
        return (lines[i].words.isEmpty ? [lines[i].text] : lines[i].words.map(\.text)).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// The console under the editor: `swift run`, then each line of the section printed as it's sung.
    private func console(width: CGFloat, height: CGFloat) -> some View {
        let sec = section
        let done = lines.indices.filter { $0 < index && $0 <= lines.count - 1 && plan.section[$0] == sec && !lines[$0].text.isEmpty }
        let now = words(index)
        let mono: (CGFloat) -> Font = { .system(size: size * $0, design: .monospaced) }
        return VStack(alignment: .leading, spacing: size * 0.25) {
            HStack(spacing: size * 0.4) {
                Image(systemName: "terminal").font(.system(size: size * 0.6)).foregroundStyle(accent)
                Text("Console").font(.system(size: size * 0.62, weight: .medium)).foregroundStyle(ink.opacity(0.85))
                Spacer()
            }
            .padding(.bottom, size * 0.2)
            Text("$ swift run Song").font(mono(0.72)).foregroundStyle(dim.opacity(0.8))
            Text("Build complete! (0.4\(sec % 10)s)").font(mono(0.72)).foregroundStyle(added.opacity(0.8))
            Spacer(minLength: 0)
            ForEach(done.suffix(3), id: \.self) { j in
                Text(lines[j].text).font(mono(0.86)).foregroundStyle(ink.opacity(0.5)).lineLimit(1)
                    .transition(.opacity)
            }
            (Text(now.prefix(min(sung, now.count)).joined(separator: " ")).font(mono(0.86)).foregroundColor(ink)
                + Text(now.isEmpty || sung >= now.count ? "█" : " █").font(mono(0.86)).foregroundColor(accent))
                .lineLimit(2)
        }
        .padding(size * 0.8)
        .frame(width: width, height: height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).fill(Color.black.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
        .animation(.easeOut(duration: 0.25), value: index)
    }

    /// Paused in a debugger: the step controls, and the variables as each word is stepped over.
    private func debugger(width: CGFloat, height: CGFloat) -> some View {
        let w = words(index)
        let lit = min(sung, w.count)
        let mono: (CGFloat) -> Font = { .system(size: size * $0, design: .monospaced) }
        func variable(_ name: String, _ type: String, _ value: String) -> some View {
            VStack(alignment: .leading, spacing: size * 0.1) {
                HStack(spacing: size * 0.4) {
                    Text(name).font(mono(0.72)).foregroundStyle(ink.opacity(0.85))
                    Text(type).font(.system(size: size * 0.55)).foregroundStyle(dim.opacity(0.7))
                }
                Text(value).font(mono(0.72)).foregroundStyle(accent).lineLimit(2)
            }
        }
        return VStack(alignment: .leading, spacing: size * 0.6) {
            // continue, step over (the one in use), step in, step out
            HStack(spacing: size * 0.9) {
                Image(systemName: "play.fill").foregroundStyle(dim.opacity(0.6))
                Image(systemName: "arrow.turn.down.right").foregroundStyle(accent)
                    .symbolEffect(.bounce, value: sung)
                Image(systemName: "arrow.down.to.line").foregroundStyle(dim.opacity(0.6))
                Image(systemName: "arrow.up.to.line").foregroundStyle(dim.opacity(0.6))
            }
            .font(.system(size: size * 0.7, weight: .semibold))
            Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)
            Text("VARIABLES").font(.system(size: size * 0.5, weight: .semibold)).tracking(1).foregroundStyle(dim.opacity(0.7))
            variable("line", "String", w.isEmpty ? "nil" : "\"\(lines[index].text)\"")
            variable("word", "String", lit > 0 ? "\"\(w[lit - 1])\"" : "nil")
            variable("sung", "Int", "\(lit) of \(w.count)")
            Spacer(minLength: 0)
            Text("Thread 1: breakpoint \(section + 1).1").font(.system(size: size * 0.55)).foregroundStyle(accent.opacity(0.8))
        }
        .padding(size * 0.8)
        .frame(width: width, height: height, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).fill(Color.black.opacity(0.4)))
        .overlay(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
    }

    private var caret: Text {
        Text("▏").font(.system(size: size, design: .monospaced)).foregroundColor(accent)
    }

    private static let keywords: Set<String> = ["import", "func", "class", "struct", "extension", "override", "let", "var",
                                                 "if", "await", "try", "async", "some", "return", "for", "in", "while",
                                                 "guard", "else", "repeat", "switch", "case"]

    /// Swift-ish colouring for the code around the lyric.
    private func tokens(_ s: String) -> Text {
        let mono: (String, Color) -> Text = { s, c in Text(s).font(.system(size: size, design: .monospaced)).foregroundColor(c) }
        if let slash = s.range(of: "//") {
            return tokens(String(s[..<slash.lowerBound])) + mono(String(s[slash.lowerBound...]), dim.opacity(0.7))
        }
        var out = Text("")
        var word = ""
        func flush() {
            guard !word.isEmpty else { return }
            let c: Color = Self.keywords.contains(word) ? accent
                : (word.first?.isUppercase ?? false) ? Color(rgb: colors.secondary.mix(colors.text, 0.5))
                : (word.first?.isNumber ?? false) ? accent.opacity(0.8)
                : ink.opacity(0.72)
            out = out + mono(word, c)
            word = ""
        }
        for ch in s {
            if ch.isLetter || ch.isNumber || ch == "_" { word.append(ch) } else { flush(); out = out + mono(String(ch), dim.opacity(0.75)) }
        }
        flush()
        return out
    }

    /// The completion list, with the statement about to be taken at the top.
    private func completion(_ row: Row) -> some View {
        let head = row.before.trimmingCharacters(in: CharacterSet(charactersIn: "( =[{"))
        let options = [head, head + "Async", head + "All"]
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(options.enumerated()), id: \.offset) { k, o in
                HStack(spacing: size * 0.4) {
                    Text("M").font(.system(size: size * 0.5, weight: .bold)).foregroundStyle(.white)
                        .frame(width: size * 0.8, height: size * 0.8)
                        .background(RoundedRectangle(cornerRadius: size * 0.15).fill(accent.opacity(0.8)))
                    Text(o).font(.system(size: size * 0.7, design: .monospaced)).foregroundStyle(ink)
                    Spacer(minLength: size)
                }
                .padding(.horizontal, size * 0.4)
                .padding(.vertical, size * 0.18)
                .background(k == 0 ? accent.opacity(0.3) : .clear)
            }
        }
        .frame(width: size * 11)
        .background(RoundedRectangle(cornerRadius: size * 0.3).fill(Color(white: 0.14)))
        .overlay(RoundedRectangle(cornerRadius: size * 0.3).strokeBorder(Color.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.5), radius: size * 0.5)
        .transition(.opacity)
    }

    // MARK: - side panes

    /// A live preview of the line, as a canvas beside the code shows what the code draws.
    private func preview(width: CGFloat, height: CGFloat) -> some View {
        let words: [String] = lines.indices.contains(index) && !lines[index].text.isEmpty
            ? (lines[index].words.isEmpty ? [lines[index].text] : lines[index].words.map(\.text)) : []
        let lit = min(sung, words.count)
        return VStack(spacing: size * 0.5) {
            HStack {
                Circle().fill(Color.green.opacity(0.8)).frame(width: size * 0.35, height: size * 0.35)
                Text("Preview").font(.system(size: size * 0.6, weight: .medium)).foregroundStyle(dim)
                Spacer()
            }
            Phone(width: min(width * 0.8, height * 0.9 / 2.05)) {
                if words.isEmpty {
                    // a gap: the screen waits, with the next line faint below
                    VStack(spacing: size * 0.8) {
                        BreathingDots(color: colors.secondary, size: size * 0.5)
                        if let next = lines.dropFirst(index + 1).first(where: { !$0.text.isEmpty }) {
                            Text(next.text)
                                .font(LyricType.font(font, size: size * 0.95))
                                .foregroundStyle(ink.opacity(0.28))
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, size * 0.8)
                        }
                    }
                } else {
                words.enumerated().reduce(Text("")) { t, w in
                    t + Text((w.offset == 0 ? "" : " ") + w.element.trimmingCharacters(in: .whitespaces))
                        .foregroundColor(ink.opacity(w.offset < lit ? 1 : 0.25))
                }
                .font(LyricType.font(font, size: size * 1.3))
                .multilineTextAlignment(.center)
                .padding(size * 0.8)
                }
            }
        }
        .frame(width: width)
    }

    /// A minimap: every row so far as a sliver, the current one lit, the visible part boxed.
    private func minimap(height: CGFloat) -> some View {
        let file = fileNow
        let shown = rows.indices.filter { rows[$0].file == file && rows[$0].shownAt <= index }
        let cur = currentRow
        return Canvas { c, s in
            let h: CGFloat = 3, gap: CGFloat = 1.5
            let top = max(0, CGFloat(shown.count) * (h + gap) - s.height)
            for (k, r) in shown.enumerated() {
                let row = rows[r]
                let y = CGFloat(k) * (h + gap) - top
                let x = CGFloat(row.indent) * 6
                let len = CGFloat(row.before.count + (row.lyric.map { lines[$0].text.count + 2 } ?? 0) + row.after.count) * 1.6
                c.fill(Path(CGRect(x: x, y: y, width: min(s.width - x, len), height: h)),
                       with: .color(r == cur ? accent : ink.opacity(row.lyric == nil ? 0.2 : 0.4)))
            }
            let view = min(s.height, CGFloat(shown.count) * (h + gap))
            c.stroke(Path(CGRect(x: 0, y: max(0, view - s.height * 0.4), width: s.width, height: min(view, s.height * 0.4))),
                     with: .color(Color.white.opacity(0.15)))
        }
        .frame(width: size * 4, height: height)
    }
}

/// A phone, drawn: a thin black bezel round a rounded screen, the camera pill at the top, the side buttons, a status
/// bar and the home bar. Our own drawing of a modern phone, with no maker's name or marks.
private struct Phone<Content: View>: View {
    let width: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        let w = width, h = width * 2.05
        let r = w * 0.17
        ZStack {
            // side buttons
            Group {
                RoundedRectangle(cornerRadius: w * 0.01).frame(width: w * 0.025, height: h * 0.05).offset(x: -w * 0.512, y: -h * 0.27)
                RoundedRectangle(cornerRadius: w * 0.01).frame(width: w * 0.025, height: h * 0.09).offset(x: -w * 0.512, y: -h * 0.17)
                RoundedRectangle(cornerRadius: w * 0.01).frame(width: w * 0.025, height: h * 0.09).offset(x: -w * 0.512, y: -h * 0.06)
                RoundedRectangle(cornerRadius: w * 0.01).frame(width: w * 0.025, height: h * 0.13).offset(x: w * 0.512, y: -h * 0.12)
            }
            .foregroundStyle(Color(white: 0.32))
            // frame and bezel
            RoundedRectangle(cornerRadius: r, style: .continuous)
                .fill(LinearGradient(colors: [Color(white: 0.42), Color(white: 0.2), Color(white: 0.38)], startPoint: .topLeading, endPoint: .bottomTrailing))
            RoundedRectangle(cornerRadius: r * 0.97, style: .continuous)
                .fill(Color.black)
                .padding(w * 0.012)
            // the screen
            ZStack {
                LinearGradient(colors: [Color(white: 0.13), Color(white: 0.05)], startPoint: .top, endPoint: .bottom)
                content
                VStack(spacing: 0) {
                    // status bar: the clock left of the camera pill, the icons right of it, all on the pill's line
                    HStack(spacing: 0) {
                        Text("9:41")
                            .font(.system(size: w * 0.052, weight: .semibold))
                            .frame(maxWidth: .infinity)
                        Capsule().fill(Color.black).frame(width: w * 0.28, height: w * 0.08)
                        HStack(spacing: w * 0.014) {
                            Image(systemName: "cellularbars")
                            Image(systemName: "wifi")
                            Image(systemName: "battery.75percent")
                        }
                        .font(.system(size: w * 0.036, weight: .semibold))
                        .frame(maxWidth: .infinity)
                    }
                    .foregroundStyle(.white)
                    .padding(.top, w * 0.035)
                    Spacer()
                    Capsule().fill(Color.white.opacity(0.8)).frame(width: w * 0.36, height: w * 0.014).padding(.bottom, w * 0.03)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: r * 0.84, style: .continuous))
            .padding(w * 0.045)
        }
        .frame(width: w, height: h)
        .shadow(color: .black.opacity(0.5), radius: w * 0.08, y: w * 0.04)
    }
}

/// A breakpoint's tag: a rectangle pointed at its right end.
private struct Breakpoint: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let tip = min(r.height * 0.45, r.width * 0.3)
        p.move(to: CGPoint(x: r.minX + 2, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - tip, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX - tip, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + 2, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX + 2, y: r.minY), control: CGPoint(x: r.minX - 1, y: r.midY))
        return p
    }
}
