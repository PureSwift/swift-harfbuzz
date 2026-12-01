import CHarfBuzz
import Foundation

/// An owned `hb_face_t`: one face of a font file or collection.
///
/// HarfBuzz faces are immutable once made and safe to use from several threads, so a face can
/// be shared freely. Make ``HarfBuzzFont``s from it to shape text.
public final class HarfBuzzFace: @unchecked Sendable {

    let pointer: OpaquePointer

    /// The face's index within its file; `0` for single-face files.
    public let index: Int

    /// Opens a face of a font file.
    ///
    /// - Parameter index: The face within a font collection (`.ttc`); `0` for single-face files.
    public convenience init(path: String, index: Int = 0) throws {
        guard let blob = hb_blob_create_from_file_or_fail(path) else {
            throw HarfBuzzError.unreadableFile(path)
        }
        defer { hb_blob_destroy(blob) }
        try self.init(blob: blob, index: index)
    }

    /// Opens a face of in-memory font data, which is copied.
    public convenience init(data: Data, index: Int = 0) throws {
        let blob = data.withUnsafeBytes { bytes in
            hb_blob_create(bytes.baseAddress?.assumingMemoryBound(to: CChar.self), UInt32(bytes.count),
                HB_MEMORY_MODE_DUPLICATE, nil, nil)
        }
        defer { hb_blob_destroy(blob) }
        try self.init(blob: blob, index: index)
    }

    private init(blob: OpaquePointer?, index: Int) throws {
        guard index >= 0, index < Int(hb_face_count(blob)), let face = hb_face_create(blob, UInt32(index)),
              hb_face_get_glyph_count(face) > 0 else {
            throw HarfBuzzError.invalidFont
        }
        self.pointer = face
        self.index = index
    }

    deinit {
        hb_face_destroy(pointer)
    }

    /// The number of faces in a font file: more than one for a collection (`.ttc`), `0` if it
    /// isn't a font.
    public static func faceCount(path: String) throws -> Int {
        guard let blob = hb_blob_create_from_file_or_fail(path) else {
            throw HarfBuzzError.unreadableFile(path)
        }
        defer { hb_blob_destroy(blob) }
        return Int(hb_face_count(blob))
    }

    /// The size of the em square in font units.
    public var unitsPerEm: Int {
        Int(hb_face_get_upem(pointer))
    }

    public var glyphCount: Int {
        Int(hb_face_get_glyph_count(pointer))
    }

    /// The variation axes of a variable font, such as `wght`; empty for other fonts.
    public var variationAxes: [VariationAxis] {
        var count = hb_ot_var_get_axis_count(pointer)
        guard count > 0 else { return [] }
        var axes = [hb_ot_var_axis_info_t](repeating: hb_ot_var_axis_info_t(), count: Int(count))
        hb_ot_var_get_axis_infos(pointer, 0, &count, &axes)
        return axes.prefix(Int(count)).map {
            VariationAxis(tag: Tag.string($0.tag), minimum: $0.min_value, defaultValue: $0.default_value,
                          maximum: $0.max_value)
        }
    }
}

/// An axis a variable font varies along, such as weight (`wght`) or width (`wdth`).
public struct VariationAxis: Hashable, Sendable {
    public let tag: String
    public let minimum: Float
    public let defaultValue: Float
    public let maximum: Float
}

/// Four-character OpenType tags, such as `kern` or `wght`.
enum Tag {

    static func value(_ string: String) throws -> hb_tag_t {
        let scalars = Array(string.unicodeScalars)
        guard (1 ... 4).contains(scalars.count), scalars.allSatisfy({ (0x20 ... 0x7E).contains($0.value) }) else {
            throw HarfBuzzError.invalidTag(string)
        }
        // Shorter tags are padded with spaces, as HarfBuzz pads them.
        let padded = scalars + Array(repeating: " ", count: 4 - scalars.count)
        return padded.reduce(0) { $0 << 8 | hb_tag_t($1.value) }
    }

    static func string(_ tag: hb_tag_t) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8((tag >> $0) & 0xFF) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
