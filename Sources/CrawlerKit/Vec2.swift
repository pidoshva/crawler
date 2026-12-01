import Foundation

/// 2D vector in screen space (x right, y down).
public struct Vec2: Equatable, Sendable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    public static let zero = Vec2(0, 0)

    public var length: Double { (x * x + y * y).squareRoot() }
    public var lengthSquared: Double { x * x + y * y }
    public var angle: Double { atan2(y, x) }
    public var normalized: Vec2 {
        let l = length
        return l > 1e-9 ? Vec2(x / l, y / l) : .zero
    }
    /// Perpendicular, rotated +90° (in y-down space this points to the right of the direction).
    public var perp: Vec2 { Vec2(-y, x) }

    public static func fromAngle(_ a: Double, _ len: Double = 1) -> Vec2 { Vec2(cos(a) * len, sin(a) * len) }

    public func rotated(_ a: Double) -> Vec2 {
        let c = cos(a), s = sin(a)
        return Vec2(x * c - y * s, x * s + y * c)
    }
    public func dot(_ o: Vec2) -> Double { x * o.x + y * o.y }
    public func distance(to o: Vec2) -> Double { (self - o).length }
    public func clampedLength(_ maxLen: Double) -> Vec2 {
        let l = length
        return l > maxLen ? self * (maxLen / l) : self
    }

    public static func + (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x + b.x, a.y + b.y) }
    public static func - (a: Vec2, b: Vec2) -> Vec2 { Vec2(a.x - b.x, a.y - b.y) }
    public static func * (a: Vec2, k: Double) -> Vec2 { Vec2(a.x * k, a.y * k) }
    public static func / (a: Vec2, k: Double) -> Vec2 { Vec2(a.x / k, a.y / k) }
    public static prefix func - (a: Vec2) -> Vec2 { Vec2(-a.x, -a.y) }
    public static func += (a: inout Vec2, b: Vec2) { a = a + b }
    public static func -= (a: inout Vec2, b: Vec2) { a = a - b }
}

/// Axis-aligned rectangle in the same space as Vec2.
public struct Box: Equatable, Sendable {
    public var minX, minY, maxX, maxY: Double
    public init(x: Double, y: Double, width: Double, height: Double) {
        minX = x; minY = y; maxX = x + width; maxY = y + height
    }
    public var width: Double { maxX - minX }
    public var height: Double { maxY - minY }
    public var center: Vec2 { Vec2((minX + maxX) / 2, (minY + maxY) / 2) }
    public func contains(_ p: Vec2) -> Bool { p.x >= minX && p.x <= maxX && p.y >= minY && p.y <= maxY }
    public func inset(_ d: Double) -> Box {
        Box(x: minX + d, y: minY + d, width: max(0, width - 2 * d), height: max(0, height - 2 * d))
    }
    public func clamp(_ p: Vec2) -> Vec2 {
        Vec2(min(max(p.x, minX), maxX), min(max(p.y, minY), maxY))
    }
}

@inlinable public func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
@inlinable public func lerp(_ a: Vec2, _ b: Vec2, _ t: Double) -> Vec2 { a + (b - a) * t }
@inlinable public func clamp01(_ t: Double) -> Double { min(1, max(0, t)) }
@inlinable public func smoothstep(_ t: Double) -> Double { let x = clamp01(t); return x * x * (3 - 2 * x) }

/// Shortest signed difference between two angles, in (-pi, pi].
public func angleDelta(_ from: Double, _ to: Double) -> Double {
    var d = (to - from).truncatingRemainder(dividingBy: 2 * .pi)
    if d > .pi { d -= 2 * .pi }
    if d < -.pi { d += 2 * .pi }
    return d
}

/// Small deterministic RNG so the simulation can be seeded (tests, previews).
public struct RNG: Sendable {
    private var state: UInt64
    public init(seed: UInt64 = UInt64(Date().timeIntervalSince1970 * 1000)) { state = seed &+ 0x9E3779B97F4A7C15 }
    public mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    /// Uniform in [0, 1).
    public mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    public mutating func range(_ lo: Double, _ hi: Double) -> Double { lo + (hi - lo) * unit() }
    public mutating func int(_ n: Int) -> Int { Int(next() % UInt64(max(1, n))) }
    public mutating func chance(_ p: Double) -> Bool { unit() < p }
    public mutating func pick<T>(_ a: [T]) -> T { a[int(a.count)] }
}
