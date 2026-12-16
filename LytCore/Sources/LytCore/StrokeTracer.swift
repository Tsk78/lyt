import Foundation

/// Turns a letter drawn as filled pixels into the strokes a hand would draw it with: the shape is thinned to a
/// one-pixel centre line, then walked into ordered strokes, each starting at a free end nearest the top left (or the
/// top of a closed loop) and carrying on as straight as it can through crossings, the way a pen keeps going.
public enum StrokeTracer {
    public struct Point: Equatable, Sendable {
        public var x: Double
        public var y: Double
        public init(x: Double, y: Double) { self.x = x; self.y = y }
    }

    /// Strokes for a `width` × `height` mask (row-major, row 0 at the top), in pixel coordinates.
    /// Strokes shorter than `shortest` pixels (specks and spurs) are dropped.
    public static func strokes(mask: [Bool], width w: Int, height h: Int, shortest: Int = 4) -> [[Point]] {
        var on = mask
        thin(&on, w: w, h: h)
        var seen = [Bool](repeating: false, count: w * h)

        func neighbours(_ p: Int) -> [Int] {
            let x = p % w, y = p / w
            var out: [Int] = []
            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let nx = x + dx, ny = y + dy
                    if nx >= 0, ny >= 0, nx < w, ny < h, on[ny * w + nx] { out.append(ny * w + nx) }
                }
            }
            return out
        }

        var out: [[Point]] = []
        while true {
            let left = (0..<(w * h)).filter { on[$0] && !seen[$0] }
            if left.isEmpty { break }
            // a free end first, nearest the top left; with none left, the top of a loop
            let ends = left.filter { p in neighbours(p).filter { !seen[$0] }.count <= 1 }
            let score: (Int) -> Double = { p in Double(p / w) + Double(p % w) * 0.6 }
            let start = (ends.isEmpty ? left : ends).min { score($0) < score($1) }!
            var path = [start]
            seen[start] = true
            var cur = start
            var heading: (Double, Double)? = ends.isEmpty ? (-1, 0.3) : nil
            while true {
                let free = neighbours(cur).filter { !seen[$0] }
                if free.isEmpty {
                    // join up with a stroke already drawn, so crossings and closed loops meet with no gap
                    let recent = Set(path.suffix(4))
                    if let j = neighbours(cur).first(where: { seen[$0] && !recent.contains($0) }) { path.append(j) }
                    break
                }
                let cx = Double(cur % w), cy = Double(cur / w)
                let next = free.min { a, b in
                    cost(a, from: (cx, cy), heading: heading, w: w) < cost(b, from: (cx, cy), heading: heading, w: w)
                }!
                seen[next] = true
                path.append(next)
                // a heading smoothed over the last few steps, so one jagged pixel doesn't turn the pen
                let back = path[max(0, path.count - 4)]
                let hx = Double(next % w - back % w), hy = Double(next / w - back / w)
                let len = max(0.001, (hx * hx + hy * hy).squareRoot())
                heading = (hx / len, hy / len)
                cur = next
            }
            if path.count >= shortest { out.append(smooth(path.map { Point(x: Double($0 % w), y: Double($0 / w)) })) }
        }
        return out
    }

    /// How far a step to `p` turns from the way the pen is going: lower is straighter; straight steps beat diagonals.
    private static func cost(_ p: Int, from c: (Double, Double), heading: (Double, Double)?, w: Int) -> Double {
        let dx = Double(p % w) - c.0, dy = Double(p / w) - c.1
        let len = (dx * dx + dy * dy).squareRoot()
        let diagonal = len > 1.1 ? 0.05 : 0
        guard let h = heading else { return dy * 0.5 + dx * 0.1 + diagonal }
        return -(dx * h.0 + dy * h.1) / len + diagonal
    }

    /// A light moving average, so the pixel staircase becomes a hand's line.
    static func smooth(_ p: [Point]) -> [Point] {
        guard p.count > 2 else { return p }
        var out = [p[0]]
        for i in 1..<(p.count - 1) {
            out.append(Point(x: (p[i - 1].x + p[i].x * 2 + p[i + 1].x) / 4, y: (p[i - 1].y + p[i].y * 2 + p[i + 1].y) / 4))
        }
        out.append(p[p.count - 1])
        return out
    }

    /// Zhang–Suen thinning: peels the shape from both sides until it's one pixel wide, keeping it connected.
    public static func thin(_ m: inout [Bool], w: Int, h: Int) {
        func at(_ x: Int, _ y: Int) -> Bool { x >= 0 && y >= 0 && x < w && y < h && m[y * w + x] }
        var changed = true
        while changed {
            changed = false
            for pass in 0..<2 {
                var clear: [Int] = []
                for y in 0..<h {
                    for x in 0..<w where m[y * w + x] {
                        // neighbours clockwise from north
                        let n = [at(x, y - 1), at(x + 1, y - 1), at(x + 1, y), at(x + 1, y + 1),
                                 at(x, y + 1), at(x - 1, y + 1), at(x - 1, y), at(x - 1, y - 1)]
                        let b = n.filter { $0 }.count
                        guard b >= 2, b <= 6 else { continue }
                        var a = 0
                        for k in 0..<8 where !n[k] && n[(k + 1) % 8] { a += 1 }
                        guard a == 1 else { continue }
                        if pass == 0 {
                            guard !(n[0] && n[2] && n[4]), !(n[2] && n[4] && n[6]) else { continue }
                        } else {
                            guard !(n[0] && n[2] && n[6]), !(n[0] && n[4] && n[6]) else { continue }
                        }
                        clear.append(y * w + x)
                    }
                }
                for p in clear { m[p] = false }
                if !clear.isEmpty { changed = true }
            }
        }
    }
}
