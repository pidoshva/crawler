import Foundation

/// The five looks. Every design draws the same simulated skeleton differently.
public enum Design: String, CaseIterable, Codable, Sendable {
    case wire, hexapod, circuit, hud, sentinel

    public var blurb: String {
        switch self {
        case .wire: return "wireframe bones, violet blocks"
        case .hexapod: return "6 legs, hex plates, pistons"
        case .circuit: return "PCB chip, routed traces, vias"
        case .hud: return "crosshairs, dashes, telemetry"
        case .sentinel: return "radar sweep, reticle, tri-feet"
        }
    }
}

/// What a shape is painted as. Renderers map roles to colors and line styles.
public enum Role: Int, CaseIterable, Sendable {
    case hip        // thin bone-colored stroke
    case bone       // main leg stroke
    case limb       // filled, tapered leg segments
    case accent     // thin bone-colored detail stroke
    case bodyFill   // translucent body fill
    case body       // body outline
    case mark       // thin joint-colored stroke (crosshairs, rings, brackets)
    case joint      // joint-colored fill
    case foot       // joint-colored fill
    case core       // glowing center
    case hud        // text in joint color
    case silk       // webs and wrapping, thread color
}

public enum Shape: Sendable {
    case line(Vec2, Vec2)
    case poly([Vec2], closed: Bool)
    case circle(Vec2, Double)
    case text(String, Vec2)
}

/// Line style a renderer should use for a design.
public struct DesignStyle: Sendable {
    public var boneWidth: Double
    public var boneDash: [Double]?
    public var bodyWidth: Double
}

/// A frame described as shapes per role. Built in the core so the desktop overlay and
/// the terminal preview draw exactly the same creature.
public struct Sketch: Sendable {
    public var layers: [Role: [Shape]] = [:]
    public var ghosts: [[Shape]] = Array(repeating: [], count: Sketch.ghostCount)
    public static let ghostCount = 9

    mutating func add(_ r: Role, _ s: Shape) { layers[r, default: []].append(s) }

    public static func style(_ d: Design) -> DesignStyle {
        switch d {
        case .wire: return DesignStyle(boneWidth: 3, boneDash: nil, bodyWidth: 1.8)
        case .hexapod: return DesignStyle(boneWidth: 1.6, boneDash: nil, bodyWidth: 1.6)
        case .circuit: return DesignStyle(boneWidth: 2, boneDash: nil, bodyWidth: 1.4)
        case .hud: return DesignStyle(boneWidth: 1.5, boneDash: [5, 3], bodyWidth: 1.2)
        case .sentinel: return DesignStyle(boneWidth: 1.8, boneDash: nil, bodyWidth: 1.5)
        }
    }

    public init() {}

    public init(world: World, ghosts showGhosts: Bool) {
        let s = world.scale
        for c in world.creatures {
            switch world.config.design {
            case .wire: wire(c, s)
            case .hexapod: hexapod(c, s)
            case .circuit: circuit(c, s)
            case .hud: hud(c, s, time: world.time)
            case .sentinel: sentinel(c, s)
            }
            if showGhosts { ghostTrail(c, s, design: world.config.design) }
            // Energy pulse running from hip to foot right after a step lands.
            for leg in c.legs where leg.pulse < 1 {
                add(.core, .circle(Sketch.along(leg.joints, leg.pulse), (2.6 - 1.2 * leg.pulse) * s))
            }
        }
        for w in world.webs { web(w) }
        for e in world.textEffects where e.kind == .wrap { wrap(e, s) }
        for f in world.floaters where f.alpha > 0.05 { add(.hud, .text(f.text, f.position)) }
    }

    // MARK: Primitives

    /// Point at fraction t along a polyline.
    static func along(_ pts: [Vec2], _ t: Double) -> Vec2 {
        let segs = zip(pts, pts.dropFirst()).map { $0.distance(to: $1) }
        var d = segs.reduce(0, +) * clamp01(t)
        for (i, len) in segs.enumerated() {
            if d <= len || i == segs.count - 1 { return lerp(pts[i], pts[i + 1], len > 0 ? min(1, d / len) : 0) }
            d -= len
        }
        return pts.last ?? .zero
    }

