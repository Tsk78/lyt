// The colours that travel round the screen's edge, as stops of one conic gradient.

public enum GradientMode: String, CaseIterable, Codable, Sendable {
    case one, two
    public var label: String { self == .one ? "1 Color" : "2 Colors" }
}

public struct GradientStop: Equatable, Sendable {
    public var color: RGB
    public var location: Double
}

public enum GlowPalette {
    /// Stops for a conic gradient going once round the screen, starting and ending on the same colour so there's no seam.
    ///
    /// Two colours: primary and secondary each appear twice, on opposite sides, so both are always on screen.
    /// The primary gets `primaryShare` of the turn. Each arc holds its colour solid through its middle 60% and blends into
    /// the next. One colour: the primary with a slightly darker band opposite, so the movement still shows.
    public static func stops(primary: RGB, secondary: RGB, mode: GradientMode, primaryShare: Double = 0.6) -> [GradientStop] {
        let share = min(0.9, max(0.1, primaryShare))
        let arcs: [(RGB, Double)]
        switch mode {
        case .one:
            let dim = primary.mix(RGB(0, 0, 0), 0.3)
            arcs = [(primary, 0.35), (dim, 0.15), (primary, 0.35), (dim, 0.15)]
        case .two:
            arcs = [(primary, share / 2), (secondary, (1 - share) / 2), (primary, share / 2), (secondary, (1 - share) / 2)]
        }

        var stops: [GradientStop] = []
        var start = 0.0
        for (color, length) in arcs {
            stops.append(GradientStop(color: color, location: start + length * 0.2))
            stops.append(GradientStop(color: color, location: start + length * 0.8))
            start += length
        }
        // close the loop: the colour at 0 and at 1 is the blend between the last arc and the first
        let last = stops[stops.count - 1], first = stops[0]
        let gap = (1 - last.location) + first.location
        let seam = last.color.mix(first.color, (1 - last.location) / gap)
        return [GradientStop(color: seam, location: 0)] + stops + [GradientStop(color: seam, location: 1)]
    }
}
