import Foundation

/// Per-creature steering state.
struct Brain {
    var waypoint: Vec2?
    var pause = 0.0
    var phase = 0.0
    var rushTimer = 0.0          // > 0: run to the cursor regardless of mode (summon)
    var lookTimer = 0.0
    var lookAngle: Double?
    var activity: Activity = .none
    var idle = 0.0
    var petting = 0.0
    var snore = 0.0
    var workWord: ScreenWord?
    var workKind: TextEffect.Kind = .eat
}

/// A word label that pops up where a foot lands.
/// A word that is actually on screen, found by OCR (or laid out by the terminal preview).
public struct ScreenWord: Sendable, Equatable {
    public var text: String
    public var rect: Box
    public var line: Int       // words on the same line share this
    public var index: Int      // position within the line
    public var background: RGB?   // sampled around the word on screen
    public var ink: RGB?          // the text color
    public init(text: String, rect: Box, line: Int, index: Int, background: RGB? = nil, ink: RGB? = nil) {
        self.text = text; self.rect = rect; self.line = line; self.index = index
        self.background = background; self.ink = ink
    }
}

/// A highlight over a real word the crawler stepped on.
public struct Tag: Sendable {
    public var rect: Box
    public var position: Vec2 { Vec2(rect.minX, (rect.minY + rect.maxY) / 2) }
    public var word: String
    public var style: Int
    public var age = 0.0
    public var life: Double
    public var owner: Int

    public var alpha: Double {
        let fadeIn = clamp01(age / 0.06)
        let fadeOut = clamp01((life - age) / 0.6)
        return fadeIn * fadeOut
    }

    /// Glitchy reveal: characters scramble for the first fraction of a second.
    public var displayText: String {
        let reveal = clamp01(age / 0.25)
        if reveal >= 1 { return word }
        let glyphs = Array("#%&*01<>/\\|=+:;")
        let frame = Int(age * 40)
        return String(word.enumerated().map { i, ch in
            if ch == " " { return ch }
            let h = (i &* 7919) ^ (frame &* 104729) ^ word.count
            return Double(abs(h) % 100) / 100 > reveal ? glyphs[abs(h) % glyphs.count] : ch
        })
    }
}

/// A silk line shot from the abdomen.
public struct SilkThread: Sendable {
    public var owner: Int
    public var origin: Vec2      // where it left the body; follows the abdomen while alive
    public var end: Vec2
    public var age = 0.0
    public var life: Double

    public var extension_: Double { smoothstep(age / 0.22) }
    public var alpha: Double { clamp01((life - age) / 0.9) }
    public var tip: Vec2 { lerp(origin, end, extension_) }
    /// Positions (0..1 along the line) of the little dashes that run outward.
    public var ticks: [Double] {
        guard age > 0.15 else { return [] }
        return (0..<3).map { j in (age * 0.75 + Double(j) / 3).truncatingRemainder(dividingBy: 1) }
    }
}

/// The whole simulation: creatures, their brains, and the effects they leave behind.
/// Renderer-agnostic so the desktop overlay and the terminal preview draw the same thing.
public final class World {
    public private(set) var config: Config
    public private(set) var creatures: [Creature] = []
    public internal(set) var tags: [Tag] = []
    public internal(set) var textEffects: [TextEffect] = []
    public internal(set) var webs: [Web] = []
    public internal(set) var floaters: [Floater] = []
    public private(set) var threads: [SilkThread] = []
    public private(set) var time = 0.0
    public var screens: [Box]
    /// Words currently on screen near the crawlers. Supplied by the host (OCR or preview layout).
    public var words: [ScreenWord] = []
    public var palette: Palette { Palette.named(config.palette) }

    var rng: RNG
    var tagCooldown = 0.0
    var threadTimers: [Int: Double] = [:]
    var lastCursor: Vec2?
    var cursorStill = 0.0

