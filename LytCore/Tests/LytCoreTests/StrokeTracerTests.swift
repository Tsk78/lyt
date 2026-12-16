import Foundation
import Testing
@testable import LytCore

struct StrokeTracerTests {
    /// A mask from rows of text, "#" for ink.
    private func mask(_ rows: [String]) -> ([Bool], Int, Int) {
        let w = rows[0].count
        return (rows.flatMap { $0.map { $0 == "#" } }, w, rows.count)
    }

    private func thick(_ draw: (Int, Int) -> Bool, w: Int, h: Int) -> ([Bool], Int, Int) {
        var m = [Bool](repeating: false, count: w * h)
        for y in 0..<h { for x in 0..<w where draw(x, y) { m[y * w + x] = true } }
        return (m, w, h)
    }

    @Test func aThickBarIsOneStroke() {
        let (m, w, h) = thick({ x, y in x >= 3 && x < 27 && y >= 4 && y < 9 }, w: 30, h: 13)
        let s = StrokeTracer.strokes(mask: m, width: w, height: h)
        #expect(s.count == 1)
        let xs = s[0].map(\.x)
        #expect(xs.max()! - xs.min()! > 15)
    }

    @Test func anLTurnsWithoutLiftingThePen() {
        let (m, w, h) = thick({ x, y in (x >= 4 && x < 8 && y >= 2 && y < 26) || (x >= 4 && x < 24 && y >= 22 && y < 26) }, w: 28, h: 30)
        let s = StrokeTracer.strokes(mask: m, width: w, height: h)
        #expect(s.count == 1)
        // it starts at the top of the upright, like a hand would
        #expect(s[0][0].y < 8)
    }

    @Test func aRingIsOneClosedStroke() {
        let (m, w, h) = thick({ x, y in
            let d = (Double(x - 20) * Double(x - 20) + Double(y - 20) * Double(y - 20)).squareRoot()
            return d > 10 && d < 15
        }, w: 40, h: 40)
        let s = StrokeTracer.strokes(mask: m, width: w, height: h)
        #expect(s.count == 1)
        let first = s[0].first!, last = s[0].last!
        #expect(abs(first.x - last.x) + abs(first.y - last.y) < 4)
        // started at the top
        #expect(first.y < 10)
    }

    @Test func aTIsTwoStrokes() {
        let (m, w, h) = thick({ x, y in (y >= 3 && y < 7 && x >= 2 && x < 30) || (x >= 14 && x < 18 && y >= 3 && y < 30) }, w: 32, h: 33)
        let s = StrokeTracer.strokes(mask: m, width: w, height: h)
        #expect(s.count == 2)
    }

    @Test func specksAreDropped() {
        let (m, w, h) = mask(["......", ".#....", "......", "....#.", "......"])
        #expect(StrokeTracer.strokes(mask: m, width: w, height: h).isEmpty)
    }
}
