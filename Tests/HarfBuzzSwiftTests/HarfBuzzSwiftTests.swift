import Foundation
import Testing
@testable import HarfBuzzSwift

/// `Resources/Inter-Variable.ttf` is Inter (SIL Open Font License, `Inter-OFL.txt`): a variable
/// font with weight and optical size axes, and OpenType kerning.
/// `Resources/NotoSansArabic-Subset.ttf` is the basic Arabic letters, marks and digits of Noto Sans
/// Arabic (SIL Open Font License, `NotoSansArabic-OFL.txt`).
@Suite struct HarfBuzzSwiftTests {

    static let inter = Bundle.module.url(forResource: "Inter-Variable", withExtension: "ttf", subdirectory: "Resources")!.path

    static let arabic = Bundle.module.url(forResource: "NotoSansArabic-Subset", withExtension: "ttf", subdirectory: "Resources")!.path

    func font(size: Float? = 32, variations: [String: Float] = [:]) throws -> HarfBuzzFont {
        try HarfBuzzFont(face: HarfBuzzFace(path: Self.inter), size: size, variations: variations)
    }

    @Test func opensFaces() throws {
        let face = try HarfBuzzFace(path: Self.inter)
        #expect(face.unitsPerEm == 2048 && face.glyphCount > 1000 && face.index == 0)
        #expect(try HarfBuzzFace.faceCount(path: Self.inter) == 1)
        #expect(face.variationAxes.map(\.tag).contains("wght"))
        let weight = try #require(face.variationAxes.first { $0.tag == "wght" })
        #expect(weight.minimum == 100 && weight.defaultValue == 400 && weight.maximum == 900)
        // The same face from memory.
        let data = try Data(contentsOf: URL(fileURLWithPath: Self.inter))
        #expect(try HarfBuzzFace(data: data).glyphCount == face.glyphCount)

        #expect(throws: HarfBuzzError.unreadableFile("/nonexistent.ttf")) { try HarfBuzzFace(path: "/nonexistent.ttf") }
        #expect(throws: HarfBuzzError.invalidFont) { try HarfBuzzFace(data: Data("not a font".utf8)) }
        #expect(throws: HarfBuzzError.invalidFont) { try HarfBuzzFace(path: Self.inter, index: 1) }
        #expect(throws: HarfBuzzError.invalidSize) { try HarfBuzzFont(face: face, size: 0) }
        #expect(throws: HarfBuzzError.invalidTag("weight")) { try HarfBuzzFont(face: face, variations: ["weight": 700]) }
        #expect(!HarfBuzz.version.isEmpty)
    }

    @Test func looksUpGlyphs() throws {
        let font = try font()
        let a = try #require(font.glyph(for: "A"))
        #expect(font.glyphName(for: a) == "A")
        #expect(font.glyph(for: "\u{10FFFD}") == nil)
        #expect(font.horizontalAdvance(of: a) > 15 && font.horizontalAdvance(of: a) < 30)
        let extents = try #require(font.extents(of: a))
        // A capital sits on the baseline and rises about the cap height.
        #expect(abs(extents.yBearing + extents.height) < 0.5 && extents.yBearing > 20 && extents.width > 15)
    }

