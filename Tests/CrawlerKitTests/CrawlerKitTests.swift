import XCTest
@testable import CrawlerKit

final class CrawlerKitTests: XCTestCase {
    func testConfigRoundTripAndDefaults() throws {
        let partial = #"{"mode":"wander","legs":7,"bogus":1}"#.data(using: .utf8)!
        let c = try JSONDecoder().decode(Config.self, from: partial)
        XCTAssertEqual(c.mode, .wander)
        XCTAssertEqual(c.legs, 6, "odd leg counts round down to even")
        XCTAssertEqual(c.volume, Config.defaults.volume)
    }

    func testSetAndNudge() throws {
        var c = Config()
        try c.set("theme", "glass")
        XCTAssertEqual(c.soundTheme, .glass)
        try c.set("speed", "99")
        XCTAssertEqual(c.speed, 3, "numbers clamp to range")
        XCTAssertThrowsError(try c.set("mode", "fly"))
        XCTAssertThrowsError(try c.set("nope", "1"))
        c.nudge("mode", 1)
        XCTAssertEqual(c.mode, .wander)
        c.nudge("legs", 1)
        XCTAssertEqual(c.legs, 10)
        c.nudge("sound", 1)
        XCTAssertFalse(c.sound)
    }

    func testCreatureWalksTowardCursorAndSteps() {
        var cfg = Config()
        cfg.highlights = true
        let world = World(config: cfg, screens: [Box(x: 0, y: 0, width: 2000, height: 1200)], seed: 7)
        let cursor = Vec2(1800, 1000)
        let start = world.creatures[0].position
        var steps = 0
        for _ in 0..<(60 * 8) {
            for e in world.update(dt: 1.0 / 60, cursor: cursor) {
                if case .step = e { steps += 1 }
            }
        }
        let end = world.creatures[0].position
        XCTAssertLessThan(end.distance(to: cursor), start.distance(to: cursor) * 0.3)
        XCTAssertGreaterThan(steps, 20)
        // Legs stay attached and within reach.
        for leg in world.creatures[0].legs {
            let span = leg.joints[0].distance(to: leg.joints[3])
            XCTAssertLessThanOrEqual(span, leg.reach * 1.01)
            XCTAssertFalse(leg.joints.contains { $0.x.isNaN || $0.y.isNaN })
        }
    }

    func testHighlightsOnlyRealWords() {
        let screen = Box(x: 0, y: 0, width: 1200, height: 800)
        let world = World(config: Config(), screens: [screen], seed: 5)
        // No words on screen: never any labels.
        for _ in 0..<(60 * 10) { _ = world.update(dt: 1.0 / 60, cursor: Vec2(900, 600)) }
        XCTAssertTrue(world.tags.isEmpty)
        // Fill the screen with words: every label must be one of them.
        var words: [ScreenWord] = []
        for row in 0..<30 { for col in 0..<12 {
            words.append(ScreenWord(text: "w\(row)_\(col)", rect: Box(x: Double(col) * 100, y: Double(row) * 26, width: 80, height: 18), line: row, index: col))
        } }
        world.words = words
        let texts = Set(words.map(\.text))
        var seen = 0
        for i in 0..<(60 * 20) {
            _ = world.update(dt: 1.0 / 60, cursor: Vec2(200 + Double(i % 600), 300 + Double(i % 300)))
            for t in world.tags {
                seen += 1
                XCTAssertTrue(t.word.split(separator: " ").allSatisfy { texts.contains(String($0)) }, t.word)
            }
        }
        XCTAssertGreaterThan(seen, 0)
    }

    func testStaysOnScreen() {
        var cfg = Config()
        cfg.mode = .wander
        cfg.count = 3
        let screen = Box(x: 0, y: 0, width: 800, height: 600)
        let world = World(config: cfg, screens: [screen], seed: 3)
        for _ in 0..<(60 * 30) { _ = world.update(dt: 1.0 / 60, cursor: nil) }
        for c in world.creatures { XCTAssertTrue(screen.inset(-40).contains(c.position)) }
    }
}
