import Foundation

/// What a crawler does with itself when nothing is asking it to move.
enum Activity: Equatable {
    case none
    case groom(until: Double)
    case web(until: Double)
    case approach(word: ScreenWord, kind: TextEffect.Kind)   // walking to a word
    case working(until: Double)                             // eating/wrapping a word it reached
    case sleep
}

/// A real word being played with: eaten letter by letter, or wrapped in silk.
public struct TextEffect: Sendable {
    public enum Kind: Sendable, Equatable { case eat, wrap }
    public var kind: Kind
    public var word: ScreenWord
    public var age = 0.0
    public var owner: Int
    public static let life = 5.5

    /// 0 → 1 while the word is consumed or wrapped.
    public var progress: Double { smoothstep(age / (kind == .eat ? 1.8 : 2.2)) }
    /// 1 while held, then fades to 0 as the word comes back.
    public var hold: Double { 1 - smoothstep((age - (TextEffect.life - 1.4)) / 1.4) }
    /// Crumbs flying off the bite: (position, size), in global coordinates.
    public func crumbs(scale s: Double) -> [(Vec2, Double)] {
        guard kind == .eat, age < 2.6 else { return [] }
        let r = word.rect
        return (0..<7).compactMap { i in
            let born = Double(i) * 0.25
            let t = age - born
            guard t > 0, t < 0.8 else { return nil }
            let x = r.minX + r.width * min(1, born / 1.8)
            let drift = (Double((i * 37) % 11) - 5) * 4 * s
            return (Vec2(x + drift * t, r.minY + r.height * 0.6 + 120 * s * t * t), 2.2 * s * (1 - t))
        }
    }
}

/// A web spun around a resting crawler.
public struct Web: Sendable {
    public var center: Vec2
    public var radius: Double
    public var age = 0.0
    public var owner: Int
    public var spin: Double
    public static let life = 9.0
    public var alpha: Double { 1 - smoothstep((age - (Web.life - 1.5)) / 1.5) }
    public var spokes: Double { smoothstep(age / 1.0) }
    public var spiral: Double { smoothstep((age - 0.8) / 3.2) }
}

/// Little glyphs that drift up and fade (z's while sleeping, sparkles when petted).
public struct Floater: Sendable {
    public var text: String
    public var position: Vec2
    public var velocity: Vec2
    public var age = 0.0
    public var life: Double
    public var alpha: Double { clamp01(age / 0.2) * clamp01((life - age) / 0.6) }
}

