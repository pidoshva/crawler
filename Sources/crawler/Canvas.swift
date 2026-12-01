import Foundation
import CrawlerKit

/// A braille canvas: every terminal cell holds a 2×4 grid of dots, so a 40×16 box gives
/// 80×64 "pixels". Draws the same Sketch the desktop overlay draws.
struct Canvas {
    let cols: Int
    let rows: Int
    private var dots: [UInt8]
    private var colors: [RGB?]
    private var priority: [Int]
    private var overlay: [String?]       // a full styled cell (text, highlights) that wins over dots
    private var background: [Character?]  // dim text behind everything

    init(cols: Int, rows: Int) {
        self.cols = cols
        self.rows = rows
        dots = Array(repeating: 0, count: cols * rows)
        colors = Array(repeating: nil, count: cols * rows)
        priority = Array(repeating: -1, count: cols * rows)
        overlay = Array(repeating: nil, count: cols * rows)
        background = Array(repeating: nil, count: cols * rows)
    }

    var dotWidth: Int { cols * 2 }
    var dotHeight: Int { rows * 4 }

    private static let bits: [[UInt8]] = [[0x01, 0x08], [0x02, 0x10], [0x04, 0x20], [0x40, 0x80]]

    mutating func plot(_ x: Int, _ y: Int, _ c: RGB, _ p: Int) {
        guard x >= 0, y >= 0, x < dotWidth, y < dotHeight else { return }
        let i = (y / 4) * cols + x / 2
        dots[i] |= Canvas.bits[y % 4][x % 2]
        if p >= priority[i] { priority[i] = p; colors[i] = c }
    }

    mutating func line(_ a: Vec2, _ b: Vec2, _ c: RGB, _ p: Int, dash: Bool = false) {
        var x0 = Int(a.x.rounded()), y0 = Int(a.y.rounded())
        let x1 = Int(b.x.rounded()), y1 = Int(b.y.rounded())
        let dx = abs(x1 - x0), dy = -abs(y1 - y0)
        let sx = x0 < x1 ? 1 : -1, sy = y0 < y1 ? 1 : -1
        var err = dx + dy, n = 0
        while true {
            if !dash || (n / 2) % 2 == 0 { plot(x0, y0, c, p) }
            n += 1
            if x0 == x1 && y0 == y1 { break }
            let e2 = 2 * err
            if e2 >= dy { err += dy; x0 += sx }
            if e2 <= dx { err += dx; y0 += sy }
            if n > 4000 { break }
        }
    }

    mutating func circle(_ c: Vec2, _ r: Double, _ col: RGB, _ p: Int, fill: Bool) {
        if fill && r < 1.6 { plot(Int(c.x.rounded()), Int(c.y.rounded()), col, p); return }
        if fill {
            let ri = Int(ceil(r))
            for dy in -ri...ri { for dx in -ri...ri where Double(dx * dx + dy * dy) <= r * r {
                plot(Int(c.x.rounded()) + dx, Int(c.y.rounded()) + dy, col, p)
            } }
        } else {
            let n = max(8, Int(r * 4))
            for k in 0..<n {
                line(c + Vec2.fromAngle(Double(k) / Double(n) * 2 * .pi, r),
                     c + Vec2.fromAngle(Double(k + 1) / Double(n) * 2 * .pi, r), col, p)
            }
        }
    }

    mutating func text(_ s: String, col: Int, row: Int, fg: RGB, bg: RGB? = nil, bold: Bool = false) {
        guard row >= 0, row < rows else { return }
        for (k, ch) in s.enumerated() {
            let x = col + k
            guard x >= 0, x < cols else { continue }
            overlay[row * cols + x] = (bg.map(Term.bg) ?? "") + (bold ? Term.bold : "") + Term.fg(fg) + String(ch)
        }
    }

    mutating func backdrop(_ ch: Character, col: Int, row: Int) {
        guard row >= 0, row < rows, col >= 0, col < cols else { return }
        background[row * cols + col] = ch
    }

