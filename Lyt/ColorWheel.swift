import LytCore
import SwiftUI

/// Hue round the circle, saturation from the centre out, and a brightness slider underneath.
struct ColorWheel: View {
    @Binding var color: HSB

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { geo in
                let d = min(geo.size.width, geo.size.height), r = d / 2
                let c = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
                let angle = color.h * 2 * .pi, dist = color.s * r
                ZStack {
                    Circle().fill(AngularGradient(colors: (0...12).map { Color(hue: Double($0) / 12, saturation: 1, brightness: 1) }, center: .center))
                    Circle().fill(RadialGradient(colors: [.white, .white.opacity(0)], center: .center, startRadius: 0, endRadius: r))
                    Circle().fill(.black.opacity(1 - color.b))
                    Circle()
                        .strokeBorder(.white, lineWidth: 2.5)
                        .background(Circle().fill(Color(hue: color.h, saturation: color.s, brightness: color.b)))
                        .frame(width: 18, height: 18)
                        .shadow(radius: 2)
                        .position(x: c.x + cos(angle) * dist, y: c.y + sin(angle) * dist)
                }
                .frame(width: d, height: d)
                .position(c)
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                    let dx = v.location.x - c.x, dy = v.location.y - c.y
                    var h = atan2(dy, dx) / (2 * .pi)
                    if h < 0 { h += 1 }
                    color.h = h
                    color.s = min(1, hypot(dx, dy) / r)
                })
            }
            .aspectRatio(1, contentMode: .fit)
            .accessibilityElement()
            .accessibilityLabel("Colour")
            .accessibilityValue("hue \(Int(color.h * 360)) degrees, saturation \(Int(color.s * 100)) percent")

            HStack(spacing: 4) {
                Image(systemName: "sun.min").font(.caption2).foregroundStyle(.secondary)
                Slider(value: $color.b, in: 0.15...1).controlSize(.mini).accessibilityLabel("Brightness")
                Image(systemName: "sun.max").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}