    mutating func web(_ w: Web) {
        guard w.alpha > 0.05 else { return }
        let n = 9
        let angles = (0..<n).map { w.spin + Double($0) * 2 * .pi / Double(n) + 0.15 * sin(Double($0) * 2.3) }
        for a in angles {
            add(.silk, .line(w.center, w.center + Vec2.fromAngle(a, w.radius * w.spokes)))
        }
        // Spiral laid down spoke by spoke, from the outside in.
        let turns = 5.0, total = Int(Double(n) * turns)
        let laid = Int(Double(total) * w.spiral)
        guard laid > 1 else { return }
        var pts: [Vec2] = []
        for k in 0..<laid {
            let a = angles[k % n]
            let r = w.radius * (0.95 - 0.75 * Double(k) / Double(total))
            pts.append(w.center + Vec2.fromAngle(a, r))
        }
        add(.silk, .poly(pts, closed: false))
    }

    mutating func wrap(_ e: TextEffect, _ s: Double) {
        let r = e.word.rect
        let strands = Int(14 * e.progress)
        guard strands > 0, e.hold > 0.05 else { return }
        for k in 0..<strands {
            let t = (Double(k) + 0.5) / 14
            let x = r.minX - 3 * s + (r.width + 6 * s) * t
            let tilt = (k % 2 == 0 ? 1.0 : -1.0) * 6 * s
            add(.silk, .line(Vec2(x - tilt, r.minY - 3 * s), Vec2(x + tilt, r.maxY + 3 * s)))
        }
        if strands > 7 {
            add(.silk, .line(Vec2(r.minX - 4 * s, r.minY + r.height * 0.35), Vec2(r.maxX + 4 * s, r.minY + r.height * 0.4)))
            add(.silk, .line(Vec2(r.minX - 4 * s, r.minY + r.height * 0.7), Vec2(r.maxX + 4 * s, r.minY + r.height * 0.62)))
        }
    }

    static func square(_ c: Vec2, _ size: Double, _ a: Double) -> Shape { rect(c, size, size, a) }

    static func rect(_ c: Vec2, _ w: Double, _ h: Double, _ a: Double) -> Shape {
        .poly([Vec2(-w / 2, -h / 2), Vec2(w / 2, -h / 2), Vec2(w / 2, h / 2), Vec2(-w / 2, h / 2)].map { c + $0.rotated(a) },
              closed: true)
    }

    static func ngon(_ c: Vec2, _ r: Double, _ n: Int, _ a: Double) -> Shape {
        .poly((0..<n).map { c + Vec2.fromAngle(a + Double($0) * 2 * .pi / Double(n), r) }, closed: true)
    }

    static func arc(_ c: Vec2, _ r: Double, from a0: Double, to a1: Double, steps: Int = 10) -> [Vec2] {
        (0...steps).map { c + Vec2.fromAngle(lerp(a0, a1, Double($0) / Double(steps)), r) }
    }

    // MARK: wire: the reference look

    /// A spider leg as filled, tapering segments: thick femur, slimmer tibia, fine tarsus ending in a claw.
    /// `widths` are the widths at the hip, knee, ankle and tip.
    mutating func taperedLeg(_ leg: Leg, _ s: Double, widths w: [Double], claw: Bool) {
        let j = leg.joints
        for k in 0..<3 {
            let a = j[k], b = j[k + 1]
            let n = (b - a).normalized.perp
            let wa = w[k] * s / 2, wb = w[k + 1] * s / 2
            // Slight belly in the middle of each segment reads as muscle rather than a stick.
            let mid = lerp(a, b, 0.42), wm = max(wa, wb) * 1.12
            add(.limb, .poly([a + n * wa, mid + n * wm, b + n * wb, b - n * wb, mid - n * wm, a - n * wa], closed: true))
            add(.limb, .circle(b, wb))   // rounds the seam at each joint
        }
        add(.limb, .circle(j[0], w[0] * s / 2))
        if claw {
            let d = (j[3] - j[2]).normalized
            let tip = j[3] + d * (6 * s)
            add(.bone, .line(j[3], tip))
            add(.bone, .line(tip, tip - d.rotated(0.9 * leg.side) * (3.2 * s)))
        }
        // Highlight running along the femur.
        let n0 = (j[1] - j[0]).normalized.perp * (w[0] * s * 0.18)
        add(.accent, .line(lerp(j[0], j[1], 0.15) + n0, lerp(j[0], j[1], 0.8) + n0))
    }

