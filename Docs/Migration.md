# Migration notes

## From Swift-Graphics-Design (`GraphicsDesign`)

| Graphics-Design | Swift-Color 0.2.0 |
|---|---|
| `DesignCatalog.bundled().color(path)` for `color.named.*`, `color.ramp.*` | `ColorCatalog.bundled().value(path)` (`ColorValue`; `.srgb` is the exact `RGBColor`) |
| `DesignCatalog.namedColor(_:)` | `ColorCatalog.named(_:)` |
| `DesignCatalog.namedColorNames`, `rampFamilies` | `namedColorNames` (source order, not sorted), `ramps.map(\.hue)` |
| `SRGBColor` (`components`, `alpha`, `hexRGB`) | `ColorValue` (`components`, `alpha`, `hex()` in lower case) |
| `DesignCatalog.palette(_:count:)`, `DesignError.paletteOverflow` | `PaletteCatalog.bundled().palette(_:).values(count:in:)`, `PaletteError.overflow` |
| `PaintCatalog.gradient(_:)`, `GradientPreset.sample(at:)` | `PaintPresets.bundled().gradient(_:)`, same `sample(at:)` (returns `RGBColor`) |
| `GradientPreset.color(at:in:)` with `PaintFrame` | `color(atX:y:in:)` with `PaintFrame(x:y:width:height:)` |
| `PaintCatalog.mesh(_:)`, `MeshGrid` | `PaintPresets.mesh(_:)` (`MeshPreset`), `resolved(in:background:)` → `ResolvedMesh` |
| `MeshGrid.triangulatedPreview(at:)` | `ResolvedMesh.previewColor(at:)` |
| `PaintCatalog.seededMesh(seed:palette:centerJitter:background:)` | `PaintPresets.seededMesh(seed:palette:centerJitter:background:catalog:)` |
| `PaintCatalog.tile(_:)`, `TilePreset` | `TileCatalog.bundled().pattern(_:)`, `TilePattern` (same ids and keys) |
| `TileBinding` + `resolve(tile:)` (`phaseCycles`, cell frame) | `TileFill.fromCellPhase(…)`; then `TilePattern.channel(atX:y:fill:)` |
| `PaintRequest`, `ResolvedPaintRequest`, `DrawingStyle`, `SketchGeometry` | stay in the style layer (not in Swift-Color) |

Behavioural notes:

- `color.semantic.*` is not in the catalogue. Resolve it in Swift-Styles and
  pass the value (`MeshPreset.resolved(in:background:)`).
- Values are identical bit for bit; only `hex()` is lower case.
- `ColorCatalog` keeps document order. Sort yourself where you relied on
  `namedColorNames` being sorted.

## Swift-Styles

- Feed the catalogue into the foundation resolver:

  ```swift
  let colors = try JSONValue(data: ColorCatalog.bundledDTCGData())
  let theme = try DTCGResolver.foundation(colors: colors).resolveStrict()   // 414 paths
  ```

  `Clients/3-StylesFoundation` checks this against Swift-Styles `be20200`:
  all 414 original paths and values, the ten aliases, `typography.code` at
  14 px, a strict failure when a referenced colour is removed, and the 75-token
  scale without colours.
- Swift-Styles' `TilePlacement.fromRhoe(anchorX:…:rotation:)` computes the
  same conversion as `TileFill.fromCellPhase`. It can delegate to it; results
  are identical.
- The existing API is unchanged. Swift-Styles at `be20200` builds and passes
  its whole test suite (165 tests on Linux) with this version.
- Swift-Styles requires `from: "0.1.0"`, so it picks up 0.2.0 as soon as it is
  tagged.

## Existing Swift-Color users

Nothing to change. `Paint` keeps its four cases, `TileCatalog`, `TileFill`
and the SVG writer are unchanged. New API is additive.