    public init(config: Config, screens: [Box], seed: UInt64? = nil) {
        self.config = config
        self.screens = screens.isEmpty ? [Box(x: 0, y: 0, width: 1440, height: 900)] : screens
        rng = seed.map { RNG(seed: $0) } ?? RNG()
        rebuild()
    }

    public var scale: Double { config.size }

    /// Apply a new config. Rebuilds bodies only when their shape changed; keeps positions.
    public func apply(_ c: Config) {
        let old = config
        config = c
        if old.legs != c.legs || old.size != c.size || old.count != c.count || (old.design == .hexapod) != (c.design == .hexapod) { rebuild() }
    }

    private func rebuild() {
        let old = creatures
        creatures = (0..<config.count).map { i in
            let p = i < old.count ? old[i].position : randomPoint(margin: 120)
            let h = i < old.count ? old[i].heading : rng.range(-.pi, .pi)
            let c = Creature(id: i, legs: config.design == .hexapod ? 6 : config.legs, scale: config.size, at: p, heading: h)
            c.brain.phase = rng.range(0, 2 * .pi)
            return c
        }
        for i in creatures.indices where threadTimers[i] == nil { threadTimers[i] = rng.range(1, 4) }
    }

    // MARK: Geometry helpers

    func randomPoint(margin: Double, near: Vec2? = nil) -> Vec2 {
        if let near, rng.chance(0.8), let box = screens.first(where: { $0.contains(near) }) {
            let b = box.inset(min(margin, box.width / 3))
            let r = rng.range(150, 650) * sqrt(scale)
            let p = near + Vec2.fromAngle(rng.range(-.pi, .pi), r)
            return b.clamp(p)
        }
        let total = screens.reduce(0) { $0 + $1.width * $1.height }
        var pick = rng.range(0, total)
        var box = screens[0]
        for s in screens {
            pick -= s.width * s.height
            if pick <= 0 { box = s; break }
        }
        let b = box.inset(min(margin, box.width / 3))
        return Vec2(rng.range(b.minX, b.maxX), rng.range(b.minY, b.maxY))
    }

    /// Nearest point that is on some screen.
    func onScreen(_ p: Vec2, margin: Double = 0) -> Vec2 {
        var best = p
        var bestD = Double.infinity
        for s in screens {
            let b = s.inset(margin)
            let c = b.clamp(p)
            let d = c.distance(to: p)
            if d < bestD { bestD = d; best = c }
        }
        return best
    }

    // MARK: Commands

    public func summon(cursor: Vec2) -> [CrawlEvent] {
        for c in creatures {
            c.brain.rushTimer = 3.5
            c.excitement = 1
        }
        return [.summon(at: cursor)]
    }

    /// Put every crawler at a spot, facing a direction (icons, previews).
    public func place(at p: Vec2, heading: Double) {
        for c in creatures { c.teleport(to: p, heading: heading) }
    }

    public func scatter() -> [CrawlEvent] {
        for c in creatures {
            c.teleport(to: randomPoint(margin: 150), heading: rng.range(-.pi, .pi))
            c.brain.waypoint = nil
        }
        return [.scatter]
    }

    public func burst() -> [CrawlEvent] {
        var ev: [CrawlEvent] = []
        for c in creatures {
            c.excitement = 1
            for _ in 0..<4 { if let e = shootThread(from: c, forced: true) { ev.append(e) } }
            let near = words.filter { $0.rect.center.distance(to: c.position) < 260 * scale }
            for w in near.shuffled().prefix(4) {
                highlight([w], owner: c.id)
                ev.append(.tag(at: w.rect.center))
            }
        }
        return ev
    }

    // MARK: Tick

