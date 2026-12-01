import AppKit
import QuartzCore
import CrawlerKit

extension RGB {
    func cg(_ alpha: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: alpha) }
}

extension Vec2 {
    var cg: CGPoint { CGPoint(x: x, y: y) }
}

private func path(_ shapes: [Shape]) -> CGPath {
    let p = CGMutablePath()
    for s in shapes {
        switch s {
        case let .line(a, b):
            p.move(to: a.cg); p.addLine(to: b.cg)
        case let .poly(pts, closed):
            guard let first = pts.first else { continue }
            p.move(to: first.cg)
            for q in pts.dropFirst() { p.addLine(to: q.cg) }
            if closed { p.closeSubpath() }
        case let .circle(c, r):
            p.addEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
        case .text:
            break
        }
    }
    return p
}

/// One frame, converted to Core Graphics once and shared by every screen.
struct Frame {
    struct Highlight { var text: String; var rect: Box; var anchor: Vec2; var style: TagStyle; var alpha: Double }

    var roles: [Role: CGPath] = [:]
    var texts: [(String, Vec2)] = []
    var ghosts: [CGPath] = []
    var threads: [(line: CGPath, ticks: CGPath, alpha: Double)] = []
    var highlights: [Highlight] = []
    struct Bite { var cover: Box; var color: RGB; var alpha: Double; var crumbs: [(Vec2, Double)]; var ink: RGB }
    var bites: [Bite] = []
    var scale = 1.0
    var design = Design.wire

    init(world: World, showGhosts: Bool) {
        let s = world.scale
        scale = s
        design = world.config.design
        let sketch = Sketch(world: world, ghosts: showGhosts)
        for role in Role.allCases {
            let shapes = sketch.layers[role] ?? []
            roles[role] = path(shapes)
            if role == .hud {
                for case let .text(t, p) in shapes { texts.append((t, p)) }
            }
        }
        ghosts = sketch.ghosts.map(path)

        for t in world.threads {
            let line = CGMutablePath()
            line.move(to: t.origin.cg)
            line.addLine(to: t.tip.cg)
            let ticks = CGMutablePath()
            let dir = (t.end - t.origin).normalized
            for f in t.ticks where f < t.extension_ {
                let p = lerp(t.origin, t.end, f)
                ticks.move(to: p.cg)
                ticks.addLine(to: (p + dir * (11 * s)).cg)
            }
            threads.append((line, ticks, t.alpha))
        }

        for e in world.textEffects {
            let r = e.word.rect
            let bg = e.word.background ?? RGB(0.08, 0.08, 0.1)
            switch e.kind {
            case .eat:
                // Cover what has been eaten, left to right, in the page's own color.
                let w = (r.width + 4) * e.progress
                bites.append(Bite(cover: Box(x: r.minX - 2, y: r.minY - 2, width: w, height: r.height + 4), color: bg,
                                  alpha: e.hold, crumbs: e.crumbs(scale: s), ink: e.word.ink ?? RGB(0.6, 0.6, 0.6)))
            case .wrap:
                bites.append(Bite(cover: Box(x: r.minX - 2, y: r.minY - 2, width: r.width + 4, height: r.height + 4), color: bg,
                                  alpha: 0.55 * e.progress * e.hold, crumbs: [], ink: bg))
            }
        }

        let palette = world.palette
        for tag in world.tags {
            let anchor = world.creatures.first { $0.id == tag.owner }?.position ?? tag.position
            highlights.append(Highlight(text: tag.displayText, rect: tag.rect, anchor: anchor,
                                        style: palette.tagStyles[tag.style % palette.tagStyles.count], alpha: tag.alpha))
        }
    }
}

/// The layer tree for one screen. Coordinates are global (y down from the top of the main display);
/// the container's transform shifts them into this screen.
final class SceneLayers {
    let container = CALayer()
    private let threadPool: [(CAShapeLayer, CAShapeLayer)]
    private let ghostLayers: [CAShapeLayer]
    private var roleLayers: [Role: CAShapeLayer] = [:]
    private let tagLineLayer = CAShapeLayer()
    private var bitePool: [CAShapeLayer] = []
    private let crumbLayer = CAShapeLayer()
    private var highlightPool: [(box: CALayer, text: CATextLayer, key: String)] = []
    private var textPool: [CATextLayer] = []
    private let contentsScale: CGFloat
    private var appliedKey = ""
    private var palette = Palette.classic

    private static let noAnim: [String: CAAction] = [
        "path": NSNull(), "opacity": NSNull(), "hidden": NSNull(), "position": NSNull(), "bounds": NSNull(),
        "string": NSNull(), "contents": NSNull(), "frame": NSNull(), "backgroundColor": NSNull(),
        "borderColor": NSNull(), "foregroundColor": NSNull(), "fillColor": NSNull(), "strokeColor": NSNull(),
        "lineWidth": NSNull(), "lineDashPattern": NSNull(), "fontSize": NSNull(),
    ]

