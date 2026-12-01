import AppKit
import QuartzCore
import CrawlerKit

/// crawlerd: the desktop overlay. One transparent, click-through window per display,
/// a shared simulation, and a synth. Controlled by the `crawler` CLI through the
/// config file plus distributed notifications.
final class AppController: NSObject, NSApplicationDelegate {
    private(set) var config = ConfigStore.load()
    private var world: World!
    private var windows: [OverlayWindow] = []
    private let synth = Synth()
    private let reader = ScreenReader()
    private var status: StatusMenu?
    private var link: CADisplayLink?
    private var fallbackTimer: Timer?
    private var lastTick: CFTimeInterval = 0
    private var configStamp = ConfigStore.modificationDate()
    private var primaryHeight: CGFloat = 0
    private let debug = ProcessInfo.processInfo.environment["CRAWLER_DEBUG"] != nil

    func applicationDidFinishLaunching(_ note: Notification) {
        NSApp.unhide(nil)
        world = World(config: config, screens: buildWindows())
        synth.apply(config)
        reader.checkAccess(prompt: config.highlights)
        writeState()
        if config.sound { synth.chime() }
        updateStatusItem()
        startClock()

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            self.world.screens = self.buildWindows()
            self.startClock()
        }

        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(forName: Notification.Name(IPC.reload), object: nil, queue: .main) { [weak self] _ in
            self?.reloadConfig()
        }
        dnc.addObserver(forName: Notification.Name(IPC.command), object: nil, queue: .main) { [weak self] n in
            guard let name = n.object as? String, let cmd = IPC.Command(rawValue: name) else { return }
            self?.run(cmd)
        }

        // Fallback for hand edits of config.json.
        Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            guard let self else { return }
            let stamp = ConfigStore.modificationDate()
            if stamp != self.configStamp { self.reloadConfig() }
            // Pick up a permission granted while running, and refresh diagnostics.
            if self.config.highlights && self.reader.access != .granted { self.reader.checkAccess(prompt: false) }
            self.writeState()
        }
    }

    // MARK: Config

    func reloadConfig() {
        configStamp = ConfigStore.modificationDate()
        apply(ConfigStore.load())
    }

    /// Change config from inside the daemon (menu bar) and persist it so the CLI sees it.
    func change(_ edit: (inout Config) -> Void) {
        var c = config
        edit(&c)
        c.sanitize()
        try? ConfigStore.save(c)
        configStamp = ConfigStore.modificationDate()
        apply(c)
    }

    private func apply(_ c: Config) {
        let wasVisible = config.visible
        let old = config
        config = c
        world.apply(c)
        synth.apply(c)
        if c.highlights && !old.highlights { reader.checkAccess(prompt: true); writeState() }
        updateStatusItem()
        for w in windows { w.scene.container.opacity = Float(c.opacity) }
        if c.visible != wasVisible {
            for w in windows { w.scene.container.isHidden = !c.visible }
        }
    }

    private func updateStatusItem() {
        if config.menubar, status == nil { status = StatusMenu(app: self) }
        if !config.menubar, let s = status { s.remove(); status = nil }
    }

    /// Facts the CLI can't see on its own (permission state), written next to the config.
    private func writeState() {
        let state: [String: Any] = [
            "pid": Int(getpid()),
            "screenAccess": reader.access == .granted,
            "scans": reader.scans,
            "wordsNearby": reader.lastWordCount,
            "scanError": reader.lastError ?? NSNull(),
        ]
        if let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: Paths.state, options: .atomic)
        }
    }

    func run(_ cmd: IPC.Command) {
        switch cmd {
        case .summon:
            if let c = cursor() { handle(world.summon(cursor: c)) }
        case .scatter:
            handle(world.scatter())
        case .burst:
            handle(world.burst())
        case .chime:
            synth.chime()
        case .recheck:
            reader.checkAccess(prompt: true)
            writeState()
        case .quit:
            NSApp.terminate(nil)
        }
    }

    // MARK: Screens

    /// One overlay per display. Returns the displays as boxes in global y-down space.
    private func buildWindows() -> [Box] {
        for w in windows { w.orderOut(nil); w.close() }
        windows.removeAll()
        let screens = NSScreen.screens
        primaryHeight = screens.first?.frame.maxY ?? 0
        var boxes: [Box] = []
        for s in screens {
            let f = s.frame
            let origin = CGPoint(x: f.minX, y: primaryHeight - f.maxY)
            let w = OverlayWindow(screen: s, globalOrigin: origin)
            w.scene.container.opacity = Float(config.opacity)
            w.scene.container.isHidden = !config.visible
            w.orderFrontRegardless()
            windows.append(w)
            boxes.append(Box(x: origin.x, y: origin.y, width: f.width, height: f.height))
        }
        let minX = boxes.map(\.minX).min() ?? 0, maxX = boxes.map(\.maxX).max() ?? 1440
        synth.panWidth = (minX, maxX)
        return boxes
    }

    private func cursor() -> Vec2? {
        let p = NSEvent.mouseLocation
        return Vec2(p.x, primaryHeight - p.y)
    }

    // MARK: Frame clock

    private func startClock() {
        link?.invalidate()
        fallbackTimer?.invalidate()
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let l = screen.displayLink(target: self, selector: #selector(tick(_:)))
            l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
            l.add(to: .main, forMode: .common)
            link = l
        } else {
            fallbackTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                self?.step(now: CACurrentMediaTime())
            }
        }
    }

    @objc private func tick(_ l: CADisplayLink) { step(now: l.timestamp) }

    private func step(now: CFTimeInterval) {
        let dt = lastTick == 0 ? 1.0 / 60 : now - lastTick
        lastTick = now
        guard config.visible else { return }

        if config.highlights {
            reader.tick(creatures: world.creatures.map { ($0.id, $0.position, $0.scale) })
            world.words = reader.words
        } else {
            world.words = []
        }
        handle(world.update(dt: dt, cursor: cursor()))
        if debug, Int(now * 2) != Int((now - dt) * 2), let c = world.creatures.first {
            FileHandle.standardError.write("pos \(c.position) cursor \(cursor()!) screens \(world.screens.count)\n".data(using: .utf8)!)
        }

        let frame = Frame(world: world, showGhosts: config.ghosts)
        let palette = world.palette
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for w in windows { w.scene.render(frame, palette: palette, paletteName: config.palette) }
        CATransaction.commit()
    }

    private func handle(_ events: [CrawlEvent]) {
        guard config.sound else { return }
        for e in events {
            switch e {
            case let .step(_, at, side, pair, pairs, soft): synth.step(at: at, side: side, pair: pair, pairs: pairs, soft: soft)
            case let .tag(at): synth.tag(at: at)
            case let .thread(from, to): synth.thread(from: from, to: to)
            case .summon: synth.arpeggio(up: true)
            case .scatter: synth.arpeggio(up: false)
            case let .chomp(at): synth.chomp(at: at)
            case let .webTick(at): synth.webTick(at: at)
            case let .purr(at): synth.purr(at: at)
            case let .groom(at): synth.groom(at: at)
            case let .snore(at): synth.snore(at: at)
            }
        }
    }

    func applicationWillTerminate(_ note: Notification) { PIDFile.release() }
}

