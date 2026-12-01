import Foundation

/// One leg: three bones solved with FABRIK, feet planted in world space and
/// stepped one gait-group at a time so the walk reads like a real spider.
public final class Leg {
    public let side: Double          // -1 left, +1 right
    public let pair: Int             // 0 = front
    public let hipLocal: Vec2        // body frame: x forward, y right
    public let restLocal: Vec2       // where the foot wants to sit, body frame
    public let lengths: [Double]
    public let reach: Double
    let bendSign: Double             // knees bulge forward (+1) or backward (-1)

    public internal(set) var foot = Vec2.zero
    public internal(set) var joints: [Vec2] = [.zero, .zero, .zero, .zero]
    public internal(set) var stepping = false
    public internal(set) var lift = 0.0      // 0 planted ... 1 top of the arc

    var from = Vec2.zero
    var to = Vec2.zero
    var t = 0.0
    var duration = 0.15
    var jitter = Vec2.zero
    /// 1 right after the foot lands, used for the energy pulse that runs down the leg.
    public internal(set) var pulse = 1.0

    init(side: Double, pair: Int, pairs: Int, scale s: Double) {
        self.side = side
        self.pair = pair
        let t = pairs == 1 ? 0.5 : Double(pair) / Double(pairs - 1)
        hipLocal = Vec2(lerp(9, -9, t) * s, side * 7 * s)
        let f = 0.92 + 0.24 * abs(2 * t - 1)               // front & back pairs are longest
        let L = 108 * s * f
        let a = lerp(0.55, 2.5, t)                        // fan from forward to backward
        restLocal = hipLocal + Vec2(cos(a), side * sin(a)) * (L * 0.72)
        lengths = [0.34 * L, 0.40 * L, 0.30 * L]
        reach = lengths.reduce(0, +)
        bendSign = t < 0.5 ? 1 : -1
    }
}

/// Body pose snapshot, used to draw the afterimage squares.
public struct Pose: Sendable {
    public var thorax, head, abdomen: Vec2
    public var heading, abdomenAngle: Double
}

public final class Creature {
    public let id: Int
    public let scale: Double
    public internal(set) var legs: [Leg] = []
    public let pairs: Int

    public internal(set) var position: Vec2
    public internal(set) var velocity = Vec2.zero
    public internal(set) var heading: Double
    public internal(set) var head = Vec2.zero
    public internal(set) var abdomen = Vec2.zero
    public internal(set) var ghosts: [Pose] = []
    public internal(set) var age = 0.0
    public internal(set) var excitement = 0.0   // 0..1, pulses after a summon/burst

    var ghostClock = 0.0
    var brain = Brain()
    /// Feet the pet behaviour is placing by hand this frame (grooming, holding a word).
    var overrides: [Int: Vec2] = [:]
    /// 0 standing ... 1 curled up asleep.
    public internal(set) var crouch = 0.0

    public var forward: Vec2 { Vec2.fromAngle(heading) }
    public var right: Vec2 { Vec2(-sin(heading), cos(heading)) }
    public var abdomenAngle: Double { (position - abdomen).angle }
    public var speed: Double { velocity.length }

    public func toWorld(_ local: Vec2) -> Vec2 {
        position + forward * local.x + right * local.y
    }

    public init(id: Int, legs legCount: Int, scale: Double, at p: Vec2, heading h: Double) {
        self.id = id
        self.scale = scale
        position = p
        heading = h
        pairs = max(2, legCount / 2)
        for pair in 0..<pairs {
            for side in [-1.0, 1.0] {
                legs.append(Leg(side: side, pair: pair, pairs: pairs, scale: scale))
            }
        }
        abdomen = toWorld(Vec2(-30 * scale, 0))
        head = toWorld(Vec2(20 * scale, 0))
        resetFeet()
    }

    /// Put every foot at its rest spot (used on spawn and teleport).
    func resetFeet() {
        for leg in legs {
            leg.foot = toWorld(leg.restLocal)
            leg.stepping = false
            leg.lift = 0
            leg.joints = solve(leg)
        }
    }

    func teleport(to p: Vec2, heading h: Double) {
        position = p
        heading = h
        velocity = .zero
        abdomen = toWorld(Vec2(-30 * scale, 0))
        ghosts.removeAll()
        resetFeet()
    }

    // Index helpers: legs are stored pair-major, left then right.
    private func leg(_ pair: Int, _ side: Double) -> Leg? {
        guard pair >= 0, pair < pairs else { return nil }
        return legs[pair * 2 + (side > 0 ? 1 : 0)]
    }

    private func canStep(_ l: Leg) -> Bool {
        if let n = leg(l.pair - 1, l.side), n.stepping { return false }
        if let n = leg(l.pair + 1, l.side), n.stepping { return false }
        if let n = leg(l.pair, -l.side), n.stepping { return false }
        return true
    }

    private func target(for l: Leg, lead: Double) -> Vec2 {
        let rest = crouch > 0 ? lerp(l.restLocal, l.hipLocal, 0.5 * crouch) : l.restLocal
        return toWorld(rest) + velocity * lead + l.jitter
    }

