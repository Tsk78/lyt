// Album art → the glow's colours. Ported from the original backlit web app's (MIT, see NOTICE.md) lib/palette.ts: pure maths over RGBA bytes
// (the caller draws the cover small, about 28×28), so it's testable without AppKit.

public enum ArtPalette {
    typealias C = (r: Double, g: Double, b: Double) // 0...255

    private static func hsl(_ c: C) -> (h: Double, s: Double, l: Double) {
        let r = c.r / 255, g = c.g / 255, b = c.b / 255
        let mx = max(r, g, b), mn = min(r, g, b), l = (mx + mn) / 2
        if mx == mn { return (0, 0, l) }
        let d = mx - mn, s = l > 0.5 ? d / (2 - mx - mn) : d / (mx + mn)
        let h: Double = mx == r ? (g - b) / d + (g < b ? 6 : 0) : mx == g ? (b - r) / d + 2 : (r - g) / d + 4
        return (h * 60, s, l)
    }

    private static func fromHsl(_ h: Double, _ s: Double, _ l: Double) -> C {
        func k(_ n: Double) -> Double { (n + h / 30).truncatingRemainder(dividingBy: 12) }
        let a = s * min(l, 1 - l)
        func f(_ n: Double) -> Double { l - a * max(-1, min(k(n) - 3, min(9 - k(n), 1))) }
        return ((f(0) * 255).rounded(), (f(8) * 255).rounded(), (f(4) * 255).rounded())
    }

    /// Light needs colour: lift a picked colour to a glowing saturation and lightness, keeping its hue.
    static func toLight(_ c: C) -> C {
        let (h, s, l) = hsl(c)
        if s < 0.12 { return fromHsl(h, 0, max(0.78, l)) } // greys become a warm white, not mud
        return fromHsl(h, max(0.72, min(1, s * 1.25)), min(0.66, max(0.52, l)))
    }

    private static func dist(_ a: C, _ b: C) -> Double {
        (a.r - b.r) * (a.r - b.r) + (a.g - b.g) * (a.g - b.g) + (a.b - b.b) * (a.b - b.b)
    }

    /// RGBA bytes → up to `k` glow colours, most vivid and most present first.
    /// A small k-means over pixels weighted by how colourful they are; near-black and near-white pixels barely count.
    public static func colors(rgba px: [UInt8], k: Int = 4) -> [RGB] {
        var pts: [(c: C, w: Double)] = []
        var i = 0
        while i + 3 < px.count {
            defer { i += 4 }
            if px[i + 3] < 128 { continue }
            let c: C = (Double(px[i]), Double(px[i + 1]), Double(px[i + 2]))
            let (_, s, l) = hsl(c)
            pts.append((c, max(0.02, 0.08 + s * (1 - abs(l - 0.5) * 1.6))))
        }
        let white = [RGB(1, 1, 1)]
        guard !pts.isEmpty else { return white }

        // seed with the most colourful pixels spread apart (deterministic, so the same art gives the same glow)
        let sorted = pts.sorted { $0.w > $1.w }
        var seeds: [C] = [sorted[0].c]
        for p in sorted where seeds.count < k {
            if seeds.allSatisfy({ dist($0, p.c) > 60 * 60 }) { seeds.append(p.c) }
        }
        var cent = seeds
        var mass = [Double](repeating: 0, count: cent.count)
        for _ in 0..<8 {
            var acc = [(Double, Double, Double, Double)](repeating: (0, 0, 0, 0), count: cent.count)
            for p in pts {
                var bi = 0, bd = Double.infinity
                for (j, c) in cent.enumerated() { let d = dist(c, p.c); if d < bd { bd = d; bi = j } }
                acc[bi].0 += p.c.r * p.w; acc[bi].1 += p.c.g * p.w; acc[bi].2 += p.c.b * p.w; acc[bi].3 += p.w
            }
            for j in cent.indices where acc[j].3 > 0 {
                cent[j] = ((acc[j].0 / acc[j].3).rounded(), (acc[j].1 / acc[j].3).rounded(), (acc[j].2 / acc[j].3).rounded())
            }
            mass = acc.map(\.3)
        }
        let ranked = cent.indices
            .map { (c: cent[$0], m: mass[$0] * (0.35 + hsl(cent[$0]).s)) }
            .filter { $0.m > 0 }
            .sorted { $0.m > $1.m }
        var out: [C] = []
        for c in ranked.map({ toLight($0.c) }) where out.allSatisfy({ dist($0, c) > 40 * 40 }) { out.append(c) } // drop near-duplicates
        return out.isEmpty ? white : out.map { RGB($0.r / 255, $0.g / 255, $0.b / 255) }
    }

    /// The two colours the glow uses: the top pick and the next one, or a lighter/darker take on a single colour.
    public static func pair(_ colors: [RGB]) -> (primary: RGB, secondary: RGB) {
        let p = colors.first ?? RGB(1, 1, 1)
        return (p, colors.count > 1 ? colors[1] : p.mix(RGB(1, 1, 1), 0.35))
    }
}
