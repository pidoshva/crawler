/// Sample text for previews (README renders and the terminal panel), where there is no real
/// screen to read. On the desktop the crawler only ever highlights words that are actually there.
public enum SampleText {
    public static let paragraph = """
    Spiders are air-breathing arthropods that have eight legs, chelicerae with fangs generally able to inject venom, \
    and spinnerets that extrude silk. The body has two tagmata, a cephalothorax and an abdomen, joined by a small \
    cylindrical pedicel. Unlike insects, spiders do not have antennae. Their nervous system is the most centralized \
    of all arthropods. Most species hunt by sensing vibrations on surfaces, and many build webs to catch prey. \
    Members of the family Salticidae use excellent vision to stalk and leap. Silk is used as wrappers for prey, \
    as nests for fertilized eggs, as a dragline when falling, and for ballooning across long distances in the wind. \
    About half the species wait in ambush rather than chase, and only a brown recluse or widow is dangerous to people.
    """

    /// Lay the paragraph out on a monospace grid, returning each word's cell rect.
    public static func gridWords(columns: Int, rows: Int, cell: (w: Double, h: Double), origin: Vec2 = .zero, rowStride: Int = 1) -> [ScreenWord] {
        var out: [ScreenWord] = []
        var line = 0, col = 0, index = 0
        let words = paragraph.split(separator: " ").map(String.init)
        var i = 0
        while line < rows {
            let w = words[i % words.count]
            if col + w.count > columns { line += 1; col = 0; index = 0; continue }
            i += 1
            out.append(ScreenWord(text: w, rect: Box(x: origin.x + Double(col) * cell.w, y: origin.y + Double(line * rowStride) * cell.h,
                                                     width: Double(w.count) * cell.w, height: cell.h),
                                  line: line, index: index))
            index += 1
            col += w.count + 1
        }
        return out
    }
}
