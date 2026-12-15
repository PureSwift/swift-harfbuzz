import CHarfBuzz

/// An owned `hb_font_t`: a face at a size, with optional variation settings, ready to shape text.
///
/// The font is configured when it is made and doesn't change afterwards, so, like HarfBuzz's
/// own fonts, it can shape text from several threads at once.
public final class HarfBuzzFont: @unchecked Sendable {

    let pointer: OpaquePointer

    public let face: HarfBuzzFace

    /// The em size positions are measured against: in pixels if a size was given, otherwise in
    /// font units (``HarfBuzzFace/unitsPerEm``).
    public let size: Float

    /// Positions come from HarfBuzz in 26.6 fixed point at a pixel size, or in font units.
    private let unitsPerPixel: Float

    /// Makes a font from a face.
    ///
    /// - Parameters:
    ///   - size: The em size in pixels; positions are reported in pixels at this size. Without
    ///     it, positions are in font units.
    ///   - variations: Coordinates on a variable font's axes, such as `["wght": 700]`. Axes
    ///     left out keep their defaults, and values are clamped to each axis's range.
    public init(face: HarfBuzzFace, size: Float? = nil, variations: [String: Float] = [:]) throws {
        if let size {
            guard size > 0, size.isFinite, size * 64 < Float(Int32.max) else { throw HarfBuzzError.invalidSize }
        }
        let settings = try variations.sorted { $0.key < $1.key }.map { tag, value in
            hb_variation_t(tag: try Tag.value(tag), value: value)
        }
        guard let font = hb_font_create(face.pointer) else { throw HarfBuzzError.invalidFont }
        if let size {
            let scale = Int32((size * 64).rounded())
            hb_font_set_scale(font, scale, scale)
            unitsPerPixel = 64
            self.size = size
        } else {
            unitsPerPixel = 1
            self.size = Float(face.unitsPerEm)
        }
        if !settings.isEmpty {
            hb_font_set_variations(font, settings, UInt32(settings.count))
        }
        hb_font_make_immutable(font)
        self.pointer = font
        self.face = face
    }

    deinit {
        hb_font_destroy(pointer)
    }

    /// The glyph the font's character map gives a character, or `nil` if it has none.
    public func glyph(for scalar: Unicode.Scalar) -> UInt32? {
        var glyph: hb_codepoint_t = 0
        return hb_font_get_nominal_glyph(pointer, scalar.value, &glyph) != 0 ? glyph : nil
    }