    init(bounds: CGRect, origin: CGPoint, contentsScale: CGFloat) {
        self.contentsScale = contentsScale
        container.frame = bounds
        container.isGeometryFlipped = true
        container.sublayerTransform = CATransform3DMakeTranslation(-origin.x, -origin.y, 0)

        threadPool = (0..<8).map { _ in (CAShapeLayer(), CAShapeLayer()) }
        ghostLayers = (0..<Sketch.ghostCount).map { _ in CAShapeLayer() }

        var all: [CAShapeLayer] = []
        for (line, ticks) in threadPool {
            line.fillColor = nil
            ticks.fillColor = nil
            ticks.lineCap = .round
            all += [line, ticks]
        }
        tagLineLayer.fillColor = nil
        all.append(tagLineLayer)
        all.append(crumbLayer)
        for g in ghostLayers { g.fillColor = nil; all.append(g) }
        for role in Role.allCases where role != .hud {
            let l = CAShapeLayer()
            l.lineCap = .round
            l.lineJoin = .round
            roleLayers[role] = l
            all.append(l)
        }
        for l in all {
            l.contentsScale = contentsScale
            l.actions = SceneLayers.noAnim
            container.addSublayer(l)
        }
    }

    private func applyStyle(_ p: Palette, scale s: Double, design: Design) {
        palette = p
        let st = Sketch.style(design)
        func stroke(_ r: Role, _ c: CGColor, _ w: Double) {
            roleLayers[r]?.strokeColor = c; roleLayers[r]?.fillColor = nil; roleLayers[r]?.lineWidth = w
        }
        func fill(_ r: Role, _ c: CGColor) {
            roleLayers[r]?.fillColor = c; roleLayers[r]?.strokeColor = nil
        }
        stroke(.hip, p.bone.cg(0.55), 1)
        stroke(.bone, p.bone.cg(0.95), st.boneWidth * s)
        roleLayers[.bone]?.lineDashPattern = st.boneDash.map { $0.map { NSNumber(value: $0 * s) } }
        fill(.limb, p.bone.cg(0.95))
        stroke(.accent, RGB(min(1, p.bone.r + 0.25), min(1, p.bone.g + 0.25), min(1, p.bone.b + 0.25)).cg(0.7), 0.9)
        fill(.bodyFill, p.body.cg(0.42))
        stroke(.body, p.body.cg(0.95), st.bodyWidth * s)
        stroke(.mark, p.joint.cg(0.9), 1.2)
        fill(.joint, p.joint.cg())
        fill(.foot, p.joint.cg())
        fill(.core, p.core.cg())
        if let core = roleLayers[.core] {
            core.shadowColor = p.core.cg()
            core.shadowRadius = 6 * s
            core.shadowOpacity = 0.9
            core.shadowOffset = .zero
        }
        roleLayers[.silk]?.strokeColor = p.thread.cg(0.75)
        roleLayers[.silk]?.fillColor = nil
        roleLayers[.silk]?.lineWidth = 0.8
        tagLineLayer.strokeColor = p.line.cg(0.75)
        tagLineLayer.lineWidth = 1
        for g in ghostLayers { g.strokeColor = p.body.cg(); g.lineWidth = 1 }
        for (line, ticks) in threadPool {
            line.strokeColor = p.thread.cg(0.7); line.lineWidth = 1
            ticks.strokeColor = p.tick.cg(); ticks.lineWidth = 2
        }
        for t in textPool { t.removeFromSuperlayer() }
        textPool.removeAll()
        for h in highlightPool { h.box.removeFromSuperlayer() }
        highlightPool.removeAll()
    }

    func render(_ f: Frame, palette p: Palette, paletteName: PaletteName) {
        let key = "\(paletteName)-\(f.scale)-\(f.design)"
        if key != appliedKey {
            applyStyle(p, scale: f.scale, design: f.design)
            appliedKey = key
        }
        for (role, layer) in roleLayers { layer.path = f.roles[role] }

        for (i, g) in ghostLayers.enumerated() {
            g.path = i < f.ghosts.count ? f.ghosts[i] : nil
            g.opacity = Float(0.3 * (1 - Double(i) / Double(Sketch.ghostCount)))
        }

        for (i, pair) in threadPool.enumerated() {
            let on = i < f.threads.count
            pair.0.isHidden = !on; pair.1.isHidden = !on
            guard on else { continue }
            let t = f.threads[i]
            pair.0.path = t.line; pair.1.path = t.ticks
            pair.0.opacity = Float(t.alpha); pair.1.opacity = Float(t.alpha)
        }

        renderTexts(f)
        renderHighlights(f)
        renderBites(f)
    }

