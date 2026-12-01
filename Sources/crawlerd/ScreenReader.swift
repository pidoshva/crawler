import AppKit
import CoreGraphics
import ScreenCaptureKit
import Vision
import CrawlerKit

/// Finds the real words under the crawlers. Every ~0.7 s it captures a small region around
/// each crawler (excluding our own overlay), runs on-device Vision OCR, and hands back word
/// boxes in global coordinates. Nothing is stored or sent anywhere; images live for one scan.
final class ScreenReader {
    enum Access { case unknown, granted, denied }

    private(set) var access: Access = .unknown
    /// Diagnostics for `crawler status`: how scanning is going, never what it saw.
    private(set) var scans = 0
    private(set) var lastWordCount = 0
    private(set) var lastError: String?
    private var busy = false
    private var lastScan: [Int: (at: Date, center: Vec2)] = [:]
    private var wordsByCreature: [Int: (at: Date, words: [ScreenWord])] = [:]
    private var content: SCShareableContent?
    private var contentAt = Date.distantPast
    private var requested = false
    private var lineCounter = 0
    private var lastProbe = Date.distantPast

    /// All fresh words, merged across crawlers.
    var words: [ScreenWord] {
        let now = Date()
        return wordsByCreature.values.filter { now.timeIntervalSince($0.at) < 4 }.flatMap(\.words)
    }

    func checkAccess(prompt: Bool) {
        if CGPreflightScreenCaptureAccess() {
            access = .granted
        } else {
            access = .denied
            if prompt && !requested {
                requested = true
                _ = CGRequestScreenCaptureAccess()
            }
        }
    }

    /// Call every frame; it decides on its own when a scan is due.
    func tick(creatures: [(id: Int, position: Vec2, scale: Double)]) {
        guard !busy else { return }
        let now = Date()
        // The preflight check can say "no" even when access was granted, so when it does we still
        // try a capture now and then; a successful capture is the real answer.
        if access != .granted, now.timeIntervalSince(lastProbe) < 5 { return }
        lastProbe = now
        // Pick the crawler whose view is most stale.
        let due = creatures.compactMap { c -> (Int, Vec2, Double, Double)? in
            guard let last = lastScan[c.id] else { return (c.id, c.position, c.scale, .infinity) }
            let age = now.timeIntervalSince(last.at)
            let moved = c.position.distance(to: last.center)
            if age > 2.5 || (age > 0.6 && moved > 90 * c.scale) { return (c.id, c.position, c.scale, age) }
            return nil
        }.max { $0.3 < $1.3 }
        guard let (id, center, scale, _) = due else { return }

        busy = true
        lastScan[id] = (now, center)
        let half = 300 * max(1, scale)
        let region = CGRect(x: center.x - half, y: center.y - half * 0.75, width: 2 * half, height: 1.5 * half)
        Task { [weak self] in
            let found = await self?.scan(region: region) ?? []
            await MainActor.run {
                guard let self else { return }
                self.wordsByCreature[id] = (Date(), found)
                self.scans += 1
                self.lastWordCount = found.count
                self.busy = false
            }
        }
    }

    private func shareable() async throws -> SCShareableContent {
        if let c = content, Date().timeIntervalSince(contentAt) < 10 { return c }
        let c = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        content = c
        contentAt = Date()
        return c
    }

