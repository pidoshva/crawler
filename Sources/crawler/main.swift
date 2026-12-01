import Foundation
import CrawlerKit

// crawler: control panel and commands for the desktop crawler.

let args = Array(CommandLine.arguments.dropFirst())

func out(_ s: String = "") { print(s) }
func ok(_ s: String) { out("  " + Term.paint("✓", Term.green, bold: true) + " " + s) }
func fail(_ s: String) -> Never {
    FileHandle.standardError.write(("  " + Term.paint("✗", Term.red, bold: true) + " " + s + "\n").data(using: .utf8)!)
    exit(1)
}
func kv(_ k: String, _ v: String) -> String { Term.paint(k, Term.gray) + " " + v }

func update(_ edit: (inout Config) throws -> Void) {
    var c = ConfigStore.load()
    do { try edit(&c) } catch { fail("\(error)") }
    do { try Control.save(c) } catch { fail("could not save config: \(error)") }
}

func setAndReport(_ key: String, _ value: String) {
    update { try $0.set(key, value) }
    let s = Config.setting(key)!
    ok("\(s.label) " + Term.paint("→", Term.dim) + " " + Term.paint(ConfigStore.load().value(s.key), Term.orange, bold: true))
}

/// A still frame of the crawler, drawn in braille. Used by help, status and the installer.
func spiderArt(cols: Int = 34, rows: Int = 9, seconds: Double = 2.2, design: Design? = nil) -> [String] {
    var c = ConfigStore.load()
    if let design { c.design = design }
    c.count = 1
    c.highlights = false
    c.threads = false
    let k = Double(rows * 4) / (215 * c.size)
    let box = Box(x: 0, y: 0, width: Double(cols * 2) / k, height: Double(rows * 4) / k)
    let w = World(config: c, screens: [box], seed: 9)
    var t = 0.0
    while t < seconds {
        _ = w.update(dt: 1 / 60, cursor: box.center + Vec2(cos(t) * box.width * 0.4, -box.height * 0.1))
        t += 1 / 60
    }
    var canvas = Canvas(cols: cols, rows: rows)
    canvas.draw(world: w, k: k, ghosts: false, cursor: nil)
    return canvas.lines()
}

func statusCard() {
    let c = ConfigStore.load()
    let art = spiderArt(cols: 26, rows: 7)
    var right: [String] = []
    right.append(Logo.render(indent: 0)[0])
    right.append(Logo.render(indent: 0)[1])
    right.append(Logo.render(indent: 0)[2])
    right.append("")
    if let pid = Control.running {
        right.append(Term.tag("● running", .greenFill) + "  " + kv("pid", "\(pid)"))
    } else {
        right.append(Term.tag("○ stopped", .orangeLine) + "  " + Term.paint("crawler start", Term.green))
    }
    right.append(kv("design", Term.paint(c.design.rawValue, Term.orange)) + "  " + kv("mode", Term.paint(c.mode.rawValue, Term.orange))
                 + "  " + kv("legs", "\(c.design == .hexapod ? 6 : c.legs)") + "  " + kv("×", "\(c.count)"))
    right.append(kv("sound", c.sound ? Term.paint("\(c.soundTheme.rawValue) \(Int(c.volume * 100))%", Term.green) : Term.paint("off", Term.gray))
                 + "  " + kv("login", Control.autostart ? Term.paint("on", Term.green) : Term.paint("off", Term.gray)))
    let st = Control.state()
    switch (c.highlights, st?.screenAccess) {
    case (false, _): right.append(kv("highlights", Term.paint("off", Term.gray)))
    case (true, .some(true)): right.append(kv("highlights", Term.paint("reading screen text ✓", Term.green)
                                              + Term.paint("  \(st?.words ?? 0) words nearby", Term.gray)))
    case (true, .some(false)): right.append(kv("highlights", Term.paint("needs Screen Recording → crawler permissions", Term.red)))
    case (true, .none): right.append(kv("highlights", Term.paint("on (start to check permission)", Term.gray)))
    }
    out()
    for i in 0..<max(art.count, right.count) {
        let l = i < art.count ? art[i] : String(repeating: " ", count: 26)
        out("  " + l + "   " + (i < right.count ? right[i] : ""))
    }
    out()
}

