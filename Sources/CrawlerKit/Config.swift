import Foundation

public let crawlerVersion = "1.0.0"

public enum Mode: String, CaseIterable, Codable, Sendable {
    case follow, wander, shy, stay
    public var blurb: String {
        switch self {
        case .follow: return "chases your cursor"
        case .wander: return "roams the screens on its own"
        case .shy: return "wanders, runs from the cursor"
        case .stay: return "sits still and fidgets"
        }
    }
}

public enum SoundTheme: String, CaseIterable, Codable, Sendable {
    case soft, chip, glass, tick
    public var blurb: String {
        switch self {
        case .soft: return "round sine blips"
        case .chip: return "8-bit square chirps"
        case .glass: return "FM bell pings"
        case .tick: return "dry mechanical clicks"
        }
    }
}

public enum PaletteName: String, CaseIterable, Codable, Sendable {
    case classic, neon, ember, ice, mono
}

/// Everything the user can change. Stored as JSON at `Paths.config`.
public struct Config: Codable, Equatable, Sendable {
    public var mode: Mode = .follow
    public var design: Design = .wire
    public var count: Int = 1
    public var legs: Int = 8
    public var size: Double = 1.0
    public var speed: Double = 1.0
    public var visible: Bool = true
    public var opacity: Double = 1.0
    public var palette: PaletteName = .classic
    public var sound: Bool = true
    public var volume: Double = 0.45
    public var soundTheme: SoundTheme = .soft
    public var highlights: Bool = true
    public var threads: Bool = true
    public var ghosts: Bool = true
    public var menubar: Bool = true

    public init() {}

    // Tolerant decoding: unknown keys are ignored, missing keys keep their default.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Config.defaults
        mode = (try? c.decodeIfPresent(Mode.self, forKey: .mode)) ?? d.mode
        design = (try? c.decodeIfPresent(Design.self, forKey: .design)) ?? d.design
        count = (try? c.decodeIfPresent(Int.self, forKey: .count)) ?? d.count
        legs = (try? c.decodeIfPresent(Int.self, forKey: .legs)) ?? d.legs
        size = (try? c.decodeIfPresent(Double.self, forKey: .size)) ?? d.size
        speed = (try? c.decodeIfPresent(Double.self, forKey: .speed)) ?? d.speed
        visible = (try? c.decodeIfPresent(Bool.self, forKey: .visible)) ?? d.visible
        opacity = (try? c.decodeIfPresent(Double.self, forKey: .opacity)) ?? d.opacity
        palette = (try? c.decodeIfPresent(PaletteName.self, forKey: .palette)) ?? d.palette
        sound = (try? c.decodeIfPresent(Bool.self, forKey: .sound)) ?? d.sound
        volume = (try? c.decodeIfPresent(Double.self, forKey: .volume)) ?? d.volume
        soundTheme = (try? c.decodeIfPresent(SoundTheme.self, forKey: .soundTheme)) ?? d.soundTheme
        highlights = (try? c.decodeIfPresent(Bool.self, forKey: .highlights)) ?? d.highlights
        threads = (try? c.decodeIfPresent(Bool.self, forKey: .threads)) ?? d.threads
        ghosts = (try? c.decodeIfPresent(Bool.self, forKey: .ghosts)) ?? d.ghosts
        menubar = (try? c.decodeIfPresent(Bool.self, forKey: .menubar)) ?? d.menubar
        sanitize()
    }

    public static let defaults = Config()

    public mutating func sanitize() {
        count = min(6, max(1, count))
        legs = min(12, max(4, legs - legs % 2))
        size = min(3, max(0.4, size))
        speed = min(3, max(0.2, speed))
        opacity = min(1, max(0.1, opacity))
        volume = min(1, max(0, volume))
    }
}

// MARK: - Settings metadata (drives the CLI's `set`, `get` and the interactive panel)

public enum SettingKind: Sendable {
    case choice([String])
    case toggle
    case number(min: Double, max: Double, step: Double, decimals: Int)
}

public struct Setting: Sendable {
    public let key: String
    public let label: String
    public let help: String
    public let kind: SettingKind
    public let group: String
}

public enum ConfigError: Error, CustomStringConvertible {
    case unknownKey(String)
    case badValue(key: String, value: String, expected: String)
    public var description: String {
        switch self {
        case .unknownKey(let k): return "unknown setting '\(k)'"
        case .badValue(let k, let v, let e): return "'\(v)' is not valid for \(k) (expected \(e))"
        }
    }
}