extension World {
    /// Pet behaviour layered on top of normal steering. Runs every frame per crawler.
    func pet(_ c: Creature, _ b: inout Brain, cursor: Vec2?, desired: inout Vec2, face: inout Double?,
             dt: Double, events: inout [CrawlEvent]) {
        let s = scale
        c.overrides.removeAll()
        c.crouch = max(0, c.crouch - dt * 2)

        // Petting: the cursor wiggling on the body.
        if let cursor, cursor.distance(to: c.position) < 46 * s, cursorStill == 0, c.speed < 30 * s {
            b.petting += dt
            if b.petting > 0.25 {
                b.petting = 0
                c.excitement = 1
                if b.activity == .sleep { b.activity = .none; b.idle = 0 }
                floaters.append(Floater(text: "✦", position: c.position + Vec2(rng.range(-18, 18), -14) * s,
                                        velocity: Vec2(rng.range(-20, 20), -50) * s, life: 1))
                events.append(.purr(at: c.position))
            }
        }

        // Moving on purpose interrupts whatever it was doing (unless it is walking to a word).
        let busyWithWord: Bool = { if case .approach = b.activity { return true }; if case .working = b.activity { return true }; return false }()
        let userWantsMotion = (config.mode == .follow && cursorStill < 1.2 && desired.length > 8 * s) || b.rushTimer > 0
        if userWantsMotion || (desired.length > 12 * s && !busyWithWord) {
            if b.activity != .none { b.activity = .none }
            b.idle = 0
            return
        }
        b.idle += dt

        switch b.activity {
        case .none:
            guard b.idle > 2.5, rng.chance(dt * 0.8) else {
                if b.idle > 28 { b.activity = .sleep }
                return
            }
            let busy = textEffects.map(\.word)
            let near = words.filter { w in
                w.text.count >= 3 && w.rect.center.distance(to: c.position) < 260 * s &&
                    !busy.contains(w) && w.rect.width < 260 * s
            }
            let roll = rng.unit()
            if !near.isEmpty && roll < 0.5 && config.highlights && config.mode != .stay {
                b.activity = .approach(word: rng.pick(near), kind: rng.chance(0.6) ? .eat : .wrap)
            } else if roll < 0.75 {
                b.activity = .groom(until: time + rng.range(1.8, 3.2))
            } else if config.threads {
                b.activity = .web(until: time + Web.life - 1)
                webs.append(Web(center: c.position, radius: rng.range(70, 100) * s, owner: c.id, spin: rng.range(0, 1)))
                if webs.count > 3 { webs.removeFirst() }
            }

        case let .groom(until):
            if time > until { b.activity = .none; b.idle = 0; return }
            let ph = time * 15
            for side in [-1.0, 1.0] {
                let i = side < 0 ? 0 : 1    // front pair
                let p = c.head + c.forward * ((9 + 4 * sin(ph + side)) * s) + c.right * (side * (5 + 3 * cos(ph)) * s)
                c.overrides[i] = p
            }
            if Int(ph / .pi) != Int((ph - dt * 15) / .pi) { events.append(.groom(at: c.head)) }

        case let .web(until):
            if time > until { b.activity = .none; b.idle = 0; return }
            face = c.heading + dt * 1.6       // slowly turns while spinning
            if rng.chance(dt * 7) {
                let a = rng.range(-.pi, .pi)
                events.append(.webTick(at: c.position + Vec2.fromAngle(a, 60 * s)))
            }

        case let .approach(word, kind):
            let center = word.rect.center
            let side = (c.position - center).normalized
            let goal = center + (side == .zero ? Vec2(0, 1) : side) * (word.rect.width / 2 + 34 * s)
            let to = goal - c.position
            if b.idle > 12 { b.activity = .none; b.idle = 0; return }   // couldn't get there
            if to.length > 10 * s {
                desired = to.normalized * min(150 * config.speed, to.length * 3)
                face = to.angle
            } else {
                textEffects.append(TextEffect(kind: kind, word: word, owner: c.id))
                b.activity = .working(until: time + (kind == .eat ? 2.0 : 2.4))
                b.workWord = word
                b.workKind = kind
                if kind == .eat { tags.removeAll { $0.rect == word.rect } }
            }

        case let .working(until):
            guard let word = b.workWord else { b.activity = .none; return }
            let center = word.rect.center
            face = (center - c.position).angle
            let k = clamp01(1 - (until - time) / 2.0)
            // Front legs hold the word; for wrapping they sweep around it.
            let reachX = word.rect.width / 2
            for (i, side) in [(0, -1.0), (1, 1.0)] {
                if b.workKind == .eat {
                    let x = lerp(word.rect.minX, word.rect.maxX, k)
                    c.overrides[i] = Vec2(x, word.rect.minY + word.rect.height * (side < 0 ? 0.1 : 0.9))
                } else {
                    let a = time * 9 + (side < 0 ? 0 : .pi)
                    c.overrides[i] = center + Vec2(cos(a) * (reachX + 4 * s), sin(a) * (word.rect.height / 2 + 4 * s))
                }
            }
            if b.workKind == .eat, rng.chance(dt * 9) { events.append(.chomp(at: center)) }
            if b.workKind == .wrap, rng.chance(dt * 10) { events.append(.webTick(at: center)) }
            if time > until { b.activity = .none; b.idle = 0; b.workWord = nil }

        case .sleep:
            c.crouch = min(1, c.crouch + dt * 2.5)
            face = c.heading
            b.snore -= dt
            if b.snore <= 0 {
                b.snore = 2.6
                floaters.append(Floater(text: "z", position: c.head + Vec2(8, -12) * s,
                                        velocity: Vec2(14, -26) * s, life: 2.4))
                events.append(.snore(at: c.position))
            }
            if cursorStill == 0 && config.mode == .follow && cursor.map({ $0.distance(to: c.position) < 400 * s }) == true {
                b.activity = .none
                b.idle = 0
                c.excitement = 1
            }
        }
    }

    func ageEffects(_ dt: Double) {
        for i in textEffects.indices { textEffects[i].age += dt }
        textEffects.removeAll { $0.age >= TextEffect.life }
        for i in webs.indices { webs[i].age += dt }
        webs.removeAll { $0.age >= Web.life }
        for i in floaters.indices {
            floaters[i].age += dt
            floaters[i].position += floaters[i].velocity * dt
            floaters[i].velocity = floaters[i].velocity * (1 - dt * 0.8)
        }
        floaters.removeAll { $0.age >= $0.life }
    }
}