    public func update(dt rawDt: Double, cursor: Vec2?) -> [CrawlEvent] {
        let dt = min(rawDt, 1.0 / 20)
        time += dt
        var events: [CrawlEvent] = []

        if let cursor, let last = lastCursor, cursor.distance(to: last) < 1 { cursorStill += dt } else { cursorStill = 0 }
        lastCursor = cursor

        for c in creatures {
            var (desired, face) = steer(c, cursor: cursor, dt: dt)
            var b = c.brain
            pet(c, &b, cursor: cursor, desired: &desired, face: &face, dt: dt, events: &events)
            c.brain = b
            var stepEvents: [CrawlEvent] = []
            c.update(dt: dt, desired: desired, face: face, rng: &rng, events: &stepEvents)
            for e in stepEvents {
                events.append(e)
                if case let .step(_, at, _, _, _, soft) = e, !soft {
                    if let p = maybeTag(at: at, creature: c) { events.append(.tag(at: p)) }
                }
            }
            threadTimers[c.id, default: 3] -= dt
            if threadTimers[c.id, default: 3] <= 0 {
                threadTimers[c.id] = rng.range(2.5, 7.5)
                if let e = shootThread(from: c, forced: false) { events.append(e) }
            }
        }

        // Effects age out.
        tagCooldown -= dt
        for i in tags.indices { tags[i].age += dt }
        tags.removeAll { $0.age >= $0.life }
        for i in threads.indices {
            threads[i].age += dt
            if let owner = creatures.first(where: { $0.id == threads[i].owner }) {
                threads[i].origin = owner.abdomen
            }
        }
        threads.removeAll { $0.age >= $0.life }
        ageEffects(dt)
        return events
    }

    /// When a foot lands on a real word, highlight it (sometimes with the next word or two).
    private func maybeTag(at foot: Vec2, creature c: Creature) -> Vec2? {
        guard config.highlights, tagCooldown <= 0, tags.count < 8, !words.isEmpty else { return nil }
        let reach = 14 * scale
        var best: ScreenWord?
        var bestD = Double.infinity
        for w in words where w.rect.inset(-reach).contains(foot) {
            let d = w.rect.center.distance(to: foot)
            if d < bestD { bestD = d; best = w }
        }
        guard let hit = best, rng.chance(0.55) else { return nil }
        if tags.contains(where: { $0.rect.inset(-2).contains(hit.rect.center) }) { return nil }
        var run = [hit]
        let extra = rng.chance(0.25) ? rng.int(3) : 0
        for k in 0..<extra {
            if let next = words.first(where: { $0.line == hit.line && $0.index == hit.index + k + 1 }) {
                run.append(next)
            }
        }
        highlight(run, owner: c.id)
        return hit.rect.center
    }

    private func highlight(_ run: [ScreenWord], owner: Int) {
        guard let first = run.first else { return }
        var r = first.rect
        for w in run.dropFirst() {
            r = Box(x: min(r.minX, w.rect.minX), y: min(r.minY, w.rect.minY),
                    width: max(r.maxX, w.rect.maxX) - min(r.minX, w.rect.minX),
                    height: max(r.maxY, w.rect.maxY) - min(r.minY, w.rect.minY))
        }
        tagCooldown = 0.2
        tags.append(Tag(rect: r, word: run.map(\.text).joined(separator: " "), style: rng.int(6),
                        life: rng.range(1.6, 3.0), owner: owner))
        if tags.count > 12 { tags.removeFirst() }
    }

    private func shootThread(from c: Creature, forced: Bool) -> CrawlEvent? {
        guard config.threads || forced else { return nil }
        let a = c.heading + .pi + rng.range(-1.9, 1.9)
        let len = rng.range(260, 720) * sqrt(scale)
        let t = SilkThread(owner: c.id, origin: c.abdomen, end: c.abdomen + Vec2.fromAngle(a, len),
                           life: rng.range(2.2, 3.4))
        threads.append(t)
        if threads.count > 8 { threads.removeFirst() }
        return .thread(from: t.origin, to: t.end)
    }

    // MARK: Steering