extension Config {
    public static let settings: [Setting] = [
        Setting(key: "mode", label: "mode", help: "follow · wander · shy · stay", kind: .choice(Mode.allCases.map(\.rawValue)), group: "motion"),
        Setting(key: "speed", label: "speed", help: "how fast it scuttles", kind: .number(min: 0.2, max: 3, step: 0.1, decimals: 1), group: "motion"),
        Setting(key: "count", label: "crawlers", help: "how many crawl at once", kind: .number(min: 1, max: 6, step: 1, decimals: 0), group: "motion"),
        Setting(key: "design", label: "design", help: "wire · hexapod · circuit · hud · sentinel", kind: .choice(Design.allCases.map(\.rawValue)), group: "body"),
        Setting(key: "legs", label: "legs", help: "leg count, always even", kind: .number(min: 4, max: 12, step: 2, decimals: 0), group: "body"),
        Setting(key: "size", label: "size", help: "body scale", kind: .number(min: 0.4, max: 3, step: 0.1, decimals: 1), group: "body"),
        Setting(key: "palette", label: "palette", help: "color scheme", kind: .choice(PaletteName.allCases.map(\.rawValue)), group: "body"),
        Setting(key: "opacity", label: "opacity", help: "overall transparency", kind: .number(min: 0.1, max: 1, step: 0.05, decimals: 2), group: "body"),
        Setting(key: "visible", label: "visible", help: "show or hide the crawlers", kind: .toggle, group: "body"),
        Setting(key: "highlights", label: "highlights", help: "highlight real words it walks over (Screen Recording)", kind: .toggle, group: "effects"),
        Setting(key: "threads", label: "threads", help: "silk lines shot across the screen", kind: .toggle, group: "effects"),
        Setting(key: "ghosts", label: "ghosts", help: "afterimage squares around the body", kind: .toggle, group: "effects"),
        Setting(key: "sound", label: "sound", help: "footstep and effect sounds", kind: .toggle, group: "sound"),
        Setting(key: "soundTheme", label: "theme", help: "soft · chip · glass · tick", kind: .choice(SoundTheme.allCases.map(\.rawValue)), group: "sound"),
        Setting(key: "volume", label: "volume", help: "master volume", kind: .number(min: 0, max: 1, step: 0.05, decimals: 2), group: "sound"),
        Setting(key: "menubar", label: "menu bar", help: "spider icon in the menu bar", kind: .toggle, group: "system"),
    ]

    public static func setting(_ key: String) -> Setting? {
        let k = key.lowercased()
        let aliases = ["theme": "soundtheme", "crawlers": "count", "sound-theme": "soundtheme", "sound_theme": "soundtheme", "tags": "highlights", "highlight": "highlights"]
        let resolved = aliases[k] ?? k
        return settings.first { $0.key.lowercased() == resolved }
    }

    public func value(_ key: String) -> String {
        switch key {
        case "mode": return mode.rawValue
        case "design": return design.rawValue
        case "count": return String(count)
        case "legs": return String(legs)
        case "size": return String(format: "%.1f", size)
        case "speed": return String(format: "%.1f", speed)
        case "visible": return visible ? "on" : "off"
        case "opacity": return String(format: "%.2f", opacity)
        case "palette": return palette.rawValue
        case "sound": return sound ? "on" : "off"
        case "volume": return String(format: "%.2f", volume)
        case "soundTheme": return soundTheme.rawValue
        case "highlights": return highlights ? "on" : "off"
        case "threads": return threads ? "on" : "off"
        case "ghosts": return ghosts ? "on" : "off"
        case "menubar": return menubar ? "on" : "off"
        default: return "?"
        }
    }

    public func numeric(_ key: String) -> Double {
        switch key {
        case "count": return Double(count)
        case "legs": return Double(legs)
        case "size": return size
        case "speed": return speed
        case "opacity": return opacity
        case "volume": return volume
        default: return 0
        }
    }

    static func parseBool(_ s: String) -> Bool? {
        switch s.lowercased() {
        case "on", "true", "yes", "1", "enable", "enabled": return true
        case "off", "false", "no", "0", "disable", "disabled": return false
        default: return nil
        }
    }