enum PIDFile {
    static func claim() -> Bool {
        if let other = Daemon.runningPID(), other != getpid() { return false }
        try? FileManager.default.createDirectory(at: Paths.home, withIntermediateDirectories: true)
        try? "\(getpid())\n".write(to: Paths.pid, atomically: true, encoding: .utf8)
        return true
    }

    static func release() {
        if let s = try? String(contentsOf: Paths.pid, encoding: .utf8),
           Int32(s.trimmingCharacters(in: .whitespacesAndNewlines)) == getpid() {
            try? FileManager.default.removeItem(at: Paths.pid)
        }
    }
}

// MARK: - Entry

if CommandLine.arguments.contains("--version") {
    print("crawlerd \(crawlerVersion)")
    exit(0)
}

if let i = CommandLine.arguments.firstIndex(of: "--ocr-test"), i + 1 < CommandLine.arguments.count {
    let url = URL(fileURLWithPath: CommandLine.arguments[i + 1])
    guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
          let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { exit(1) }
    let words = ScreenReader().recognizeForTest(img)
    for w in words { print(w.text, Int(w.rect.minX), Int(w.rect.minY), Int(w.rect.width), Int(w.rect.height), w.background.map { String(format: "bg %.2f %.2f %.2f", $0.r, $0.g, $0.b) } ?? "-", w.ink.map { String(format: "ink %.2f %.2f %.2f", $0.r, $0.g, $0.b) } ?? "-") }
    exit(0)
}

if CommandLine.arguments.contains("--render") {
    exit(Snapshot.run(args: CommandLine.arguments))
}

// Detach from the launching terminal so closing it doesn't take the crawler with it.
signal(SIGHUP, SIG_IGN)
_ = setsid()

guard PIDFile.claim() else {
    FileHandle.standardError.write("crawlerd: already running (pid \(Daemon.runningPID() ?? 0))\n".data(using: .utf8)!)
    exit(0)
}

var signalSources: [DispatchSourceSignal] = []
for sig in [SIGTERM, SIGINT] {
    signal(sig, SIG_IGN)
    let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
    src.setEventHandler { NSApp.terminate(nil) }
    src.resume()
    signalSources.append(src)
}

let app = NSApplication.shared
let controller = AppController()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
