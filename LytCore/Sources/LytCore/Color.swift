// Colours without AppKit: sRGB components and hue/saturation/brightness, all 0...1.

public struct RGB: Equatable, Sendable {
    public var r: Double, g: Double, b: Double
    public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }

    /// Straight line from `self` to `other`; t = 0 is self, t = 1 is other.
    public func mix(_ other: RGB, _ t: Double) -> RGB {
        RGB(r + (other.r - r) * t, g + (other.g - g) * t, b + (other.b - b) * t)
    }
}

public struct HSB: Codable, Equatable, Sendable {
    public var h: Double, s: Double, b: Double
    public init(h: Double, s: Double, b: Double) { self.h = h; self.s = s; self.b = b }

    public var rgb: RGB {
        let h6 = (h - h.rounded(.down)) * 6, i = Int(h6) % 6, f = h6 - Double(Int(h6))
        let p = b * (1 - s), q = b * (1 - s * f), t = b * (1 - s * (1 - f))
        switch i {
        case 0: return RGB(b, t, p)
        case 1: return RGB(q, b, p)
        case 2: return RGB(p, b, t)
        case 3: return RGB(p, q, b)
        case 4: return RGB(t, p, b)
        default: return RGB(b, p, q)
        }
    }
}