    public mutating func set(_ rawKey: String, _ raw: String) throws {
        guard let s = Config.setting(rawKey) else { throw ConfigError.unknownKey(rawKey) }
        let v = raw.lowercased()
        switch s.kind {
        case .toggle:
            let current = value(s.key) == "on"
            let b: Bool
            if v == "toggle" { b = !current } else if let p = Config.parseBool(v) { b = p } else {
                throw ConfigError.badValue(key: s.key, value: raw, expected: "on or off")
            }
            switch s.key {
            case "visible": visible = b
            case "sound": sound = b
            case "highlights": highlights = b
            case "threads": threads = b
            case "ghosts": ghosts = b
            case "menubar": menubar = b
            default: break
            }
        case .choice(let options):
            guard options.contains(v) else {
                throw ConfigError.badValue(key: s.key, value: raw, expected: options.joined(separator: ", "))
            }
            switch s.key {
            case "mode": mode = Mode(rawValue: v)!
            case "design": design = Design(rawValue: v)!
            case "palette": palette = PaletteName(rawValue: v)!
            case "soundTheme": soundTheme = SoundTheme(rawValue: v)!
            default: break
            }
        case .number(let lo, let hi, _, _):
            guard let d = Double(v), d.isFinite else {
                throw ConfigError.badValue(key: s.key, value: raw, expected: "a number \(fmt(lo))–\(fmt(hi))")
            }
            let x = min(hi, max(lo, d))
            switch s.key {
            case "count": count = Int(x.rounded())
            case "legs": legs = Int(x.rounded())
            case "size": size = x
            case "speed": speed = x
            case "opacity": opacity = x
            case "volume": volume = x
            default: break
            }
        }
        sanitize()
    }

    /// Step a setting forward/back (used by arrow keys in the panel).
    public mutating func nudge(_ key: String, _ direction: Int) {
        guard let s = Config.setting(key) else { return }
        switch s.kind {
        case .toggle:
            try? set(key, "toggle")
        case .choice(let options):
            let i = options.firstIndex(of: value(key)) ?? 0
            let n = options.count
            try? set(key, options[((i + direction) % n + n) % n])
        case .number(_, _, let step, _):
            let next = numeric(key) + Double(direction) * step
            try? set(key, String((next / step).rounded() * step))
        }
    }
}

private func fmt(_ d: Double) -> String {
    d == d.rounded() ? String(Int(d)) : String(d)
}

// MARK: - Files

public enum Paths {
    public static var home: URL {
        if let x = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"], !x.isEmpty {
            return URL(fileURLWithPath: x).appendingPathComponent("crawler")
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/crawler")
    }
    public static var config: URL { home.appendingPathComponent("config.json") }
    public static var pid: URL { home.appendingPathComponent("crawlerd.pid") }
    public static var log: URL { home.appendingPathComponent("crawlerd.log") }
    public static var state: URL { home.appendingPathComponent("state.json") }
    public static let agentLabel = "dev.crawler.agent"
    public static var launchAgent: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")
    }
}

public enum ConfigStore {
    public static func load() -> Config {
        guard let data = try? Data(contentsOf: Paths.config),
              let c = try? JSONDecoder().decode(Config.self, from: data) else { return Config() }
        return c
    }

    public static func save(_ c: Config) throws {
        try FileManager.default.createDirectory(at: Paths.home, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(c).write(to: Paths.config, options: .atomic)
    }

    public static func modificationDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: Paths.config.path))?[.modificationDate] as? Date
    }
}

// MARK: - IPC (CLI -> daemon) over distributed notifications

public enum IPC {
    /// Config changed on disk; reload it.
    public static let reload = "dev.crawler.reload"
    /// A one-shot command. The notification `object` is the command name.
    public static let command = "dev.crawler.command"

    public enum Command: String, CaseIterable, Sendable {
        case summon      // run to the cursor
        case scatter     // teleport-scatter to random spots
        case burst       // shoot threads and highlight nearby words
        case chime       // play the startup chime (sound test)
        case recheck     // re-check Screen Recording permission
        case quit
    }
}

public enum Daemon {
    /// PID of the running overlay, if any.
    public static func runningPID() -> Int32? {
        guard let s = try? String(contentsOf: Paths.pid, encoding: .utf8),
              let pid = Int32(s.trimmingCharacters(in: .whitespacesAndNewlines)), pid > 0 else { return nil }
        return kill(pid, 0) == 0 ? pid : nil
    }
}
