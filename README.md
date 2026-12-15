# swift-harfbuzz

Swift wrapper for [HarfBuzz](https://harfbuzz.github.io), the OpenType text shaping engine, split into two targets:

- `CHarfBuzz`: system library target exposing the HarfBuzz headers (via `pkg-config` `harfbuzz`).
- `HarfBuzzSwift`: memory-safe wrappers for `hb_face_t` and `hb_font_t`, and shaping that returns Swift values.

Shaping turns text into positioned glyphs: it applies OpenType kerning (`GPOS`), ligatures and contextual forms, places marks over their bases, and orders right-to-left scripts such as Arabic and Hebrew. Pair it with a rasterizer such as [swift-freetype](https://github.com/PureSwift/swift-freetype) to draw the glyphs.

## Requirements

HarfBuzz must be installed: `brew install harfbuzz` on macOS, `apt install libharfbuzz-dev` on Linux. Tested with HarfBuzz 10.2 (Debian 13) and 15.0 (Homebrew).

## Usage

```swift
import HarfBuzzSwift

let face = try HarfBuzzFace(path: "/path/to/font.ttf")   // or HarfBuzzFace(data:), index: for .ttc
let font = try HarfBuzzFont(face: face, size: 48)          // positions in pixels at 48 px per em

let run = font.shape("Hello, AV!")
for glyph in run.glyphs {
    glyph.glyph        // glyph index in the font, for a rasterizer
    glyph.cluster      // UTF-8 offset of the first character it came from
    glyph.xAdvance     // pen movement, kerning included
    glyph.xOffset      // placement from the pen, as for marks
}
run.advance            // total width
```

Glyphs come back in visual order: for right-to-left text, the first character's glyph is last.
Direction, script and language are guessed from the text unless given:

```swift
let arabic = font.shape("مرحبا")                                     // .rightToLeft, script "Arab"
let turkish = font.shape("ı", language: Language("tr"))
let vertical = font.shape("縦書き", direction: .topToBottom)
```

To lay out a longer text, shape it as UTF-16, a range at a time. Letters at the ends of a range still join the text around it, and clusters are UTF-16 offsets into the whole text:

```swift
let text = Array("Hello, AV!".utf16)
let part = font.shape(utf16: text, range: 7 ..< 9)
part.glyphs[0].cluster           // 7
part.glyphs[1].isUnsafeToBreak   // true: breaking a line between A and V would lose their kerning
```

A base and its marks share a cluster; `clusters: .characters` traces each glyph to its own character. `removesDefaultIgnorables: true` leaves out the empty glyphs of zero-width characters.

`ligatureCarets(of:)` gives the places a caret goes inside a ligature, where the font has them.

OpenType features use the same syntax as CSS `font-feature-settings`:

```swift
font.shape("office", features: [Feature("-liga")!])     // no ligatures
font.shape("AV", features: [Feature("-kern")!])          // no kerning
font.shape("2/3", features: [Feature("frac")!, Feature("ss01=1")!])
try Feature(tag: "kern", value: 0, range: 3 ..< 5)        // part of the text only
```

Variable fonts take coordinates on their axes:

```swift
face.variationAxes                                         // tag, minimum, default, maximum
let bold = try HarfBuzzFont(face: face, size: 48, variations: ["wght": 700])
```

Glyph lookups without shaping:

```swift
font.glyph(for: "A")              // nominal glyph from the character map
font.glyphName(for: glyph)        // from the post or CFF table
font.horizontalAdvance(of: glyph) // before kerning
font.extents(of: glyph)           // outline box, y up
```

Without a size, positions are in font units (`face.unitsPerEm` per em).

To prepare glyphs before shaping, for example to rasterize an atlas, close a set of glyphs over
the font's substitutions: shaping text made of their characters only uses glyphs in the result,
whatever features are on.

```swift
let glyphs = Set("Hello, world".unicodeScalars.compactMap { font.glyph(for: $0) })
face.substitutionClosure(of: glyphs)    // adds ligatures, alternates, small capitals...
```

## Threading

Faces and fonts are configured when they are made and are immutable afterwards, as HarfBuzz's own objects are once in use, so both are `Sendable` and can shape text from several threads at once. Each `shape` call uses its own buffer.

## Testing

```sh
swift test --sanitize=address --disable-xctest
```

The tests use Inter and a subset of Noto Sans Arabic (SIL Open Font License, see `Inter-OFL.txt` and `NotoSansArabic-OFL.txt` in `Tests/HarfBuzzSwiftTests/Resources`).