    mutating func wire(_ c: Creature, _ s: Double) {
        for leg in c.legs {
            let j = leg.joints
            taperedLeg(leg, s, widths: [5.2, 3.8, 2.4, 1.2], claw: true)
            add(.mark, .circle(j[1], 4.6 * s))           // knuckle ring at the knee
            add(.joint, .circle(j[1], 2.6 * s))
            add(.joint, .circle(j[2], 2.2 * s))
            add(.foot, .circle(j[3], (2.8 + 2.6 * leg.lift) * s))
            if leg.lift > 0.05 { add(.mark, .circle(j[3], (4 + 7 * leg.lift) * s)) }   // lift ripple
            add(.hip, Sketch.square(j[1], (8 + 3 * leg.lift) * s, c.heading + Double(leg.pair) * 0.35))
        }
        let pulse = 1 + 0.25 * c.excitement * sin(c.age * 30)
        add(.bodyFill, Sketch.square(c.head, 30 * s, c.heading))
        add(.body, Sketch.square(c.head, 30 * s, c.heading))
        add(.body, Sketch.square(c.head, 17 * s, c.heading))
        add(.body, Sketch.square(c.position, 22 * s, c.heading + .pi / 4))
        add(.body, Sketch.square(c.abdomen, 34 * s, c.abdomenAngle + 0.12 * sin(c.age * 3)))
        add(.accent, Sketch.square(c.position, 34 * s, c.heading + 0.2))
        add(.accent, Sketch.square(c.abdomen, 20 * s, c.abdomenAngle - 0.3))
        add(.core, .circle(c.position, 6.5 * s * pulse))
        add(.core, .circle(c.head + c.forward * (9 * s), 2.6 * s))
    }

    // MARK: hexapod: armored plates, hydraulic legs

    mutating func hexapod(_ c: Creature, _ s: Double) {
        for leg in c.legs {
            let j = leg.joints
            for k in 0..<2 {   // twin-rail pistons on the upper segments
                let d = (j[k + 1] - j[k]).normalized.perp * (2.2 * s)
                add(.bone, .line(j[k] + d, j[k + 1] + d))
                add(.bone, .line(j[k] - d, j[k + 1] - d))
                add(.accent, .line(lerp(j[k], j[k + 1], 0.45), lerp(j[k], j[k + 1], 0.55)))
            }
            add(.bone, .line(j[2], j[3]))
            add(.joint, Sketch.ngon(j[1], 4.4 * s, 6, c.heading))
            add(.joint, Sketch.ngon(j[2], 3.6 * s, 6, c.heading))
            let dir = (j[3] - j[2]).normalized
            add(.foot, .poly([j[3] + dir * (4 * s), j[3] + dir.perp * (3.5 * s) - dir * (2 * s),
                              j[3] - dir.perp * (3.5 * s) - dir * (2 * s)], closed: true))
            if leg.lift > 0.05 { add(.mark, .circle(j[3], (5 + 6 * leg.lift) * s)) }
            add(.hip, Sketch.ngon(j[0], 4 * s, 6, c.heading + .pi / 6))
        }
        let a = c.heading
        add(.bodyFill, Sketch.ngon(c.position, 20 * s, 6, a))
        add(.body, Sketch.ngon(c.position, 20 * s, 6, a))
        add(.body, Sketch.ngon(c.head, 11 * s, 6, a))
        add(.body, Sketch.ngon(c.abdomen, 17 * s, 6, c.abdomenAngle))
        add(.accent, Sketch.ngon(c.abdomen, 10 * s, 6, c.abdomenAngle + .pi / 6))
        for k in 0..<6 {   // panel seams
            add(.accent, .line(c.position + Vec2.fromAngle(a + Double(k) * .pi / 3, 8 * s),
                               c.position + Vec2.fromAngle(a + Double(k) * .pi / 3, 19 * s)))
        }
        add(.core, .circle(c.position, 4.5 * s * (1 + 0.3 * c.excitement)))
        for side in [-1.0, 1.0] {   // twin sensors
            add(.core, .circle(c.head + c.forward * (8 * s) + c.right * (side * 4 * s), 1.8 * s))
        }
    }

