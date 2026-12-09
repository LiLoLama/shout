import XCTest
import AppKit

@MainActor
final class RewriteBarKeysTests: XCTestCase {
    func testAktivierenMeldetAlleTastenAn() {
        var an = 0
        let k = RewriteBarKeys(register: { _, _ in an += 1; return NSObject() }, unregister: { _ in })
        k.activate()
        XCTAssertEqual(an, 22)
        XCTAssertTrue(k.isActive)
    }

    func testDeaktivierenMeldetAlleAbAuchDoppelt() {
        var ab = 0
        let k = RewriteBarKeys(register: { _, _ in NSObject() }, unregister: { _ in ab += 1 })
        k.activate(); k.deactivate(); k.deactivate()
        XCTAssertEqual(ab, 22)
        XCTAssertFalse(k.isActive)
    }

    func testDoppeltesAktivierenMeldetNichtDoppeltAn() {
        var an = 0
        let k = RewriteBarKeys(register: { _, _ in an += 1; return NSObject() }, unregister: { _ in })
        k.activate(); k.activate()
        XCTAssertEqual(an, 22)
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

    func testZiffernblockWieZiffernUndEnter() {
        var handler: [UInt16: () -> Void] = [:]
        let k = RewriteBarKeys(register: { c, h in handler[c.keyCode] = h; return NSObject() }, unregister: { _ in })
        var tasten: [RewriteBarKeys.Key] = []
        k.onKey = { tasten.append($0) }
        k.activate()
        handler[84]?()      // Ziffernblock 2
        handler[92]?()      // Ziffernblock 9
        handler[76]?()      // ⌤ des Ziffernblocks
        XCTAssertEqual(tasten, [.digit(2), .digit(9), .enter])
    }

    func testNurEscMeldetEineTasteAn() {
        var an: [UInt16] = []
        var ab = 0
        let k = RewriteBarKeys(register: { c, _ in an.append(c.keyCode); return NSObject() },
                               unregister: { _ in ab += 1 })
        k.activate(escapeOnly: true)
        XCTAssertEqual(an, [RewriteBarKeys.escapeKeyCode])
        XCTAssertEqual(k.keyCodes, [RewriteBarKeys.escapeKeyCode])
        k.activate(escapeOnly: true)
        XCTAssertEqual(an.count, 1)
        k.deactivate()
        XCTAssertEqual(ab, 1)
    }

    func testWechselDesSatzesMeldetPassendAbUndAn() {
        var angemeldet = 0
        var an = 0
        let k = RewriteBarKeys(register: { _, _ in angemeldet += 1; an += 1; return NSObject() },
                               unregister: { _ in angemeldet -= 1 })
        k.activate(escapeOnly: true)
        k.activate()
        XCTAssertEqual(angemeldet, 22)
        XCTAssertEqual(an, 23)
        XCTAssertFalse(k.isEscapeOnly)
        k.activate(escapeOnly: true)
        XCTAssertEqual(angemeldet, 1)
        k.deactivate()
        XCTAssertEqual(angemeldet, 0)
        XCTAssertFalse(k.isActive)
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
        XCTAssertEqual(ab, 21)
    }
}
