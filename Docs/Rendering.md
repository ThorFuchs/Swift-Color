# Paint rendering: rules, tolerances and checks

## Sampling rules (the reference for every adapter)

- **Gradient ramp** (`GradientPreset.sample(at:)`): position clamped to 0…1;
  encoded sRGB with premultiplied alpha; at a repeated position the last
  authored stop wins; channels clamped to 0…1.
- **Gradient geometry** (`color(atX:y:in:)`): the point is normalized to the
  shape's box (as SVG `objectBoundingBox`). Linear: projection onto start→end.
  Radial: distance from the centre between the two radii (an ellipse on a
  non-square box). Angular: 0° points right, angles grow clockwise (y down);
  the exact centre takes stop 0. Spread `pad`.
- **Mesh preview** (`ResolvedMesh.previewColor(at:)`): each of the four
  cells is split along its NW–SE diagonal into two straight triangles;
  barycentric weights; premultiplied encoded sRGB; outside the box the
  background. `smoothsColors` is not honoured by this preview; no portable
  patch interpolation is fixed yet (`renderer-profile-pending`).
- **Tiles** (`TilePattern.channel(atX:y:fill:)`): origin = anchor + phase ×
  cell along the page axes; the cell rotates clockwise around it; the cell
  is half-open and repeats by integer translation; shapes are closed, later
  operations win, polygons use even-odd. Shapes that cross the cell edge
  continue in the neighbouring cells, so every pattern is seamless.
- **Colour management**: catalogue values are sRGB. A `ColorValue` in another
  space is converted only through `rgbColor(mapping:)`; without a mapping an
  out-of-gamut value throws `GamutError`. Gradient presets refuse stops outside
  sRGB because they interpolate in encoded sRGB. SVG and tile output refuse
  out-of-gamut colours instead of clipping.

## Equivalence with Swift-Graphics-Design

`PresetTests` and `TileSamplingTests` compare with values from the donor code
(see [Catalogue.md](Catalogue.md#reference-fixtures)). Tolerance: **none**,
except 1e-12 for the spatial gradient samples: radial and angular positions go
through `hypot` and `atan2`, whose last bit differs between libm
implementations (the fixture was made with glibc; Darwin differs by one ulp).
The same formulas run in the same order, and on Linux every compared `Double`
is bit-identical: 12 × 101 ramp samples, 12 × 35 spatial samples, 4 × 441 mesh
preview samples, 4 seeded meshes, and 58 × 4 × 200 = 46,400 tile samples
through `TileFill.fromCellPhase`. `ColorGradient` (ColorKit) agrees with the
preset sampler within 1e-9 after its XYZ round trip.

## Render check in Chromium

`Clients/2-Paint` writes every paint once as SVG or CSS and once as a raster
from the portable sampler; `Scripts/render-check.cjs` draws the markup in
Chromium (Playwright 1.66.1) and compares pixels. CI runs it in the `render`
job.

| Group | Cases | Tolerance | Result (Chromium, Dec 2026) |
|---|---|---|---|
| SVG gradients (11, all but angular) | 11 | 3/255 per channel, all pixels | 100 % |
| CSS gradients (12; angular on an 80 × 80 square) | 12 | 3/255 | 100 % |
| Tiles, no offset, cell 16 × 12 | 58 | 32/255 vs. 4 × 4 supersampled reference | ≥ 97.7 % of all pixels, ≥ 99.7 % away from edges |
| Tiles, sub-pixel anchor and phase | 58 | same | ≥ 93.6 %, ≥ 99.7 % away from edges |
| Tiles, 90° and phase | 58 | same | ≥ 97.5 %, ≥ 99.7 % away from edges |
| Tiles, 30° rotation, phase and anchor | 58 | same | ≥ 86.9 %, ≥ 99.9 % away from edges |

Tiles are drawn at 4× (a 64 px box on 256 px) and compared against an
anti-aliased reference (`supersampling: 4`). Differences sit on shape edges:
Chromium blurs a pattern tile that is not pixel-aligned. A wrong offset,
rotation or seam would move whole shapes and fail the away-from-edges
criterion. One pattern, `TIL-0047`, has shapes that share an edge exactly;
Chromium leaves a faint seam there (conflation artifact), which is why the
away-from-edges threshold for tiles is 99.5 %.

## Known gaps

- Mesh gradients have no portable patch interpolation. SwiftUI `MeshGradient`
  draws its own patches; SVG and CSS need the raster fallback.
- Angular gradients in CSS and SwiftUI measure angles in the drawn box, not the
  normalized box: exact on squares only. SVG has no conic gradient.
- CSS linear gradients are exact for full axes and full diagonals only; other
  start/end points throw `unsupported` and should use SVG.
- SVG colours are written as 8-bit hex (±0.5/255). SVG interpolates opacity
  separately; where neighbouring stops differ in alpha, `straightAlphaStops`
  inserts 16 intermediate stops (none of the bundled presets needs this).
- Typst output is not part of Swift-Color; Swift-Styles draws tiles in Typst
  and takes the fallback for rotated tiles.
