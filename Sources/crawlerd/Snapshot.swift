import AppKit
import ImageIO
import QuartzCore
import UniformTypeIdentifiers
import CrawlerKit

/// `crawlerd --render out.png|out.gif` draws the creature offscreen on black, using the
/// same layers as the overlay. Used for README media and for checking the look without a desktop.
enum Snapshot {
    static func run(args: [String]) -> Int32 {
        func arg(_ name: String) -> String? {
            guard let i = args.firstIndex(of: name), i + 1 < args.count else { return nil }
            return args[i + 1]
        }
        guard let out = arg("--render") else { return 2 }
        let width = Double(arg("--width") ?? "900") ?? 900
        let height = Double(arg("--height") ?? "900") ?? 900
        let seconds = Double(arg("--seconds") ?? "3") ?? 3
        let frames = Int(arg("--frames") ?? "1") ?? 1
        let scale = CGFloat(Double(arg("--scale") ?? "2") ?? 2)

        var config = ConfigStore.load()
        for (key, value) in zip(args, args.dropFirst()) where key.hasPrefix("--set:") {
            try? config.set(String(key.dropFirst(6)), value)
        }
        config.visible = true

        let screen = Box(x: 0, y: 0, width: width, height: height)
        let world = World(config: config, screens: [screen], seed: UInt64(arg("--seed") ?? "11") ?? 11)
        let (textLayers, words) = args.contains("--no-text") ? ([], []) : layoutText(width: width, height: height, scale: scale)
        world.words = words
        let center = screen.center
        let icon = args.contains("--icon")
        let still = args.contains("--still-cursor")
        if icon {
            world.place(at: center + Vec2(0, height * 0.04), heading: -.pi / 2)
        }
        func cursor(_ t: Double) -> Vec2? {
            if icon { return nil }
            if still { return center + Vec2(width * 0.12, 0) }
            return center + Vec2(cos(t * 0.9) * width * 0.28, sin(t * 1.3) * height * 0.22)
        }

        let fps = 30.0
        var t = 0.0
        while t < seconds {
            _ = world.update(dt: 1 / 60, cursor: cursor(t))
            t += 1 / 60
        }
        if frames > 1 && !args.contains("--no-burst") { _ = world.burst() }

        let scene = SceneLayers(bounds: CGRect(x: 0, y: 0, width: width, height: height), origin: .zero,
                                contentsScale: scale)
        let root = CALayer()
        root.frame = CGRect(x: 0, y: 0, width: width, height: height)
        root.backgroundColor = CGColor(gray: 0, alpha: 1)
        if icon {
            // macOS icon grid: a rounded square inset from the canvas edge.
            root.backgroundColor = nil
            let plate = CALayer()
            let inset = width * 0.1
            plate.frame = CGRect(x: inset, y: inset, width: width - 2 * inset, height: height - 2 * inset)
            plate.cornerRadius = plate.frame.width * 0.225
            plate.cornerCurve = .continuous
            plate.backgroundColor = CGColor(srgbRed: 0.04, green: 0.04, blue: 0.06, alpha: 1)
            plate.borderColor = CGColor(srgbRed: 0.61, green: 0.19, blue: 1, alpha: 0.55)
            plate.borderWidth = width * 0.006
            root.addSublayer(plate)
        }
        for l in textLayers { root.addSublayer(l) }
        root.addSublayer(scene.container)

        var images: [CGImage] = []
        for i in 0..<frames {
            if i > 0 {
                for _ in 0..<Int(60 / fps) {
                    _ = world.update(dt: 1 / 60, cursor: cursor(t))
                    t += 1 / 60
                }
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            scene.render(Frame(world: world, showGhosts: config.ghosts), palette: world.palette,
                         paletteName: config.palette)
            CATransaction.commit()
            CATransaction.flush()
            if let img = draw(root, width: width, height: height, scale: scale) { images.append(img) }
        }

        let url = URL(fileURLWithPath: out)
        let isGif = url.pathExtension.lowercased() == "gif"
        let type = isGif ? UTType.gif : UTType.png
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString,
                                                         isGif ? images.count : 1, nil) else { return 1 }
        if isGif {
            CGImageDestinationSetProperties(dest, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
            for img in images {
                CGImageDestinationAddImage(dest, img, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 1 / fps]] as CFDictionary)
            }
        } else if let last = images.last {
            CGImageDestinationAddImage(dest, last, nil)
        }
        return CGImageDestinationFinalize(dest) ? 0 : 1
    }

    /// A dim paragraph behind the crawler, like a page it is walking across. Returns the
    /// line layers and each word's rect, which is what OCR would report on a real screen.
    private static func layoutText(width: Double, height: Double, scale: CGFloat) -> ([CALayer], [ScreenWord]) {
        let font = NSFont(name: "Helvetica Neue", size: 21) ?? .systemFont(ofSize: 21)
        let attrs: [NSAttributedString.Key: Any] = [.font: font]
        let space = (" " as NSString).size(withAttributes: attrs).width
        let lineH = 34.0, margin = 28.0
        var layers: [CALayer] = []
        var words: [ScreenWord] = []
        var all = SampleText.paragraph.split(separator: " ").map(String.init)
        all += all + all
        var y = margin, line = 0, k = 0
        while y + lineH < height - margin, k < all.count {
            var x = margin, idx = 0, text = ""
            while k < all.count {
                let w = all[k]
                let ww = (w as NSString).size(withAttributes: attrs).width
                if x + ww > width - margin { break }
                let core = w.trimmingCharacters(in: .punctuationCharacters)
                let coreW = (core as NSString).size(withAttributes: attrs).width
                words.append(ScreenWord(text: core, rect: Box(x: x, y: y + 5, width: coreW, height: 21), line: line, index: idx,
                                        background: RGB(0, 0, 0), ink: RGB(0.34, 0.34, 0.34)))
                text += (text.isEmpty ? "" : " ") + w
                x += ww + space
                idx += 1; k += 1
            }
            let t = CATextLayer()
            t.contentsScale = scale
            t.isGeometryFlipped = false
            t.font = font
            t.fontSize = 21
            t.foregroundColor = CGColor(gray: 0.34, alpha: 1)
            t.string = text
            // root is not flipped: convert y-down to y-up.
            t.frame = CGRect(x: margin, y: height - y - lineH + 2, width: width, height: lineH)
            layers.append(t)
            y += lineH; line += 1
        }
        return (layers, words)
    }

    private static func draw(_ layer: CALayer, width: Double, height: Double, scale: CGFloat) -> CGImage? {
        let w = Int(width * scale), h = Int(height * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        layer.render(in: ctx)
        return ctx.makeImage()
    }
}
