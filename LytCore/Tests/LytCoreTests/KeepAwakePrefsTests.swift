import Foundation
import Testing
@testable import LytCore

@Test func oldSettingsWithoutKeepAwakeTurnItOn() throws {
    let p = try JSONDecoder().decode(Prefs.self, from: Data(#"{"thickness": 20, "showInDock": true}"#.utf8))
    #expect(p.keepAwake == true)
    #expect(p.showInDock == true)
}

@Test func keepAwakeOffSurvivesARoundTrip() throws {
    var p = Prefs()
    p.keepAwake = false
    let back = try JSONDecoder().decode(Prefs.self, from: JSONEncoder().encode(p))
    #expect(back.keepAwake == false)
}

@Test func aBadKeepAwakeValueFallsBackToOn() throws {
    let p = try JSONDecoder().decode(Prefs.self, from: Data(#"{"keepAwake": "yes"}"#.utf8))
    #expect(p.keepAwake == true)
}
