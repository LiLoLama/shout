import XCTest
import AppKit

@MainActor
final class RewriteBarKeysTests: XCTestCase {
    func testAktivierenMeldetZwoelfTastenAn() {
        var an = 0
        let k = RewriteBarKeys(register: { _, _ in an += 1; return NSObject() }, unregister: { _ in })
        k.activate()
        XCTAssertEqual(an, 12)
        XCTAssertTrue(k.isActive)
    }

    func testDeaktivierenMeldetAlleAbAuchDoppelt() {
        var ab = 0
        let k = RewriteBarKeys(register: { _, _ in NSObject() }, unregister: { _ in ab += 1 })
        k.activate(); k.deactivate(); k.deactivate()
        XCTAssertEqual(ab, 12)
        XCTAssertFalse(k.isActive)
    }

    func testDoppeltesAktivierenMeldetNichtDoppeltAn() {
        var an = 0
        let k = RewriteBarKeys(register: { _, _ in an += 1; return NSObject() }, unregister: { _ in })
        k.activate(); k.activate()
        XCTAssertEqual(an, 12)
    }

    func testZifferWirdGemeldet() {
        var handler: [UInt16: () -> Void] = [:]
        let k = RewriteBarKeys(register: { c, h in handler[c.keyCode] = h; return NSObject() }, unregister: { _ in })
        var gedrueckt: RewriteBarKeys.Key?
        k.onKey = { gedrueckt = $0 }
        k.activate()
        handler[19]?()
        XCTAssertEqual(gedrueckt, .digit(2))
    }

    func testSonderTastenUndKeineModifier() {
        var kombis: [HotkeyCombo] = []
        var handler: [UInt16: () -> Void] = [:]
        let k = RewriteBarKeys(register: { c, h in kombis.append(c); handler[c.keyCode] = h; return NSObject() },
                               unregister: { _ in })
        var tasten: [RewriteBarKeys.Key] = []
        k.onKey = { tasten.append($0) }
        k.activate()
        handler[49]?(); handler[53]?(); handler[36]?()
        XCTAssertEqual(tasten, [.space, .escape, .enter])
        XCTAssertTrue(kombis.allSatisfy { $0.modifiers == 0 })
    }

    func testFehlgeschlagenesAnmeldenWirdNichtAbgemeldet() {
        var ab = 0
        var n = 0
        let k = RewriteBarKeys(register: { _, _ in n += 1; return n == 1 ? nil : NSObject() },
                               unregister: { _ in ab += 1 })
        k.activate(); k.deactivate()
        XCTAssertEqual(ab, 11)
    }
}