    private func steer(_ c: Creature, cursor: Vec2?, dt: Double) -> (Vec2, Double?) {
        let s = scale
        let maxSpeed = 200 * config.speed * (0.55 + 0.45 * s)
        var b = c.brain
        defer { c.brain = b }

        // Each crawler gets its own spot around the cursor so a pack doesn't stack.
        let ring: Vec2 = c.id == 0 ? .zero : Vec2.fromAngle(Double(c.id) * 2.4, 70 * s * Double(1 + c.id / 4))

        // Scuttle rhythm: spiders move in bursts.
        b.phase += dt
        let pulse = 0.5 + 0.5 * sin(b.phase * 5.3) * sin(b.phase * 1.7 + 1)

        var desired = Vec2.zero
        var face: Double?

        if b.rushTimer > 0, let cursor {
            b.rushTimer -= dt
            let to = cursor + ring - c.position
            let d = to.length
            desired = d > 40 * s ? to.normalized * maxSpeed * 1.8 : .zero
            face = (cursor - c.position).angle
        } else {
            switch config.mode {
            case .follow:
                if let cursor {
                    let goal = cursor + ring
                    let to = goal - c.position
                    let d = to.length
                    let stopR = 55 * s, slowR = 240 * s
                    if d > stopR {
                        let k = min(1, (d - stopR) / slowR)
                        desired = to.normalized * maxSpeed * k * (0.8 + 0.2 * pulse) * (d > 600 ? 1.4 : 1)
                    }
                    face = (cursor - c.position).angle
                } else {
                    desired = wander(c, &b, maxSpeed: maxSpeed * 0.6, pulse: pulse, dt: dt, face: &face)
                }
            case .wander:
                desired = wander(c, &b, maxSpeed: maxSpeed * 0.75, pulse: pulse, dt: dt, face: &face)
            case .shy:
                if let cursor, cursor.distance(to: c.position) < 260 * s {
                    let away = (c.position - cursor).normalized
                    desired = away * maxSpeed * 1.6
                    b.waypoint = nil
                    b.pause = 0
                } else {
                    desired = wander(c, &b, maxSpeed: maxSpeed * 0.6, pulse: pulse, dt: dt, face: &face)
                }
            case .stay:
                b.lookTimer -= dt
                if b.lookTimer <= 0 {
                    b.lookTimer = rng.range(1.5, 4.5)
                    b.lookAngle = c.heading + rng.range(-1.2, 1.2)
                }
                face = b.lookAngle
            }
        }

        // Keep away from the other crawlers.
        for o in creatures where o.id != c.id {
            let d = c.position - o.position
            let r = 90 * s
            if d.length < r, d.length > 0.01 { desired += d.normalized * (r - d.length) * 4 }
        }

        // Stay on a screen: push back in near edges and gaps between displays.
        let margin = 30 * s
        let inside = onScreen(c.position, margin: margin)
        if inside.distance(to: c.position) > 0.5 {
            desired += (inside - c.position) * 6
        }
        return (desired, face)
    }

    private func wander(_ c: Creature, _ b: inout Brain, maxSpeed: Double, pulse: Double, dt: Double,
                        face: inout Double?) -> Vec2 {
        if b.pause > 0 {
            b.pause -= dt
            b.lookTimer -= dt
            if b.lookTimer <= 0 {
                b.lookTimer = rng.range(0.6, 1.8)
                b.lookAngle = c.heading + rng.range(-1.4, 1.4)
            }
            face = b.lookAngle
            return .zero
        }
        if b.waypoint == nil { b.waypoint = randomPoint(margin: 90 * scale, near: c.position) }
        let to = b.waypoint! - c.position
        if to.length < 30 * scale {
            b.waypoint = nil
            b.pause = rng.chance(0.25) ? rng.range(2, 5) : rng.range(0.2, 1.4)
            return .zero
        }
        // Curve the path a little so it doesn't beeline.
        let curve = to.normalized.rotated(sin(b.phase * 0.9) * 0.45)
        let k = min(1, to.length / (120 * scale))
        return curve * maxSpeed * (0.35 + 0.65 * pulse) * max(0.35, k)
    }
}
