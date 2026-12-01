import CHarfBuzz

extension HarfBuzzFace {

    /// The glyphs given and every glyph the font's OpenType substitutions (`GSUB`) can turn
    /// them into, such as ligatures, contextual and stylistic alternates, and small capitals.
    ///
    /// Shaping text made of the starting glyphs' characters only produces glyphs in this set,
    /// whatever features are on, so it is the set to prepare, for example to rasterize into an
    /// atlas before shaping.
    public func substitutionClosure(of glyphs: Set<UInt32>) -> Set<UInt32> {
        let lookups = hb_set_create()
        let closure = hb_set_create()
        defer {
            hb_set_destroy(lookups)
            hb_set_destroy(closure)
        }
        // Every substitution lookup of every script, language and feature.
        if let gsub = try? Tag.value("GSUB") {
            hb_ot_layout_collect_lookups(pointer, gsub, nil, nil, nil, lookups)
        }
        for glyph in glyphs { hb_set_add(closure, glyph) }
        hb_ot_layout_lookups_substitute_closure(pointer, lookups, closure)
        var result = Set<UInt32>()
        // `HB_SET_VALUE_INVALID`, a macro Swift doesn't import, starts and ends iteration.
        var glyph = UInt32.max
        while hb_set_next(closure, &glyph) != 0 {
            result.insert(glyph)
        }
        return result
    }
}
