# Swift-Color

The colour logic of the Swift diagram family.

- **`ColorKit`**: colour spaces and conversion, palettes, semantic colour
  logic and the colour tables.
- **`Paint`**: gradients and fill patterns (SVG), everything a shape can be
  filled with beyond one colour. It builds on `ColorKit`.

Colour specimens (colour wheels, swatches, palette sheets) are an engine of
their own and live in
[Swift-Color-Graphics](https://github.com/ThorFuchs/Swift-Color-Graphics),
which depends on this package. The semantic colour roles
(`color.accent`, `color.surface`, …) live in
[Swift-DesignTokens](https://github.com/ThorFuchs/Swift-DesignTokens), which
refers to colours and patterns here.

## Place in the dependency graph

```
Swift-Fonts ─→ Swift-Typography ─┐
               Swift-Color ──────┴→ Swift-DesignTokens → Swift-DiagramKit → engines → Swift-Diagrams
```

Swift-Color depends on nothing.

## Status

Scaffold: `RGBColor` and `Paint` (colour, linear gradient, pattern by id).
