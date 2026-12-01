/// Why a HarfBuzz object couldn't be made.
public enum HarfBuzzError: Error, Hashable, Sendable {
    /// The font file doesn't exist or can't be read.
    case unreadableFile(String)
    /// The data isn't a font HarfBuzz can use, or the face index is past the end of a collection.
    case invalidFont
    /// A size that isn't positive and finite.
    case invalidSize
    /// A tag that isn't one to four printable ASCII characters.
    case invalidTag(String)
}