    /// A glyph's name from the font's `post` or `CFF` table, if it has one.
    public func glyphName(for glyph: UInt32) -> String? {
        var buffer = [CChar](repeating: 0, count: 128)
        guard hb_font_get_glyph_name(pointer, glyph, &buffer, UInt32(buffer.count)) != 0 else { return nil }
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// A glyph's horizontal advance without shaping, before kerning or other adjustments.
    public func horizontalAdvance(of glyph: UInt32) -> Float {
        Float(hb_font_get_glyph_h_advance(pointer, glyph)) / unitsPerPixel
    }

    /// The box around a glyph's outline, relative to its origin with y up, or `nil` for a glyph
    /// the font has no outline data for.
    public func extents(of glyph: UInt32) -> GlyphExtents? {
        var extents = hb_glyph_extents_t()
        guard hb_font_get_glyph_extents(pointer, glyph, &extents) != 0 else { return nil }
        return GlyphExtents(xBearing: Float(extents.x_bearing) / unitsPerPixel,
                            yBearing: Float(extents.y_bearing) / unitsPerPixel,
                            width: Float(extents.width) / unitsPerPixel,
                            height: Float(extents.height) / unitsPerPixel)
    }

    /// Where a caret goes inside a ligature, between the characters it stands for, as the font's
    /// `GDEF` table gives them: distances from the glyph's origin, along the direction of the text.
    /// Empty for a glyph the font gives none for, even if it is a ligature.
    public func ligatureCarets(of glyph: UInt32, direction: Direction = .leftToRight) -> [Float] {
        let total = hb_ot_layout_get_ligature_carets(pointer, direction.value, glyph, 0, nil, nil)
        guard total > 0 else { return [] }
        var count = total
        var carets = [hb_position_t](repeating: 0, count: Int(total))
        hb_ot_layout_get_ligature_carets(pointer, direction.value, glyph, 0, &count, &carets)
        return carets.prefix(Int(count)).map { Float($0) / unitsPerPixel }
    }

    /// Shapes a run of text: chooses glyphs, applying ligatures, contextual forms and other
    /// OpenType features, and positions them, applying kerning and mark placement.
    ///
    /// The run should share one direction, script and language; HarfBuzz guesses whichever of
    /// them is `nil` from the text. Glyphs come back in visual order, left to right for
    /// horizontal text, so right-to-left text has its first character last.
    ///
    /// - Parameter features: Features to turn on or off, such as `Feature("-liga")`; the
    ///   shaper's defaults apply otherwise.
    public func shape(_ text: String, features: [Feature] = [], direction: Direction? = nil,
                      script: Script? = nil, language: Language? = nil) -> ShapedText {
        // UTF-8 input makes clusters byte offsets into the text.
        let utf8 = Array(text.utf8CString.dropLast())
        return shape(features: features, direction: direction, script: script, language: language) { buffer in
            hb_buffer_add_utf8(buffer, utf8, Int32(utf8.count), 0, Int32(utf8.count))
        }
    }

    /// Shapes part of a longer text held as UTF-16.
    ///
    /// The text around `range` isn't shaped, but HarfBuzz sees it, so a letter that joins the one
    /// before or after the range takes the form it has in the whole text, as in Arabic. Clusters,
    /// and the ranges of `features`, are UTF-16 offsets into `text`, not into `range`.
    ///
    /// The range should share one direction, script and language, as in
    /// ``shape(_:features:direction:script:language:)``, and glyphs come back in visual order.
    ///
    /// - Parameters:
    ///   - range: The part to shape, which must lie within `text`; all of it by default.
    ///   - clusters: How finely glyphs are traced back to characters.
    ///   - removesDefaultIgnorables: Leaves out the glyphs of characters that show nothing, such as
    ///     zero-width spaces and joiners, which otherwise come back as spaces with no advance.
    public func shape(utf16 text: [UInt16], range: Range<Int>? = nil, features: [Feature] = [],
                      direction: Direction? = nil, script: Script? = nil, language: Language? = nil,
                      clusters: ClusterLevel = .graphemes, removesDefaultIgnorables: Bool = false) -> ShapedText {
        let range = range ?? text.indices
        precondition(range.lowerBound >= 0 && range.upperBound <= text.count, "The range is outside the text")
        return shape(features: features, direction: direction, script: script, language: language) { buffer in
            hb_buffer_set_cluster_level(buffer, clusters.value)
            if removesDefaultIgnorables {
                hb_buffer_set_flags(buffer, HB_BUFFER_FLAG_REMOVE_DEFAULT_IGNORABLES)
            }
            hb_buffer_add_utf16(buffer, text, Int32(text.count), UInt32(range.lowerBound), Int32(range.count))
        }
    }

    /// Shapes the text `add` puts in a buffer.
    private func shape(features: [Feature], direction: Direction?, script: Script?, language: Language?,
                       add: (OpaquePointer) -> Void) -> ShapedText {
        guard let buffer = hb_buffer_create() else { return ShapedText(glyphs: [], direction: .leftToRight, script: .common) }
        defer { hb_buffer_destroy(buffer) }
        add(buffer)
        if let direction { hb_buffer_set_direction(buffer, direction.value) }
        if let script { hb_buffer_set_script(buffer, script.value) }
        if let language { hb_buffer_set_language(buffer, language.value) }
        hb_buffer_guess_segment_properties(buffer)
        let settings = features.map(\.cValue)
        hb_shape(pointer, buffer, settings, UInt32(settings.count))

        var count: UInt32 = 0
        let infos = hb_buffer_get_glyph_infos(buffer, &count)
        let positions = hb_buffer_get_glyph_positions(buffer, &count)
        var glyphs: [ShapedGlyph] = []
        glyphs.reserveCapacity(Int(count))
        if let infos, let positions {
            for index in 0 ..< Int(count) {
                let position = positions[index]
                let flags = hb_glyph_info_get_glyph_flags(infos + index)
                glyphs.append(ShapedGlyph(
                    glyph: infos[index].codepoint,
                    cluster: Int(infos[index].cluster),
                    xAdvance: Float(position.x_advance) / unitsPerPixel,
                    yAdvance: Float(position.y_advance) / unitsPerPixel,
                    xOffset: Float(position.x_offset) / unitsPerPixel,
                    yOffset: Float(position.y_offset) / unitsPerPixel,
                    isUnsafeToBreak: flags.rawValue & HB_GLYPH_FLAG_UNSAFE_TO_BREAK.rawValue != 0))
            }
        }
        return ShapedText(glyphs: glyphs, direction: Direction(hb_buffer_get_direction(buffer)),
                          script: Script(value: hb_buffer_get_script(buffer)))
    }
}

/// The box around a glyph's outline: from its origin, `xBearing` across and `yBearing` up to
/// the top-left corner; `height` is negative, as y runs up.
public struct GlyphExtents: Hashable, Sendable {
    public let xBearing: Float
    public let yBearing: Float
    public let width: Float
    public let height: Float
}