    // MARK: circuit: a chip walking on routed traces

    /// Route a→b as a PCB trace: axis-aligned run, then a 45° run, in the body's frame.
    static func trace(_ a: Vec2, _ b: Vec2, fwd: Vec2, right: Vec2) -> [Vec2] {
        let d = b - a
        let lx = d.dot(fwd), ly = d.dot(right)
        let diag = min(abs(lx), abs(ly))
        let straight: Vec2 = abs(lx) > abs(ly)
            ? fwd * ((abs(lx) - diag) * (lx < 0 ? -1 : 1))
            : right * ((abs(ly) - diag) * (ly < 0 ? -1 : 1))
        return [a, a + straight, b]
    }

    mutating func circuit(_ c: Creature, _ s: Double) {
        let f = c.forward, r = c.right
        for leg in c.legs {
            let j = leg.joints
            var pts = [j[0]]
            for k in 0..<3 { pts += Sketch.trace(j[k], j[k + 1], fwd: f, right: r).dropFirst() }
            add(.bone, .poly(pts, closed: false))
            for k in 1...2 {   // vias
                add(.mark, .circle(j[k], 4.6 * s))
                add(.joint, .circle(j[k], 1.9 * s))
            }
            add(.foot, Sketch.square(j[3], (7 + 3 * leg.lift) * s, c.heading))
        }
        let a = c.heading
        add(.bodyFill, Sketch.rect(c.position, 40 * s, 30 * s, a))
        add(.body, Sketch.rect(c.position, 40 * s, 30 * s, a))
        add(.accent, Sketch.rect(c.position, 26 * s, 18 * s, a))
        for k in 0..<5 {   // pins along both long edges
            let x = (Double(k) - 2) * 7 * s
            for side in [-1.0, 1.0] {
                let base = c.position + f * x + r * (side * 15 * s)
                add(.accent, .line(base, base + r * (side * 5 * s)))
            }
        }
        add(.body, Sketch.rect(c.abdomen, 24 * s, 20 * s, c.abdomenAngle))
        add(.accent, .line(c.abdomen - Vec2.fromAngle(c.abdomenAngle, 8 * s), c.abdomen + Vec2.fromAngle(c.abdomenAngle, 8 * s)))
        add(.body, Sketch.square(c.head + f * (4 * s), 13 * s, a))
        add(.core, .circle(c.position + f * (13 * s) - r * (9 * s), 2.2 * s))   // pin-1 dot
        add(.core, .circle(c.position, 3.6 * s * (1 + 0.4 * c.excitement)))
    }

    // MARK: hud: targeting overlay with live telemetry

    mutating func hud(_ c: Creature, _ s: Double, time: Double) {
        for leg in c.legs {
            let j = leg.joints
            add(.bone, .poly(j, closed: false))
            for k in 1...2 {
                let h = 4.5 * s
                add(.mark, .line(j[k] - Vec2(h, 0), j[k] + Vec2(h, 0)))
                add(.mark, .line(j[k] - Vec2(0, h), j[k] + Vec2(0, h)))
            }
            add(.mark, .circle(j[3], (5 + 3 * leg.lift) * s))
            add(.foot, .circle(j[3], 1.8 * s))
        }
        let a = c.heading
        add(.body, Sketch.square(c.position, 22 * s, a + .pi / 4))
        add(.body, Sketch.square(c.head, 14 * s, a))
        add(.body, .circle(c.abdomen, 13 * s))
        add(.accent, .line(c.head + c.forward * (10 * s), c.head + c.forward * (40 * s)))   // heading vector
        add(.core, .circle(c.position, 3 * s))

        // Corner brackets around the target, breathing slightly.
        let R = (62 + 4 * sin(time * 4)) * s, L = 14 * s
        for (sx, sy) in [(-1.0, -1.0), (1, -1), (1, 1), (-1, 1)] {
            let corner = c.position + Vec2(sx * R, sy * R)
            add(.mark, .poly([corner - Vec2(sx * L, 0), corner, corner - Vec2(0, sy * L)], closed: false))
        }
        let hdg = Int((a * 180 / .pi + 450).truncatingRemainder(dividingBy: 360))
        let readout = String(format: "TGT-%02d  X%04d Y%04d", c.id + 1, Int(max(0, c.position.x)), Int(max(0, c.position.y)))
        let readout2 = String(format: "HDG %03d°  SPD %03d", hdg, Int(c.speed))
        add(.hud, .text(readout, c.position + Vec2(R + 6 * s, -R)))
        add(.hud, .text(readout2, c.position + Vec2(R + 6 * s, -R + 13 * s)))
    }

