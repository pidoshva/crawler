import Foundation
import CrawlerKit

/// `crawler` with no arguments: a live control panel. Settings on the left, the actual
/// simulation running in braille on the right. Every change saves and applies instantly.
final class Panel {
    private var config = ConfigStore.load()
    private var selected = 0
    private var world: World?
    private var worldKey = ""
    private var k = 0.2
    private var pid: Int32? = Control.running
    private var stateCache = Control.state()
    private var flash: (String, Date)?
    private var frame = 0
    private var t = 0.0
    private let settings = Config.settings
    private let leftWidth = 40

    func run() -> Int32 {
        Term.enterRaw()
        defer { Term.leaveRaw() }
        var last = Date()
        while true {
            if let key = Term.readKey(timeout: 33) {
                if !handle(key) { return 0 }
            }
            let now = Date()
            let dt = min(0.05, now.timeIntervalSince(last))
            last = now
            t += dt
            frame += 1
            if frame % 20 == 0 { pid = Control.running; stateCache = Control.state() }
            draw(dt: dt)
        }
    }

    // MARK: Input

    private func handle(_ key: Term.Key) -> Bool {
        let key0 = settings[selected].key
        switch key {
        case .up, .char("k"): selected = (selected + settings.count - 1) % settings.count
        case .down, .char("j"), .char("\t"): selected = (selected + 1) % settings.count
        case .left, .char("h"): change { $0.nudge(key0, -1) }
        case .right, .char("l"), .enter, .space: change { $0.nudge(key0, 1) }
        case .char("s"):
            if pid != nil {
                say(Control.stop() ? "stopped" : "could not stop", ok: false)
            } else {
                say("starting…", ok: true)
                draw(dt: 0)
                switch Control.start() {
                case .success(let p): say("running · pid \(p)", ok: true)
                case .failure(let e): say(e.description, ok: false)
                }
            }
            pid = Control.running
        case .char("d"): change { $0.nudge("design", 1) }; say("design · \(config.design.rawValue)", ok: true)
        case .char("f"): change { $0.nudge("mode", 1) }; say("mode · \(config.mode.rawValue)", ok: true)
        case .char("m"): Control.send(.summon); say("summoned to cursor", ok: true)
        case .char("b"): Control.send(.burst); say("burst", ok: true)
        case .char("x"): Control.send(.scatter); say("scattered", ok: true)
        case .char("t"): Control.send(.chime); say("♪ sound test", ok: true)
        case .char("a"):
            let on = !Control.autostart
            do { try Control.setAutostart(on); say(on ? "starts at login" : "won't start at login", ok: true) } catch { say("\(error)", ok: false) }
        case .char("p"):
            Permissions.open()
            Control.send(.recheck)
            say("opened Screen Recording settings", ok: true)
        case .char("R"): change { $0 = Config() }; say("reset to defaults", ok: true)
        case .char("q"), .esc: return false
        default: break
        }
        return true
    }

    private func change(_ edit: (inout Config) -> Void) {
        var c = config
        edit(&c)
        c.sanitize()
        guard c != config else { return }
        config = c
        try? Control.save(c)
    }

    private func say(_ s: String, ok: Bool) { flash = ((ok ? "" : "✗ ") + s, Date()) }

    // MARK: Drawing

    private func draw(dt: Double) {
        let (cols, rows) = Term.size()
        var out = "\u{1B}[H"
        guard cols >= 84, rows >= 24 else {
            let msg = "make the terminal at least 84×24 (now \(cols)×\(rows))"
            out += "\u{1B}[2J\u{1B}[\(rows / 2);\(max(1, (cols - msg.count) / 2))H" + Term.paint(msg, Term.orange)
            Term.write(out)
            return
        }

        var lines: [String] = []
        // Header: wordmark + live status tags.
        let logo = Logo.render(indent: 2)
        let status = statusTags()
        lines.append("")
        for (i, l) in logo.enumerated() {
            var line = Term.pad(l, 28)
            if i == 0 { line += Term.paint("v\(crawlerVersion)", Term.gray) + "   " + status.0 }
            if i == 1 { line += Term.paint("desktop crawler", Term.gray) + "   " + status.1 }
            if i == 2 { line += Term.paint("────────────────", Term.dim) }
            lines.append(line)
        }
        lines.append("")

        let bodyRows = rows - lines.count - 4
        let pw = cols - leftWidth - 5
        let left = settingsColumn(height: bodyRows)
        let right = preview(cols: pw, rows: bodyRows - 2, dt: dt)
        let border = Term.fg(Term.dim)
        for r in 0..<bodyRows {
            let l = r < left.count ? left[r] : ""
            var rr: String
            if r == 0 {
                rr = border + "╭" + String(repeating: "─", count: 2) + Term.reset + Term.paint(" preview · \(config.design.rawValue) · \(previewModeLabel) ", Term.gray)
                rr = Term.pad(rr, pw + 1) + border
                rr = String(rr.dropLast(0))
                let used = Term.width(rr)
                rr += String(repeating: "─", count: max(0, pw + 1 - used)) + "╮" + Term.reset
            } else if r == bodyRows - 1 {
                rr = border + "╰" + String(repeating: "─", count: pw) + "╯" + Term.reset
            } else {
                let inner = r - 1 < right.count ? right[r - 1] : String(repeating: " ", count: pw)
                rr = border + "│" + Term.reset + inner + border + "│" + Term.reset
            }
            lines.append("  " + Term.pad(l, leftWidth) + " " + rr)
        }

        // Footer: help for the selected setting, then keys.
        let s = settings[selected]
        var help = Term.paint("  \(s.label): ", Term.orange) + Term.paint(s.help, Term.gray)
        if s.key == "highlights", stateCache?.screenAccess == false {
            help += Term.paint("  · needs Screen Recording, press p", Term.red)
        }
        if let (msg, at) = flash, Date().timeIntervalSince(at) < 2.5 {
            help = "  " + Term.tag(msg, msg.hasPrefix("✗") ? .orangeLine : .greenFill)
        }
        lines.append("")
        lines.append(help)
        lines.append("")
        lines.append("  " + keys())

        out += lines.prefix(rows).map { $0 + "\u{1B}[0m\u{1B}[K" }.joined(separator: "\r\n")
        out += "\u{1B}[J"
        Term.write(out)
    }