func help() {
    let art = spiderArt(cols: 30, rows: 7)
    let logo = Logo.render(indent: 0)
    out()
    for i in 0..<art.count {
        var r = ""
        if i < 3 { r = logo[i] }
        if i == 4 { r = Term.paint("a procedural spider for your desktop", Term.gray) }
        if i == 5 { r = Term.paint("v\(crawlerVersion)", Term.dim) }
        out("  " + art[i] + "  " + r)
    }
    func section(_ t: String) { out(); out("  " + Term.tag(t, .greenFill)) }
    func cmd(_ c: String, _ d: String) { out("    " + Term.pad(Term.paint(c, Term.orange), 37) + Term.paint(d, Term.gray)) }
    section("run")
    cmd("crawler", "open the live control panel")
    cmd("crawler start | stop | restart", "launch or quit the overlay")
    cmd("crawler status", "what's running and how it's set")
    section("shape & motion")
    cmd("crawler design <name>", Design.allCases.map(\.rawValue).joined(separator: " · "))
    cmd("crawler mode <name>", Mode.allCases.map(\.rawValue).joined(separator: " · "))
    cmd("crawler summon | scatter | burst", "come here · teleport · fireworks")
    cmd("crawler show | hide", "toggle visibility")
    section("sound")
    cmd("crawler sound on | off | test", "footsteps and effects")
    cmd("crawler theme <name>", SoundTheme.allCases.map(\.rawValue).joined(separator: " · "))
    cmd("crawler volume <0-1>", "master volume")
    section("settings")
    cmd("crawler set <key> <value>", "any setting, see `crawler get`")
    cmd("crawler get [key]", "print settings")
    cmd("crawler reset", "back to defaults")
    cmd("crawler designs", "preview all five designs")
    section("system")
    cmd("crawler doctor", "check the install, permission and scanning")
    cmd("crawler update", "install the latest release")
    cmd("crawler permissions", "allow reading screen text (highlights)")
    cmd("crawler autostart on | off", "start at login")
    cmd("crawler uninstall", "remove everything")
    out()
}

func printSettings(_ only: String?) {
    let c = ConfigStore.load()
    var group = ""
    out()
    for s in Config.settings {
        if let only, Config.setting(only)?.key != s.key { continue }
        if only == nil, s.group != group {
            group = s.group
            out("  " + Term.paint(group.uppercased(), Term.purple, bold: true))
        }
        let v = c.value(s.key)
        let shown = v == "on" ? Term.paint(v, Term.green) : v == "off" ? Term.paint(v, Term.gray) : Term.paint(v, Term.orange, bold: true)
        out("    " + Term.pad(Term.paint(s.key, Term.text), 14) + Term.pad(shown, 12) + Term.paint(s.help, Term.dim))
    }
    if only == nil { out(); out("  " + Term.paint(Paths.config.path, Term.dim)) }
    out()
}

func designsGallery() {
    out()
    for d in Design.allCases {
        let art = spiderArt(cols: 30, rows: 8, seconds: 2.5, design: d)
        out("  " + Term.tag(d.rawValue, .greenFill) + "  " + Term.paint(d.blurb, Term.gray))
        for l in art { out("    " + l) }
    }
    out("  " + Term.paint("crawler design <name>", Term.orange) + Term.paint(" to switch", Term.gray))
    out()
}

func uninstall() {
    Control.stop()
    try? Control.setAutostart(false)
    let fm = FileManager.default
    let home = fm.homeDirectoryForCurrentUser
    let targets = [home.appendingPathComponent("Applications/Crawler.app"),
                   home.appendingPathComponent(".local/bin/crawler"),
                   Paths.home]
    for t in targets where fm.fileExists(atPath: t.path) || (try? fm.destinationOfSymbolicLink(atPath: t.path)) != nil {
        try? fm.removeItem(at: t)
        ok("removed " + Term.paint(t.path.replacingOccurrences(of: home.path, with: "~"), Term.gray))
    }
    out("  " + Term.paint("bye. it crawled away.", Term.purple))
}

func doctor() {
    var problems = 0
    func check(_ okay: Bool, _ label: String, _ detail: String, fix: String? = nil) {
        let mark = okay ? Term.paint("✓", Term.green, bold: true) : Term.paint("✗", Term.red, bold: true)
        out("  " + mark + " " + Term.pad(Term.paint(label, Term.text), 22) + Term.paint(detail, okay ? Term.gray : Term.orange))
        if !okay, let fix { out("    " + Term.paint("→ ", Term.dim) + Term.paint(fix, Term.green)) }
        if !okay { problems += 1 }
    }
    out()
    out("  " + Term.tag("crawler doctor", .greenFill))
    out()
    let v = ProcessInfo.processInfo.operatingSystemVersion
    check(v.majorVersion >= 14, "macOS", "\(v.majorVersion).\(v.minorVersion)", fix: "needs macOS 14 or newer")
    let app = Control.appBundle()
    check(app != nil, "Crawler.app", app?.path.replacingOccurrences(of: NSHomeDirectory(), with: "~") ?? "not found",
          fix: "curl -fsSL \(Control.installURL) | bash")
    if let app {
        let req = Control.capture("/usr/bin/codesign", ["-dr", "-", app.path])
        let stable = req.contains("certificate leaf")
        check(stable, "signature", stable ? "stable, permissions survive updates" : "ad-hoc, permissions reset on update",
              fix: "reinstall with ./install.sh to sign it locally")
    }
    let onPath = (ProcessInfo.processInfo.environment["PATH"] ?? "").split(separator: ":")
        .contains { FileManager.default.isExecutableFile(atPath: "\($0)/crawler") }
    check(onPath, "cli on PATH", onPath ? "yes" : "no", fix: "echo 'export PATH=\"$HOME/.local/bin:$PATH\"' >> ~/.zshrc")
    let pid = Control.running
    check(pid != nil, "overlay", pid.map { "running · pid \($0)" } ?? "stopped", fix: "crawler start")
    let c = ConfigStore.load()
    if pid != nil, c.highlights {
        let st = Control.state()
        let granted = st?.screenAccess == true
        check(granted, "screen recording", granted ? "allowed" : (st?.error ?? "not allowed"), fix: "crawler permissions")
        if granted {
            check((st?.scans ?? 0) > 0, "reading text", "\(st?.scans ?? 0) scans · \(st?.words ?? 0) words nearby",
                  fix: "move the spider over some text")
        }
    }
    check(true, "start at login", Control.autostart ? "on" : "off")
    out()
    out(problems == 0 ? "  " + Term.paint("all good. happy crawling.", Term.purple) : "  " + Term.paint("\(problems) thing(s) to fix above", Term.orange))
    out()
}

