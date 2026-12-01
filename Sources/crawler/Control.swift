import Foundation
import CrawlerKit

/// Starting, stopping and talking to the overlay.
enum Control {
    /// Where the overlay lives. Prefers the installed app bundle (so macOS permissions attach
    /// to "Crawler"), falls back to a `crawlerd` binary next to this CLI (dev builds).
    static func appBundle() -> URL? {
        let env = ProcessInfo.processInfo.environment["CRAWLER_APP"]
        let home = FileManager.default.homeDirectoryForCurrentUser
        let candidates = [env.map { URL(fileURLWithPath: $0) },
                          home.appendingPathComponent("Applications/Crawler.app"),
                          URL(fileURLWithPath: "/Applications/Crawler.app")].compactMap { $0 }
        return candidates.first { FileManager.default.fileExists(atPath: $0.appendingPathComponent("Contents/MacOS/crawlerd").path) }
    }

    static func daemonBinary() -> URL? {
        if let app = appBundle() { return app.appendingPathComponent("Contents/MacOS/crawlerd") }
        let me = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        let sibling = me.deletingLastPathComponent().appendingPathComponent("crawlerd")
        return FileManager.default.isExecutableFile(atPath: sibling.path) ? sibling : nil
    }

    static var running: Int32? { Daemon.runningPID() }

    @discardableResult
    static func start() -> Result<Int32, ControlError> {
        if let pid = running { return .success(pid) }
        if let app = appBundle() {
            run("/usr/bin/open", ["-g", app.path])
        } else if let bin = daemonBinary() {
            let p = Process()
            p.executableURL = bin
            try? FileManager.default.createDirectory(at: Paths.home, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: Paths.log.path, contents: nil)
            let log = FileHandle(forWritingAtPath: Paths.log.path)
            p.standardOutput = log
            p.standardError = log
            p.standardInput = FileHandle.nullDevice
            do { try p.run() } catch { return .failure(ControlError("could not launch \(bin.path): \(error.localizedDescription)")) }
        } else {
            return .failure(ControlError("Crawler.app not found. Run ./install.sh from the repo."))
        }
        for _ in 0..<40 {
            if let pid = running { return .success(pid) }
            usleep(100_000)
        }
        return .failure(ControlError("the overlay did not start. Check \(Paths.log.path)"))
    }

    @discardableResult
    static func stop() -> Bool {
        guard let pid = running else { return false }
        send(.quit)
        for _ in 0..<20 {
            if running == nil { return true }
            usleep(100_000)
        }
        kill(pid, SIGTERM)
        usleep(300_000)
        return running == nil
    }

    static func send(_ cmd: IPC.Command) {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(IPC.command), object: cmd.rawValue, userInfo: nil, deliverImmediately: true)
    }

    static func save(_ c: Config) throws {
        try ConfigStore.save(c)
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(IPC.reload), object: nil, userInfo: nil, deliverImmediately: true)
    }

    static let installURL = "https://raw.githubusercontent.com/pidoshva/crawler/main/install.sh"

    struct State {
        var screenAccess: Bool?
        var scans = 0
        var words = 0
        var error: String?
    }

    /// What the running overlay last reported (permission, scanning). Nil when it isn't running.
    static func state() -> State? {
        guard running != nil, let data = try? Data(contentsOf: Paths.state),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return State(screenAccess: obj["screenAccess"] as? Bool, scans: obj["scans"] as? Int ?? 0,
                     words: obj["wordsNearby"] as? Int ?? 0, error: obj["scanError"] as? String)
    }

    static func screenAccess() -> Bool? { state()?.screenAccess }

    /// Output of a command, for checks like codesign.
    static func capture(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8) ?? ""
    }

    // MARK: Autostart (LaunchAgent)

    static var autostart: Bool { FileManager.default.fileExists(atPath: Paths.launchAgent.path) }

    static func setAutostart(_ on: Bool) throws {
        if !on {
            try? FileManager.default.removeItem(at: Paths.launchAgent)
            return
        }
        guard let bin = daemonBinary() else { throw ControlError("Crawler.app not found. Run ./install.sh first.") }
        let plist: [String: Any] = [
            "Label": Paths.agentLabel,
            "ProgramArguments": [bin.path],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive",
            "StandardOutPath": Paths.log.path,
            "StandardErrorPath": Paths.log.path,
        ]
        try FileManager.default.createDirectory(at: Paths.launchAgent.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: Paths.launchAgent)
    }

    @discardableResult
    static func run(_ path: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }
}

struct ControlError: Error, CustomStringConvertible {
    let description: String
    init(_ s: String) { description = s }
}