    /// Advance one frame. `desired` is the velocity the brain wants; `face` an optional heading to turn toward when still.
    func update(dt: Double, desired: Vec2, face: Double?, rng: inout RNG, events: inout [CrawlEvent]) {
        age += dt
        excitement = max(0, excitement - dt * 0.5)

        // Body motion: limited acceleration, then turn toward travel direction.
        let accel = 1300 * (0.6 + 0.4 * scale)
        velocity += (desired - velocity).clampedLength(accel * dt)
        position += velocity * dt

        let sp = velocity.length
        var targetHeading = heading
        if sp > 14 * scale { targetHeading = velocity.angle } else if let f = face { targetHeading = f }
        let turnRate = sp > 14 * scale ? 7.0 : 3.2
        let d = angleDelta(heading, targetHeading)
        heading += max(-turnRate * dt, min(turnRate * dt, d))

        // Head is rigid; the abdomen trails on a soft hinge and swings on turns.
        head = toWorld(Vec2(20 * scale, 0))
        let behind = -forward
        var dir = (abdomen - position).normalized
        if dir == .zero { dir = behind }
        dir = lerp(dir, behind, 1 - exp(-dt * 4)).normalized
        abdomen = position + dir * (30 * scale)

        // Gait: legs furthest from where they want to be step first, if their neighbours are planted.
        let lead = 0.16
        let threshold = 0.27 * legs[0].reach
        let order = legs.indices.sorted {
            legs[$0].foot.distance(to: target(for: legs[$0], lead: lead)) >
            legs[$1].foot.distance(to: target(for: legs[$1], lead: lead))
        }
        let maxStepping = pairs
        var steppingCount = legs.filter(\.stepping).count
        for i in order {
            let l = legs[i]
            guard !l.stepping, overrides[i] == nil else { continue }
            let err = l.foot.distance(to: target(for: l, lead: lead))
            let overstretched = l.foot.distance(to: toWorld(l.hipLocal)) > l.reach * 0.97
            if (err > threshold && canStep(l) && steppingCount < maxStepping) || overstretched {
                l.stepping = true
                l.t = 0
                l.from = l.foot
                l.duration = max(0.075, min(0.17, 0.17 - sp / 2400))
                l.jitter = Vec2(rng.range(-3, 3), rng.range(-3, 3)) * scale
                steppingCount += 1
            }
        }

        // Idle fidget: when still, now and then lift a foot and resettle it.
        if sp < 6 * scale && steppingCount == 0 && rng.chance(dt * 0.9) {
            let l = legs[rng.int(legs.count)]
            l.stepping = true
            l.t = 0
            l.from = l.foot
            l.duration = 0.2
            l.jitter = Vec2(rng.range(-7, 7), rng.range(-7, 7)) * scale
        }

        for (i, l) in legs.enumerated() {
            l.pulse = min(1, l.pulse + dt * 3.5)
            guard let p = overrides[i] else { continue }
            l.stepping = false
            l.foot = lerp(l.foot, p, 1 - exp(-dt * 16))
            l.lift = 0.6
        }
        for (i, l) in legs.enumerated() where overrides[i] == nil && !l.stepping && l.lift > 0 {
            l.lift = max(0, l.lift - dt * 4)
        }

        for l in legs where l.stepping {
            l.t += dt / l.duration
            l.to = target(for: l, lead: lead) + velocity * (l.duration * 0.35)
            let e = smoothstep(l.t)
            l.lift = sin(.pi * clamp01(l.t))
            let outward = (lerp(l.from, l.to, e) - toWorld(l.hipLocal)).normalized
            l.foot = lerp(l.from, l.to, e) + outward * (5 * scale * l.lift)
            if l.t >= 1 {
                l.stepping = false
                l.lift = 0
                l.foot = l.to
                l.pulse = 0
                events.append(.step(creature: id, at: l.foot, side: l.side, pair: l.pair, pairs: pairs,
                                    soft: sp < 6 * scale))
            }
        }

        for l in legs { l.joints = solve(l) }

        ghostClock += dt
        if ghostClock > 0.045 {
            ghostClock = 0
            ghosts.insert(Pose(thorax: position, head: head, abdomen: abdomen,
                               heading: heading, abdomenAngle: abdomenAngle), at: 0)
            if ghosts.count > 9 { ghosts.removeLast() }
        }
    }

    /// Three-bone FABRIK, seeded with an arch so the knees always bend away from the body's middle.
    func solve(_ l: Leg) -> [Vec2] {
        let hip = toWorld(l.hipLocal)
        let target = l.foot
        let lens = l.lengths
        let total = l.reach
        let d = target - hip
        let dist = d.length
        let dn = dist > 1e-6 ? d / dist : forward

        if dist >= total * 0.999 {
            return [hip, hip + dn * lens[0], hip + dn * (lens[0] + lens[1]), hip + dn * total]
        }

        // Arch away from the body: mostly sideways, a little toward the leg's own end (front/back).
        let outward = (right * l.side + forward * (0.35 * l.bendSign)).normalized
        var n = d.perp.normalized
        if n.dot(outward) < 0 { n = -n }
        let h = 0.5 * (total * total - dist * dist).squareRoot() * (1 + 0.35 * l.lift)
        var p = [hip, hip + d * 0.28 + n * (h * 0.9), hip + d * 0.66 + n * (h * 0.7), target]

        for _ in 0..<8 {
            p[3] = target
            for i in stride(from: 2, through: 0, by: -1) {
                p[i] = p[i + 1] + (p[i] - p[i + 1]).normalized * lens[i]
            }
            p[0] = hip
            for i in 0..<3 {
                p[i + 1] = p[i] + (p[i + 1] - p[i]).normalized * lens[i]
            }
        }
        return p
    }
}

public enum CrawlEvent: Sendable {
    case step(creature: Int, at: Vec2, side: Double, pair: Int, pairs: Int, soft: Bool)
    case tag(at: Vec2)
    case thread(from: Vec2, to: Vec2)
    case summon(at: Vec2)
    case scatter
    case chomp(at: Vec2)
    case webTick(at: Vec2)
    case purr(at: Vec2)
    case groom(at: Vec2)
    case snore(at: Vec2)
}
