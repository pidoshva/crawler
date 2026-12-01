import Foundation

public struct RGB: Equatable, Sendable {
    public var r, g, b: Double
    public init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    public init(hex: UInt32) {
        r = Double((hex >> 16) & 0xFF) / 255
        g = Double((hex >> 8) & 0xFF) / 255
        b = Double(hex & 0xFF) / 255
    }
    public var bytes: (UInt8, UInt8, UInt8) {
        (UInt8(clamp01(r) * 255), UInt8(clamp01(g) * 255), UInt8(clamp01(b) * 255))
    }
}

/// How a word tag is drawn: filled box or outlined box.
public struct TagStyle: Sendable {
    public var fill: RGB?
    public var border: RGB
    public var text: RGB
}

public struct Palette: Sendable {
    public var bone: RGB      // leg segments
    public var joint: RGB     // knee/ankle dots and feet
    public var body: RGB      // body squares
    public var core: RGB      // the glowing center dot
    public var thread: RGB    // long silk lines
    public var tick: RGB      // dashes running along silk
    public var line: RGB      // thin line tying a tag to the body
    public var tagStyles: [TagStyle]

    public static func named(_ n: PaletteName) -> Palette {
        switch n {
        case .classic: return .classic
        case .neon: return .neon
        case .ember: return .ember
        case .ice: return .ice
        case .mono: return .mono
        }
    }

    static func styles(_ a: RGB, _ b: RGB, _ c: RGB, dark: RGB) -> [TagStyle] {
        [
            TagStyle(fill: a, border: RGB(1, 0.85, 0.8), text: RGB(a.r * 0.55, a.g * 0.55, a.b * 0.55)),
            TagStyle(fill: b, border: c, text: c),
            TagStyle(fill: dark, border: a, text: b),
            TagStyle(fill: dark, border: b, text: a),
            TagStyle(fill: dark, border: c, text: b),
            TagStyle(fill: dark, border: a, text: c),
        ]
    }

    // The look from the reference: orange bones, green joints, violet body.
    public static let classic: Palette = {
        let orange = RGB(hex: 0xE8703A), green = RGB(hex: 0x5CE65C), purple = RGB(hex: 0x9B30FF)
        return Palette(bone: orange, joint: green, body: purple, core: RGB(hex: 0x8CFFC8),
                       thread: RGB(hex: 0xB8B8C4), tick: green, line: purple,
                       tagStyles: styles(orange, green, purple, dark: RGB(hex: 0x0B0B0F)))
    }()

    public static let neon: Palette = {
        let pink = RGB(hex: 0xFF3D9A), cyan = RGB(hex: 0x29F0FF), yellow = RGB(hex: 0xF7F04A)
        return Palette(bone: pink, joint: cyan, body: yellow, core: RGB(hex: 0xFFFFFF),
                       thread: RGB(hex: 0xC8C8FF), tick: cyan, line: yellow,
                       tagStyles: styles(pink, cyan, yellow, dark: RGB(hex: 0x0A0A14)))
    }()

    public static let ember: Palette = {
        let red = RGB(hex: 0xFF4A24), gold = RGB(hex: 0xFFC53D), wine = RGB(hex: 0xC2185B)
        return Palette(bone: red, joint: gold, body: wine, core: RGB(hex: 0xFFE9A8),
                       thread: RGB(hex: 0xD9B8A8), tick: gold, line: wine,
                       tagStyles: styles(red, gold, wine, dark: RGB(hex: 0x120806)))
    }()

    public static let ice: Palette = {
        let sky = RGB(hex: 0x6FC3FF), mint = RGB(hex: 0xB8FFF0), violet = RGB(hex: 0x7A6BFF)
        return Palette(bone: sky, joint: mint, body: violet, core: RGB(hex: 0xFFFFFF),
                       thread: RGB(hex: 0xC4D8E8), tick: mint, line: violet,
                       tagStyles: styles(sky, mint, violet, dark: RGB(hex: 0x060A12)))
    }()

    public static let mono: Palette = {
        let w = RGB(hex: 0xF2F2F2), g = RGB(hex: 0x9A9A9A), d = RGB(hex: 0x5E5E5E)
        return Palette(bone: g, joint: w, body: w, core: w, thread: d, tick: w, line: g,
                       tagStyles: styles(w, g, d, dark: RGB(hex: 0x0A0A0A)))
    }()
}