    /// Render the canvas into lines of ANSI text.
    func lines() -> [String] {
        (0..<rows).map { r in
            var s = ""
            var last: RGB?
            for c in 0..<cols {
                let i = r * cols + c
                if let o = overlay[i] {
                    s += Term.reset + o + Term.reset
                    last = nil
                } else if dots[i] != 0 {
                    let col = colors[i] ?? Term.text
                    if col != last { s += Term.fg(col); last = col }
                    s += String(UnicodeScalar(0x2800 + UInt32(dots[i]))!)
                } else if let b = background[i] {
                    if last != Term.dim { s += Term.fg(Term.dim); last = Term.dim }
                    s.append(b)
                } else {
                    s += " "
                }
            }
            return s + Term.reset
        }
    }

    // MARK: Drawing a world

    /// Draw the world mapped into this canvas. `k` converts world points to dots.
    mutating func draw(world: World, k: Double, ghosts: Bool, cursor: Vec2?) {
        let p = world.palette
        let st = Sketch.style(world.config.design)
        func d(_ v: Vec2) -> Vec2 { v * k }

        // Dim page text, so highlights have something real to land on.
        for w in world.words {
            let col = Int((w.rect.minX * k / 2).rounded()), row = Int((w.rect.minY * k / 4).rounded())
            for (j, ch) in w.text.enumerated() { backdrop(ch, col: col + j, row: row) }
        }

        for t in world.threads where t.alpha > 0.3 {
            line(d(t.origin), d(t.tip), RGB(hex: 0x55555F), 0)
            for f in t.ticks where f < t.extension_ { plot(Int(d(lerp(t.origin, t.end, f)).x), Int(d(lerp(t.origin, t.end, f)).y), p.tick, 1) }
        }

        let sketch = Sketch(world: world, ghosts: ghosts)
        if ghosts {
            for g in sketch.ghosts.dropFirst(2).prefix(1) { for s in g { draw(s, d, RGB(p.body.r * 0.45, p.body.g * 0.45, p.body.b * 0.45), 1, fill: false) } }
        }
        let order: [(Role, RGB, Int, Bool)] = [
            (.hip, p.bone, 2, false), (.accent, p.bone, 3, false), (.bodyFill, p.body, 3, false),
            (.silk, RGB(hex: 0x6A6A74), 1, false), (.bone, p.bone, 4, false), (.body, p.body, 5, false), (.mark, p.joint, 6, false),
            (.joint, p.joint, 7, true), (.foot, p.joint, 7, true), (.core, p.core, 8, true),
        ]
        // Tapered limbs are too fine for braille: draw each leg as a single clean line instead.
        for c in world.creatures {
            for leg in c.legs { for (a, b) in zip(leg.joints, leg.joints.dropFirst()) { line(d(a), d(b), p.bone, 4) } }
        }
        for (role, color, prio, fill) in order {
            for s in sketch.layers[role] ?? [] {
                if role == .mark, case let .circle(_, r) = s, r * k < 2.2 { continue }
                if role == .bone, st.boneDash != nil, case let .poly(pts, _) = s {
                    for (a, b) in zip(pts, pts.dropFirst()) { line(d(a), d(b), color, prio, dash: true) }
                } else {
                    draw(s, d, color, prio, fill: fill)
                }
            }
        }

        // Highlights: the real word, re-typeset in a tag style.
        for tag in world.tags where tag.alpha > 0.15 {
            let style = p.tagStyles[tag.style % p.tagStyles.count]
            let col = Int((tag.rect.minX * k / 2).rounded()), row = Int((tag.rect.minY * k / 4).rounded())
            text(tag.displayText, col: col, row: row, fg: style.text,
                 bg: style.fill ?? Term.ink, bold: true)
        }
        if let c = cursor {
            text("✛", col: Int(c.x * k / 2), row: Int(c.y * k / 4), fg: Term.text, bold: true)
        }
        for case let .text(t, at) in sketch.layers[.hud] ?? [] {
            text(t, col: Int(at.x * k / 2), row: Int(at.y * k / 4), fg: p.joint)
        }
    }

    private mutating func draw(_ s: Shape, _ d: (Vec2) -> Vec2, _ c: RGB, _ p: Int, fill: Bool) {
        switch s {
        case let .line(a, b): line(d(a), d(b), c, p)
        case let .poly(pts, closed):
            let q = pts.map(d)
            for (a, b) in zip(q, q.dropFirst()) { line(a, b, c, p) }
            if closed, let f = q.first, let l = q.last { line(l, f, c, p) }
        case let .circle(center, r): circle(d(center), r * (d(Vec2(1, 0)).x - d(.zero).x), c, p, fill: fill)
        case .text: break
        }
    }
}