    private func scan(region: CGRect) async -> [ScreenWord] {
        do {
            let content = try await shareable()
            let mid = CGPoint(x: region.midX, y: region.midY)
            guard let display = content.displays.first(where: { $0.frame.contains(mid) }) else { return [] }
            let clip = region.intersection(display.frame)
            guard clip.width > 40, clip.height > 40 else { return [] }

            let me = content.applications.filter { $0.processID == getpid() }
            let filter = SCContentFilter(display: display, excludingApplications: me, exceptingWindows: [])
            let cfg = SCStreamConfiguration()
            let scale = CGFloat(filter.pointPixelScale)
            cfg.sourceRect = clip.offsetBy(dx: -display.frame.minX, dy: -display.frame.minY)
            cfg.width = Int(clip.width * scale)
            cfg.height = Int(clip.height * scale)
            cfg.showsCursor = false
            cfg.captureResolution = .best
            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg)
            await MainActor.run { self.lastError = nil; self.access = .granted }
            return recognize(image, in: clip)
        } catch {
            let message = error.localizedDescription
            await MainActor.run { self.lastError = message }
            return []
        }
    }

    func recognizeForTest(_ image: CGImage) -> [ScreenWord] {
        recognize(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }

    private func recognize(_ image: CGImage, in clip: CGRect) -> [ScreenWord] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.012
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        guard (try? handler.perform([request])) != nil, let results = request.results else { return [] }
        let pixels = Pixels(image)

        var out: [ScreenWord] = []
        for obs in results {
            guard let cand = obs.topCandidates(1).first, cand.confidence > 0.3 else { continue }
            let text = cand.string
            lineCounter += 1
            let line = lineCounter
            var index = 0
            text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .byWords) { word, range, _, _ in
                guard let word, word.count >= 1,
                      let box = try? cand.boundingBox(for: range)?.boundingBox else { return }
                // Vision is normalized with a bottom-left origin; convert to global y-down points.
                let r = Box(x: clip.minX + box.minX * clip.width,
                            y: clip.minY + (1 - box.maxY) * clip.height,
                            width: box.width * clip.width,
                            height: box.height * clip.height)
                guard r.width > 2, r.height > 5, r.height < 80 else { return }
                // Box in image pixels, top-left origin.
                let px = CGRect(x: box.minX * Double(image.width), y: (1 - box.maxY) * Double(image.height),
                                width: box.width * Double(image.width), height: box.height * Double(image.height))
                let (bg, ink) = pixels?.colors(around: px) ?? (nil, nil)
                out.append(ScreenWord(text: word, rect: r, line: line, index: index, background: bg, ink: ink))
                index += 1
            }
        }
        return out
    }
}

/// RGBA copy of a capture, for sampling a word's background and ink colors.
private struct Pixels {
    let width: Int, height: Int
    let data: [UInt8]

    init?(_ image: CGImage) {
        width = image.width
        height = image.height
        var buf = [UInt8](repeating: 0, count: width * height * 4)
        guard let ctx = CGContext(data: &buf, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        data = buf
    }

    func at(_ x: Int, _ y: Int) -> RGB? {
        guard x >= 0, y >= 0, x < width, y < height else { return nil }
        let i = (y * width + x) * 4   // CGContext rows start at the top here
        return RGB(Double(data[i]) / 255, Double(data[i + 1]) / 255, Double(data[i + 2]) / 255)
    }

    /// Background: median of a ring just outside the box. Ink: the pixel inside it that differs most.
    func colors(around r: CGRect) -> (RGB?, RGB?) {
        var ring: [RGB] = []
        let pad = 3.0
        for k in 0..<16 {
            let x = Int(r.minX + r.width * Double(k) / 15)
            if let c = at(x, Int(r.minY - pad)) { ring.append(c) }
            if let c = at(x, Int(r.maxY + pad)) { ring.append(c) }
        }
        guard !ring.isEmpty else { return (nil, nil) }
        let lum: (RGB) -> Double = { 0.299 * $0.r + 0.587 * $0.g + 0.114 * $0.b }
        let bg = ring.sorted { lum($0) < lum($1) }[ring.count / 2]
        var ink: RGB?
        var best = 0.0
        for yy in 0..<5 {
            for xx in 0..<12 {
                let x = Int(r.minX + r.width * (Double(xx) + 0.5) / 12), y = Int(r.minY + r.height * (Double(yy) + 0.5) / 5)
                guard let c = at(x, y) else { continue }
                let d = abs(lum(c) - lum(bg))
                if d > best { best = d; ink = c }
            }
        }
        return (bg, ink)
    }
}