    // MARK: sentinel: radar drone

    mutating func sentinel(_ c: Creature, _ s: Double) {
        for leg in c.legs {
            let j = leg.joints
            taperedLeg(leg, s, widths: [3.6, 2.6, 1.6, 0.8], claw: false)
            for k in 1...2 {
                let d = (j[k + 1] - j[k]).normalized.perp * (3.5 * s)
                add(.accent, .line(j[k] - d, j[k] + d))
            }
            let dir = (j[3] - j[2]).normalized
            let tip = j[3] + dir * (5 * s)
            add(.foot, .poly([tip, j[3] - dir * (3 * s) + dir.perp * (4 * s), j[3] - dir * (3 * s) - dir.perp * (4 * s)], closed: true))
        }
        let sweep = c.age * 3.2
        add(.body, .circle(c.position, 19 * s))
        add(.accent, .circle(c.position, 12 * s))
        add(.bodyFill, .poly([c.position] + Sketch.arc(c.position, 19 * s, from: sweep - 0.9, to: sweep, steps: 8), closed: true))
        add(.mark, .line(c.position, c.position + Vec2.fromAngle(sweep, 19 * s)))
        let f = c.forward
        add(.body, .poly([c.head + f * (8 * s), c.head - f * (4 * s) + c.right * (7 * s), c.head - f * (4 * s) - c.right * (7 * s)], closed: true))
        add(.body, .circle(c.abdomen, 9 * s))
        add(.core, .circle(c.position, 3.4 * s * (1 + 0.4 * c.excitement)))

        // Reticle: four arcs slowly counter-rotating.
        let R = 46 * s, spin = -c.age * 0.8
        for k in 0..<4 {
            let a0 = spin + Double(k) * .pi / 2 + 0.25
            add(.mark, .poly(Sketch.arc(c.position, R, from: a0, to: a0 + 0.9, steps: 8), closed: false))
        }
    }

    // MARK: afterimages

    mutating func ghostTrail(_ c: Creature, _ s: Double, design: Design) {
        for (i, g) in c.ghosts.enumerated() where i < Sketch.ghostCount {
            let grow = 1 + Double(i) * 0.1
            let spin = Double(i) * 0.13 * (c.id % 2 == 0 ? 1 : -1)
            switch design {
            case .wire:
                ghosts[i].append(Sketch.square(g.head, 30 * s * grow, g.heading + spin))
                ghosts[i].append(Sketch.square(g.abdomen, 40 * s * grow, g.abdomenAngle - spin))
                ghosts[i].append(Sketch.square(g.thorax, 46 * s * grow, g.heading + .pi / 4 + spin * 1.5))
            case .hexapod:
                ghosts[i].append(Sketch.ngon(g.thorax, 24 * s * grow, 6, g.heading + spin))
                ghosts[i].append(Sketch.ngon(g.abdomen, 20 * s * grow, 6, g.abdomenAngle - spin))
            case .circuit:
                ghosts[i].append(Sketch.rect(g.thorax, 44 * s * grow, 34 * s * grow, g.heading))
            case .hud:
                ghosts[i].append(Sketch.square(g.thorax, 26 * s * grow, g.heading + .pi / 4))
            case .sentinel:
                ghosts[i].append(.circle(g.thorax, 22 * s * grow))
            }
        }
    }
}