// MARK: - Dispatch

let cmd = args.first ?? ""
let rest = Array(args.dropFirst())

switch cmd {
case "":
    if Term.isTTY && isatty(STDIN_FILENO) == 1 { exit(Panel().run()) }
    help()
case "help", "-h", "--help":
    help()
case "version", "-v", "--version":
    out("crawler \(crawlerVersion)")
case "panel", "ui":
    exit(Panel().run())
case "start":
    switch Control.start() {
    case .success(let pid): ok("crawling " + Term.paint("pid \(pid)", Term.gray))
    case .failure(let e): fail(e.description)
    }
case "stop":
    if Control.running == nil { out("  " + Term.paint("not running", Term.gray)) }
    else if Control.stop() { ok("stopped") } else { fail("could not stop it") }
case "restart":
    Control.stop()
    switch Control.start() {
    case .success(let pid): ok("restarted " + Term.paint("pid \(pid)", Term.gray))
    case .failure(let e): fail(e.description)
    }
case "status":
    statusCard()
case "mode", "design", "theme", "volume", "speed", "size", "legs", "count", "palette", "opacity":
    guard let v = rest.first else { printSettings(cmd); exit(0) }
    setAndReport(cmd, v)
case "sound":
    switch rest.first {
    case "test": Control.send(.chime); ok("♪")
    case let v?: setAndReport("sound", v)
    default: printSettings("sound")
    }
case "show": setAndReport("visible", "on")
case "hide": setAndReport("visible", "off")
case "summon", "scatter", "burst":
    guard Control.running != nil else { fail("not running. `crawler start` first") }
    Control.send(IPC.Command(rawValue: cmd)!)
    ok(cmd)
case "set":
    guard rest.count >= 2 else { fail("usage: crawler set <key> <value>") }
    setAndReport(rest[0], rest[1])
case "get", "config":
    printSettings(rest.first)
case "reset":
    update { $0 = Config() }
    ok("back to defaults")
case "designs":
    designsGallery()
case "permissions", "permission":
    Permissions.open()
    out("  " + Term.paint("System Settings → Privacy & Security → Screen Recording", Term.text))
    out("  " + Term.paint("Turn on ", Term.gray) + Term.paint("Crawler", Term.orange, bold: true)
        + Term.paint(", then run ", Term.gray) + Term.paint("crawler restart", Term.green))
    out("  " + Term.paint("Used only to find words under the spider. OCR runs on-device; nothing is saved or sent.", Term.dim))
    Control.send(.recheck)
case "autostart":
    let on: Bool
    switch rest.first?.lowercased() {
    case "on", "true", "yes": on = true
    case "off", "false", "no": on = false
    default: out("  autostart " + (Control.autostart ? Term.paint("on", Term.green) : Term.paint("off", Term.gray))); exit(0)
    }
    do { try Control.setAutostart(on); ok(on ? "starts at login" : "won't start at login") } catch { fail("\(error)") }
case "uninstall":
    uninstall()
case "doctor":
    doctor()
case "update":
    out("  " + Term.paint("fetching the latest crawler…", Term.gray))
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/bin/bash")
    p.arguments = ["-c", "curl -fsSL \(Control.installURL) | bash -s -- --yes"]
    try? p.run()
    p.waitUntilExit()
    exit(p.terminationStatus)
case "art":   // used by the installer
    let design = rest.first.flatMap(Design.init(rawValue:))
    for l in spiderArt(cols: 34, rows: 9, seconds: 2.4, design: design) { out("  " + l) }
default:
    fail("unknown command '\(cmd)'. Try " + Term.paint("crawler help", Term.green))
}