    private func renderTexts(_ f: Frame) {
        while textPool.count < f.texts.count {
            let t = CATextLayer()
            t.contentsScale = contentsScale
            t.actions = SceneLayers.noAnim
            t.font = NSFont.monospacedSystemFont(ofSize: 10, weight: .medium)
            t.fontSize = 10 * f.scale
            t.foregroundColor = palette.joint.cg(0.9)
            t.anchorPoint = .zero
            t.bounds = CGRect(x: 0, y: 0, width: 300 * f.scale, height: 14 * f.scale)
            container.addSublayer(t)
            textPool.append(t)
        }
        for (i, t) in textPool.enumerated() {
            guard i < f.texts.count else { t.isHidden = true; continue }
            t.isHidden = false
            if (t.string as? String) != f.texts[i].0 { t.string = f.texts[i].0 }
            t.position = f.texts[i].1.cg
        }
    }

    /// Bitten or wrapped words: a patch in the page's background color over the real text.
    private func renderBites(_ f: Frame) {
        while bitePool.count < f.bites.count {
            let l = CAShapeLayer()
            l.contentsScale = contentsScale
            l.actions = SceneLayers.noAnim
            l.strokeColor = nil
            container.insertSublayer(l, at: 0)
            bitePool.append(l)
        }
        let crumbs = CGMutablePath()
        for (i, l) in bitePool.enumerated() {
            guard i < f.bites.count else { l.isHidden = true; continue }
            let b = f.bites[i]
            l.isHidden = false
            l.path = CGPath(rect: CGRect(x: b.cover.minX, y: b.cover.minY, width: b.cover.width, height: b.cover.height), transform: nil)
            l.fillColor = b.color.cg()
            l.opacity = Float(b.alpha)
            for (p, r) in b.crumbs {
                crumbs.addRect(CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
            }
            crumbLayer.fillColor = b.ink.cg()
        }
        crumbLayer.path = crumbs
    }

    /// Highlights sit exactly over the real word, re-typeset in the tag's colors.
    private func renderHighlights(_ f: Frame) {
        let lines = CGMutablePath()
        while highlightPool.count < f.highlights.count {
            let box = CALayer(), text = CATextLayer()
            for l in [box, text] as [CALayer] { l.contentsScale = contentsScale; l.actions = SceneLayers.noAnim }
            box.borderWidth = 1.3
            text.alignmentMode = .center
            box.addSublayer(text)
            container.addSublayer(box)
            highlightPool.append((box, text, ""))
        }
        for i in highlightPool.indices {
            let h = highlightPool[i]
            guard i < f.highlights.count else { h.box.isHidden = true; continue }
            let hl = f.highlights[i]
            let pad = 2.5
            let r = CGRect(x: hl.rect.minX - pad, y: hl.rect.minY - pad, width: hl.rect.width + 2 * pad, height: hl.rect.height + 2 * pad)
            let key = "\(hl.text)|\(Int(r.width))x\(Int(r.height))"
            if key != h.key {
                let size = max(8, hl.rect.height * 0.82)
                let font = NSFont(name: "Helvetica Neue", size: size) ?? .systemFont(ofSize: size)
                h.box.backgroundColor = hl.style.fill?.cg(0.94)
                h.box.borderColor = hl.style.border.cg()
                h.text.font = font
                h.text.fontSize = size
                h.text.foregroundColor = hl.style.text.cg()
                h.text.string = hl.text
                let textH = (hl.text as NSString).size(withAttributes: [.font: font]).height
                h.text.frame = CGRect(x: 0, y: (r.height - textH) / 2, width: r.width, height: textH)
                highlightPool[i].key = key
            }
            h.box.bounds = CGRect(origin: .zero, size: r.size)
            h.box.position = CGPoint(x: r.midX, y: r.midY)
            h.box.opacity = Float(hl.alpha)
            h.box.isHidden = false
            lines.move(to: hl.anchor.cg)
            lines.addLine(to: CGPoint(x: r.minX, y: r.midY))
        }
        tagLineLayer.path = lines
    }
}

final class OverlayWindow: NSWindow {
    let scene: SceneLayers

    init(screen: NSScreen, globalOrigin: CGPoint) {
        let frame = screen.frame
        scene = SceneLayers(bounds: CGRect(origin: .zero, size: frame.size), origin: globalOrigin,
                            contentsScale: screen.backingScaleFactor)
        super.init(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        canHide = false   // an app-level hide (e.g. `open -j`, Cmd-H) must not make the crawler vanish
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.overlayWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        let view = NSView(frame: CGRect(origin: .zero, size: frame.size))
        view.wantsLayer = true
        view.layer?.addSublayer(scene.container)
        contentView = view
        setFrame(frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
