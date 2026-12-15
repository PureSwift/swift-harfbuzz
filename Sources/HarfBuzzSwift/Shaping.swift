import CHarfBuzz

/// The glyphs of a shaped run, in visual order, and the properties it was shaped with.
public struct ShapedText: Hashable, Sendable {

    public let glyphs: [ShapedGlyph]

    /// The direction the run was shaped in, as given or guessed from the text.
    public let direction: Direction

    /// The script the run was shaped as, as given or guessed from the text.
    public let script: Script

    /// The total advance of the run: its width for horizontal text.
    public var advance: Float {
        direction.isHorizontal ? glyphs.reduce(0) { $0 + $1.xAdvance } : glyphs.reduce(0) { $0 + $1.yAdvance }
    }
}

/// A glyph placed by shaping. Advances move the pen to the next glyph; offsets move this glyph
/// from the pen without moving the pen, as marks are placed over their bases.
public struct ShapedGlyph: Hashable, Sendable {

    /// The glyph's index in the font (not a character).
    public let glyph: UInt32

    /// The offset in the text of the first character this glyph came from: in UTF-8 for text
    /// shaped from a `String`, in UTF-16 for text shaped from UTF-16. Glyphs from one cluster,
    /// such as a ligature or a base with its marks, share it.
    public let cluster: Int

    public let xAdvance: Float
    public let yAdvance: Float
    public let xOffset: Float
    public let yOffset: Float

    /// Whether breaking the text before this glyph's cluster would change the glyphs on either
    /// side, as inside an Arabic word or a kerned pair. A line broken there needs both sides
    /// shaped again; elsewhere the glyphs can be split as they are.
    public let isUnsafeToBreak: Bool
}

/// How finely shaping traces glyphs back to characters, in ``ShapedGlyph/cluster``.
public enum ClusterLevel: Hashable, Sendable {

    /// A base and its marks share a cluster, and clusters never go backward along the text's
    /// direction, so a cluster's glyphs are together.
    case graphemes

    /// A mark has a cluster of its own, and clusters never go backward.
    case monotoneCharacters

    /// Each glyph has the cluster of the first character it was made from, even where shaping
    /// moved it, as a Devanagari vowel sign goes before its consonant. Clusters can go backward.
    case characters

    var value: hb_buffer_cluster_level_t {
        switch self {
        case .graphemes: HB_BUFFER_CLUSTER_LEVEL_MONOTONE_GRAPHEMES
        case .monotoneCharacters: HB_BUFFER_CLUSTER_LEVEL_MONOTONE_CHARACTERS
        case .characters: HB_BUFFER_CLUSTER_LEVEL_CHARACTERS
        }
    }
}

/// The direction text runs in.
public enum Direction: Hashable, Sendable {
    case leftToRight
    case rightToLeft
    case topToBottom
    case bottomToTop

    var value: hb_direction_t {
        switch self {
        case .leftToRight: HB_DIRECTION_LTR
        case .rightToLeft: HB_DIRECTION_RTL
        case .topToBottom: HB_DIRECTION_TTB
        case .bottomToTop: HB_DIRECTION_BTT
        }
    }

    init(_ value: hb_direction_t) {
        switch value {
        case HB_DIRECTION_RTL: self = .rightToLeft
        case HB_DIRECTION_TTB: self = .topToBottom
        case HB_DIRECTION_BTT: self = .bottomToTop
        default: self = .leftToRight
        }
    }

    public var isHorizontal: Bool {
        self == .leftToRight || self == .rightToLeft
    }
}

/// A writing system, by its ISO 15924 code, such as `Latn`, `Arab` or `Deva`.
public struct Script: Hashable, Sendable, CustomStringConvertible {

    let value: hb_script_t

    init(value: hb_script_t) {
        self.value = value
    }

    /// The script with an ISO 15924 code, matched without case, or `nil` for a code HarfBuzz
    /// doesn't know.
    public init?(_ code: String) {
        let value = hb_script_from_string(code, Int32(code.utf8.count))
        guard value != HB_SCRIPT_INVALID, value != HB_SCRIPT_UNKNOWN else { return nil }
        self.value = value
    }

    /// Characters shared by several scripts, such as digits and punctuation.
    public static let common = Script(value: HB_SCRIPT_COMMON)

    /// The ISO 15924 code, such as `Latn`.
    public var code: String {
        Tag.string(hb_script_to_iso15924_tag(value))
    }

    /// The direction the script is written in, such as right to left for Arabic.
    public var direction: Direction {
        Direction(hb_script_get_horizontal_direction(value))
    }

    public var description: String { code }
}

/// A language, by its BCP 47 tag, such as `en`, `tr` or `sr-Latn`. Some fonts draw certain
/// characters differently for a language, as Turkish dots its capital I.
public struct Language: Hashable, Sendable, CustomStringConvertible {

    /// The tag as HarfBuzz normalizes it, in lowercase.
    public let tag: String

    public init(_ tag: String) {
        let language = hb_language_from_string(tag, Int32(tag.utf8.count))
        self.tag = hb_language_to_string(language).map { String(cString: $0) } ?? tag.lowercased()
    }

    var value: hb_language_t? {
        hb_language_from_string(tag, Int32(tag.utf8.count))
    }

    public var description: String { tag }
}

/// An OpenType feature to turn on or off while shaping, such as kerning (`kern`), standard
/// ligatures (`liga`) or a stylistic set (`ss01`).
public struct Feature: Hashable, Sendable, CustomStringConvertible {

    public let tag: String

    /// `0` turns the feature off and `1` on; features with alternates, such as `salt`, take
    /// the alternate's number.
    public let value: UInt32

    /// The range of the text it applies to, in the offsets clusters have; the whole run by default.
    public let range: Range<Int>?

    // `HB_FEATURE_GLOBAL_START` and `HB_FEATURE_GLOBAL_END`, macros Swift doesn't import.
    static let globalStart: UInt32 = 0
    static let globalEnd = UInt32.max

    public init(tag: String, value: UInt32 = 1, range: Range<Int>? = nil) throws {
        _ = try Tag.value(tag)
        self.tag = tag
        self.value = value
        self.range = range
    }

    /// Parses HarfBuzz's feature syntax, as CSS's `font-feature-settings` writes it: `kern`,
    /// `-liga`, `ss01=1`, `aalt=2` or `kern[3:5]=0`. Returns `nil` if it doesn't parse.
    public init?(_ description: String) {
        var feature = hb_feature_t()
        guard hb_feature_from_string(description, Int32(description.utf8.count), &feature) != 0 else { return nil }
        tag = Tag.string(feature.tag).trimmingSpaces
        value = feature.value
        let whole = feature.start == Feature.globalStart && feature.end == Feature.globalEnd
        range = whole ? nil : Int(feature.start) ..< Int(min(feature.end, UInt32(Int32.max)))
    }

    var cValue: hb_feature_t {
        hb_feature_t(tag: (try? Tag.value(tag)) ?? 0, value: value,
                     start: range.map { UInt32($0.lowerBound) } ?? Feature.globalStart,
                     end: range.map { UInt32($0.upperBound) } ?? Feature.globalEnd)
    }

    public var description: String {
        var buffer = [CChar](repeating: 0, count: 128)
        var feature = cValue
        hb_feature_to_string(&feature, &buffer, UInt32(buffer.count))
        return String(decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

/// The version of the HarfBuzz library linked at run time.
public enum HarfBuzz {
    public static var version: String {
        String(cString: hb_version_string())
    }
}

extension String {
    var trimmingSpaces: String {
        String(self.reversed().drop { $0 == " " }.reversed())
    }
}