    private var previewModeLabel: String {
        switch config.mode {
        case .follow: return "chasing ✛"
        case .shy: return "fleeing ✛"
        case .wander: return "wandering"
        case .stay: return "staying"
        }
    }

    private func statusTags() -> (String, String) {
        let run = pid.map { Term.tag("● running · pid \($0)", .greenFill) } ?? Term.tag("○ stopped", .orangeLine)
        let access: String
        let st = stateCache
        switch (config.highlights, st?.screenAccess) {
        case (false, _): access = Term.tag("highlights off", .purpleLine)
        case (true, .some(true)): access = Term.tag("reading · \(st?.words ?? 0) words", .purpleLine)
        case (true, .some(false)): access = Term.tag("screen text ✗ · press p", .orangeLine)
        case (true, .none): access = Term.tag("screen text ·", .purpleLine)
        }
        let auto = Control.autostart ? Term.tag("login ✓", .greenLine) : Term.tag("login ✗", .greenLine)
        return (run, access + " " + auto)
    }

    private func settingsColumn(height: Int) -> [String] {
        var out: [String] = []
        var group = ""
        for (i, s) in settings.enumerated() {
            if s.group != group {
                if !group.isEmpty { out.append("") }
                group = s.group
                out.append(Term.paint("  " + group.uppercased(), Term.purple, bold: true) + Term.paint(" ─" + String(repeating: "─", count: 30 - group.count), Term.dim))
            }
            let isSel = i == selected
            let label = isSel ? Term.tag(s.label, .greenFill) : Term.paint(" " + s.label + " ", Term.text)
            let marker = isSel ? Term.paint("▸", Term.green, bold: true) : " "
            out.append(" " + marker + " " + Term.pad(label, 14) + valueView(s, selected: isSel))
        }
        return Array(out.prefix(height))
    }

    private func valueView(_ s: Setting, selected sel: Bool) -> String {
        let v = config.value(s.key)
        switch s.kind {
        case .toggle:
            return v == "on" ? Term.tag("on", .greenLine) : Term.paint(" off ", Term.gray)
        case .choice:
            let arrows = sel ? Term.fg(Term.green) : Term.fg(Term.dim)
            return arrows + "‹ " + Term.reset + Term.paint(v, Term.orange, bold: true) + arrows + " ›" + Term.reset
        case let .number(lo, hi, _, _):
            let n = 12
            let f = (config.numeric(s.key) - lo) / (hi - lo)
            let filled = Int((f * Double(n)).rounded())
            return Term.fg(Term.orange) + String(repeating: "━", count: filled) + Term.fg(Term.dim)
                + String(repeating: "─", count: n - filled) + " " + Term.paint(v, Term.green) + Term.reset
        }
    }

    private func keys() -> String {
        let pairs = [("↑↓", "select"), ("←→", "change"), ("d", "design"), ("f", "mode"), ("s", pid == nil ? "start" : "stop"),
                     ("m", "summon"), ("b", "burst"), ("t", "sound"), ("a", "login"), ("p", "permission"), ("q", "quit")]
        return pairs.map { Term.paint($0.0, Term.green, bold: true) + Term.paint(" " + $0.1, Term.gray) }.joined(separator: Term.paint(" · ", Term.dim))
    }

    // MARK: Preview

    private func preview(cols: Int, rows: Int, dt: Double) -> [String] {
        let key = "\(cols)x\(rows)"
        if world == nil || key != worldKey {
            var c = config
            c.count = min(c.count, 3)
            let dotH = Double(rows * 4)
            k = max(0.07, min(0.5, dotH / (230 * c.size)))
            let box = Box(x: 0, y: 0, width: Double(cols * 2) / k, height: dotH / k)
            let w = World(config: c, screens: [box], seed: 42)
            w.words = SampleText.gridWords(columns: cols - 2, rows: rows / 2,
                                           cell: (2 / k, 4 / k), origin: Vec2(2 / k, 0), rowStride: 2)
            world = w
            worldKey = key
        }
        guard let world else { return [] }
        var c = config
        c.count = min(c.count, 3)
        if c.size != world.config.size { worldKey = "" }   // re-fit the zoom next frame
        world.apply(c)

        let box = world.screens[0]
        let cursor = box.center + Vec2(cos(t * 0.7) * box.width * 0.32, sin(t * 1.1) * box.height * 0.3)
        let useCursor = config.mode == .follow || config.mode == .shy
        _ = world.update(dt: dt, cursor: useCursor ? cursor : nil)

        var canvas = Canvas(cols: cols, rows: rows)
        if config.visible {
            canvas.draw(world: world, k: k, ghosts: config.ghosts, cursor: useCursor ? cursor : nil)
        } else {
            canvas.text("hidden · set visible on", col: 2, row: rows / 2, fg: Term.gray)
        }
        return canvas.lines()
    }
}

enum Permissions {
    static func open() {
        Control.run("/usr/bin/open", ["x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"])
    }
}
