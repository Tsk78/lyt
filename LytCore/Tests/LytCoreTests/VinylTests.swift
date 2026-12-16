import Foundation
import Testing
@testable import LytCore

@Test func quadMapHitsTheCorners() {
    let q = [Point2(100, 50), Point2(300, 60), Point2(320, 200), Point2(90, 180)]
    let m = QuadMap(q)
    for (uv, p) in zip([(0.0, 0.0), (1, 0), (1, 1), (0, 1)], q) {
        let r = m.apply(uv.0, uv.1)
        #expect(abs(r.x - p.x) < 1e-9 && abs(r.y - p.y) < 1e-9)
    }
}

@Test func quadMapTransformMatchesApply() {
    // the same map through the 4×4 matrix a layer would use, for a 400×400 layer
    let m = QuadMap([Point2(10, 20), Point2(200, 30), Point2(230, 160), Point2(0, 140)])
    let t = m.transform(width: 400, height: 400)
    for (x, y) in [(0.0, 0.0), (400, 0), (200, 200), (123, 321)] {
        let X = x * t[0] + y * t[4] + t[12], Y = x * t[1] + y * t[5] + t[13], W = x * t[3] + y * t[7] + t[15]
        let r = m.apply(x / 400, y / 400)
        #expect(abs(X / W - r.x) < 1e-9 && abs(Y / W - r.y) < 1e-9)
    }
}

@Test func aspectFillCropsTheLongSide() {
    // a 16:10 picture on a 16:9 screen: full width, top and bottom cropped
    let f = AspectFill(aspect: 1.6, width: 1600, height: 900)
    #expect(abs(f.place([0, 0]).x) < 1e-9)
    #expect(abs(f.place([1, 0.5]).x - 1600) < 1e-9 && abs(f.place([1, 0.5]).y - 450) < 1e-9)
    #expect(f.place([0, 0]).y < 0)
}

@Test func vinylPrefsReadOldSettings() throws {
    let p = try JSONDecoder().decode(Prefs.self, from: Data(#"{"lightOn":false}"#.utf8))
    #expect(p.vinyl == VinylPrefs() && !p.vinyl.on)
    let v = try JSONDecoder().decode(VinylPrefs.self, from: Data(#"{"on":true,"scene":"nowhere"}"#.utf8))
    #expect(v.on && v.scene == .afternoon)
}

@Test func sceneFolders() {
    #expect(VinylScene.lateNight.folder(.close) == "late-night-close")
    #expect(VinylScene.deck.folder(.wide) == "deck-mid") // the deck has one view
    #expect(VinylScene.afternoon.framings.count == 3)
}

@Test func layoutWithoutSleeveOrStack() throws {
    let l = try JSONDecoder().decode(VinylLayout.self, from: Data(#"{"size":[2560,1600],"sleeve":null,"record":[[0,0],[1,0],[1,1],[0,1]],"labelRatio":0.33}"#.utf8))
    #expect(l.sleeve == nil && l.stack == nil)
}
