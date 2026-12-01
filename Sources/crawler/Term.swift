import Foundation
import CrawlerKit

/// ANSI styling in the crawler palette, plus raw-mode terminal plumbing.
enum Term {
    static let isTTY = isatty(STDOUT_FILENO) == 1
    static var color = isTTY && ProcessInfo.processInfo.environment["NO_COLOR"] == nil

    // Palette (matches the classic overlay)
    static let orange = RGB(hex: 0xE8703A)
    static let green = RGB(hex: 0x5CE65C)
    static let purple = RGB(hex: 0x9B30FF)
    static let mint = RGB(hex: 0x8CFFC8)
    static let gray = RGB(hex: 0x6E6E78)
    static let dim = RGB(hex: 0x3A3A42)
    static let text = RGB(hex: 0xD8D8DE)
    static let ink = RGB(hex: 0x0B0B0F)
    static let red = RGB(hex: 0xFF5A5A)

    static func fg(_ c: RGB) -> String {
        guard color else { return "" }
        let (r, g, b) = c.bytes
        return "\u{1B}[38;2;\(r);\(g);\(b)m"
    }
    static func bg(_ c: RGB) -> String {
        guard color else { return "" }
        let (r, g, b) = c.bytes
        return "\u{1B}[48;2;\(r);\(g);\(b)m"
    }
    static var reset: String { color ? "\u{1B}[0m" : "" }
    static var bold: String { color ? "\u{1B}[1m" : "" }

    static func paint(_ s: String, _ c: RGB, bold b: Bool = false) -> String {
        (b ? bold : "") + fg(c) + s + reset
    }

    /// The reference's highlight boxes, as terminal tags.
    enum TagLook { case orangeFill, greenFill, orangeLine, greenLine, purpleLine }
    static func tag(_ s: String, _ look: TagLook) -> String {
        guard color else { return "[\(s)]" }
        switch look {
        case .orangeFill: return bg(orange) + fg(ink) + " \(s) " + reset
        case .greenFill: return bg(green) + fg(purple) + bold + " \(s) " + reset
        case .orangeLine: return fg(orange) + "▕" + fg(green) + s + fg(orange) + "▏" + reset
        case .greenLine: return fg(green) + "▕" + fg(orange) + s + fg(green) + "▏" + reset
        case .purpleLine: return fg(purple) + "▕" + fg(green) + s + fg(purple) + "▏" + reset
        }
    }

    /// Visible width of a string that may contain ANSI escapes.
    static func width(_ s: String) -> Int {
        var n = 0, inEsc = false
        for ch in s.unicodeScalars {
            if inEsc { if ch == "m" { inEsc = false }; continue }
            if ch == "\u{1B}" { inEsc = true; continue }
            n += 1
        }
        return n
    }

    static func pad(_ s: String, _ w: Int) -> String {
        let n = width(s)
        return n >= w ? s : s + String(repeating: " ", count: w - n)
    }

    static func size() -> (cols: Int, rows: Int) {
        var ws = winsize()
        if ioctl(STDOUT_FILENO, TIOCGWINSZ, &ws) == 0, ws.ws_col > 0 { return (Int(ws.ws_col), Int(ws.ws_row)) }
        return (100, 30)
    }

    static func write(_ s: String) {
        FileHandle.standardOutput.write(s.data(using: .utf8)!)
    }

    // MARK: Raw mode

    private static var saved = termios()
    private static var raw = false

    static func enterRaw() {
        tcgetattr(STDIN_FILENO, &saved)
        var t = saved
        t.c_lflag &= ~tcflag_t(ICANON | ECHO)
        t.c_cc.16 = 0   // VMIN
        t.c_cc.17 = 0   // VTIME
        tcsetattr(STDIN_FILENO, TCSANOW, &t)
        raw = true
        write("\u{1B}[?1049h\u{1B}[?25l\u{1B}[2J")
        for sig in [SIGINT, SIGTERM, SIGHUP] {
            signal(sig) { _ in Term.leaveRaw(); exit(0) }
        }
    }

    static func leaveRaw() {
        guard raw else { return }
        raw = false
        write("\u{1B}[0m\u{1B}[?25h\u{1B}[?1049l")
        tcsetattr(STDIN_FILENO, TCSANOW, &saved)
    }

    enum Key { case up, down, left, right, enter, space, esc, char(Character) }

    /// Wait up to `timeout` ms for a key.
    private static var queued: [UInt8] = []

    static func readKey(timeout: Int32) -> Key? {
        if queued.isEmpty {
            var pfd = pollfd(fd: STDIN_FILENO, events: Int16(POLLIN), revents: 0)
            guard poll(&pfd, 1, timeout) > 0 else { return nil }
            var chunk = [UInt8](repeating: 0, count: 64)
            let got = read(STDIN_FILENO, &chunk, 64)
            guard got > 0 else { return nil }
            queued = Array(chunk[0..<got])
        }
        // Take one key (an escape sequence is up to 3 bytes) and leave the rest for next time.
        let take = queued[0] == 27 && queued.count >= 3 && (queued[1] == 91 || queued[1] == 79) ? 3 : 1
        let buf = Array(queued[0..<take])
        queued.removeFirst(take)
        let n = buf.count
        if buf[0] == 27 {
            if n >= 3 && (buf[1] == 91 || buf[1] == 79) {
                switch buf[2] {
                case 65: return .up
                case 66: return .down
                case 67: return .right
                case 68: return .left
                default: return nil
                }
            }
            return .esc
        }
        if buf[0] == 13 || buf[0] == 10 { return .enter }
        if buf[0] == 32 { return .space }
        if buf[0] == 3 { return .char("q") }
        return .char(Character(UnicodeScalar(buf[0])))
    }
}

/// The wordmark, painted with a left-to-right orange → purple gradient.
enum Logo {
    static let lines = [
        "┏━╸┏━┓┏━┓╻ ╻╻  ┏━╸┏━┓",
        "┃  ┣┳┛┣━┫┃╻┃┃  ┣╸ ┣┳┛",
        "┗━╸╹┗╸╹ ╹┗┻┛┗━╸┗━╸╹┗╸",
    ]

    static func render(indent: Int = 2) -> [String] {
        lines.map { line in
            let chars = Array(line)
            var out = String(repeating: " ", count: indent)
            for (i, ch) in chars.enumerated() {
                let t = Double(i) / Double(max(1, chars.count - 1))
                let c = RGB(lerp(Term.orange.r, Term.purple.r, t), lerp(Term.orange.g, Term.purple.g, t),
                            lerp(Term.orange.b, Term.purple.b, t))
                out += Term.fg(c) + String(ch)
            }
            return out + Term.reset
        }
    }
}