    @Test func shapesWithKerning() throws {
        let font = try font()
        let pair = font.shape("AV")
        #expect(pair.glyphs.count == 2 && pair.direction == .leftToRight && pair.script.code == "Latn")
        #expect(pair.glyphs.map(\.cluster) == [0, 1])
        let a = try #require(font.glyph(for: "A"))
        // OpenType kerning pulls V toward A; turned off, the advances are the plain ones.
        #expect(pair.glyphs[0].glyph == a && pair.glyphs[0].xAdvance < font.horizontalAdvance(of: a) - 0.5)
        let unkerned = font.shape("AV", features: [try #require(Feature("-kern"))])
        #expect(unkerned.glyphs[0].xAdvance == font.horizontalAdvance(of: a))
        #expect(unkerned.advance > pair.advance)
    }

    @Test func reportsClustersAsUTF8Offsets() throws {
        let font = try font()
        // "é" is two UTF-8 bytes; a decomposed "e" plus combining acute stays one cluster.
        #expect(font.shape("aéb").glyphs.map(\.cluster) == [0, 1, 3])
        let marked = font.shape("e\u{301}b").glyphs
        #expect(marked.first?.cluster == 0 && marked.last?.cluster == 3)
        #expect(font.shape("").glyphs.isEmpty)
    }

    @Test func shapesUTF16() throws {
        let font = try font()
        // The emoji is two UTF-16 units and "é" one, so "b" is at 3 and "c" at 4.
        #expect(font.shape(utf16: Array("😀ébc".utf16)).glyphs.map(\.cluster) == [0, 2, 3, 4])
        let text = Array("Hello, AV!".utf16)
        let whole = font.shape(utf16: text)
        #expect(whole == font.shape("Hello, AV!"))
        // Part of a text keeps the whole text's offsets, for clusters and for features.
        let pair = font.shape(utf16: text, range: 7 ..< 9)
        #expect(pair.glyphs == Array(whole.glyphs[7 ..< 9]))
        let unkerned = font.shape(utf16: text, range: 7 ..< 9, features: [try #require(Feature("kern[7:9]=0"))])
        #expect(unkerned.advance > pair.advance)
        #expect(font.shape(utf16: text, range: 7 ..< 9, features: [try #require(Feature("kern[0:2]=0"))]) == pair)
        #expect(font.shape(utf16: []).glyphs.isEmpty && font.shape(utf16: text, range: 3 ..< 3).glyphs.isEmpty)
    }

    @Test func joinsLettersAcrossARange() throws {
        let font = try HarfBuzzFont(face: HarfBuzzFace(path: Self.arabic), size: 32)
        let text = Array("ببب".utf16)
        // Right to left, so the last letter's glyph is first.
        let word = font.shape(utf16: text).glyphs
        #expect(Set(word.map(\.glyph)).count == 3 || word.count > 3)
        // The middle letter keeps its middle form when shaped within the word, and has its
        // isolated one on its own.
        let middle = font.shape(utf16: text, range: 1 ..< 2).glyphs
        #expect(!middle.isEmpty && middle.map(\.glyph) == word.filter { $0.cluster == 1 }.map(\.glyph))
        #expect(middle.map(\.glyph) != font.shape("ب").glyphs.map(\.glyph))
    }

    @Test func tracesMarksToTheirCharacters() throws {
        let font = try HarfBuzzFont(face: HarfBuzzFace(path: Self.arabic), size: 32)
        // Beh, fatha, beh: the fatha shares the first beh's cluster unless asked for its own.
        let text = Array("\u{628}\u{64E}\u{628}".utf16)
        #expect(Set(font.shape(utf16: text).glyphs.map(\.cluster)) == [0, 2])
        #expect(Set(font.shape(utf16: text, clusters: .monotoneCharacters).glyphs.map(\.cluster)) == [0, 1, 2])
        #expect(Set(font.shape(utf16: text, clusters: .characters).glyphs.map(\.cluster)) == [0, 1, 2])
    }

    @Test func removesDefaultIgnorables() throws {
        let font = try font()
        let text = Array("a\u{200B}b".utf16)
        #expect(font.shape(utf16: text).glyphs.count == 3)
        #expect(font.shape(utf16: text, removesDefaultIgnorables: true).glyphs.map(\.cluster) == [0, 2])
    }

    @Test func marksWhereBreakingChangesGlyphs() throws {
        let font = try font()
        // Kerning ties V to the A before it; nothing ties a letter to the space before it.
        let glyphs = font.shape("AV n").glyphs
        #expect(glyphs.map(\.isUnsafeToBreak) == [false, true, false, false])
    }

    @Test func findsLigatureCarets() throws {
        let font = try font()
        // A letter is no ligature, so it has none.
        #expect(font.ligatureCarets(of: try #require(font.glyph(for: "A"))).isEmpty)
    }

    @Test func ordersRightToLeftRunsVisually() throws {
        let font = try font()
        let reversed = font.shape("abc", direction: .rightToLeft)
        #expect(reversed.direction == .rightToLeft)
        #expect(reversed.glyphs.map(\.cluster) == [2, 1, 0])
        #expect(reversed.glyphs.first?.glyph == font.glyph(for: "c"))
        // Without a direction, Hebrew text is guessed to run right to left.
        let hebrew = font.shape("שלום")
        #expect(hebrew.direction == .rightToLeft && hebrew.script.code == "Hebr")
        #expect(try #require(Script("Arab")).direction == .rightToLeft && Script("Zzzz") == nil)
        #expect(Language("EN-us").tag == "en-us")
    }

    @Test func scalesAndVaries() throws {
        let small = try font(size: 20).shape("Hamburg").advance
        let large = try font(size: 40).shape("Hamburg").advance
        #expect(abs(large - 2 * small) < 0.1)
        // Without a size, positions are in font units.
        let units = try font(size: nil).shape("Hamburg").advance
        #expect(abs(units - small * 2048 / 20) < 2)
        let light = try font(variations: ["wght": 100]).shape("Hamburg").advance
        let black = try font(variations: ["wght": 900]).shape("Hamburg").advance
        #expect(black > light + 10)
    }

    @Test func parsesFeatures() throws {
        let off = try #require(Feature("-liga"))
        #expect(off.tag == "liga" && off.value == 0 && off.range == nil)
        #expect(Feature("ss01")?.value == 1 && Feature("aalt=2")?.value == 2)
        let ranged = try #require(Feature("kern[3:5]=0"))
        #expect(ranged.range == 3 ..< 5 && ranged.value == 0)
        #expect(ranged.description == "-kern[3:5]" && off.description == "-liga")
        #expect(Feature("") == nil && Feature("kern=x") == nil)
        #expect(throws: HarfBuzzError.invalidTag("toolong")) { try Feature(tag: "toolong") }
        #expect(try Feature(tag: "kern", value: 0) == Feature("-kern"))
    }

    @Test func closesOverSubstitutions() throws {
        let font = try font()
        let face = font.face
        let characters = "0123456789/fi ".unicodeScalars.compactMap { font.glyph(for: $0) }
        let closure = face.substitutionClosure(of: Set(characters))
        #expect(closure.isSuperset(of: characters) && closure.count > characters.count)
        // Whatever features shaping applies, it only uses glyphs in the closure.
        for features in [[], ["frac"], ["tnum", "zero"], ["ss01", "cv05", "case"]] {
            let shaped = font.shape("1/2 0 fi 10/3", features: features.compactMap { Feature($0) })
            #expect(shaped.glyphs.allSatisfy { closure.contains($0.glyph) })
        }
        #expect(face.substitutionClosure(of: []).isEmpty)
    }

    @Test func shapesFromSeveralThreads() async throws {
        let font = try font()
        let expected = font.shape("Concurrent shaping")
        let results = await withTaskGroup(of: ShapedText.self) { group in
            for _ in 0 ..< 16 { group.addTask { font.shape("Concurrent shaping") } }
            return await group.reduce(into: []) { $0.append($1) }
        }
        #expect(results.count == 16 && results.allSatisfy { $0 == expected })
    }
}
