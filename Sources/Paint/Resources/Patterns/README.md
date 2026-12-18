# Fill patterns

Fill patterns addressed by id through `Paint.pattern(id:…)`, `Paint.tile(_:)`
and the design tokens.

- `tile-catalog.rhoe-v2.json`: 58 tile patterns in 14 families (ids
  `TIL-0001`…`TIL-0058`, keys such as `dots.fine`). Original generated geometry
  from RHOE-Graphics `resources/tiles/catalog.candidate.v2.json` at commit
  b2240e2, byte for byte (sha256 `ac2f0f4f…be9c1`), as already carried into
  Swift-Graphics-Design. No third-party artwork.
- `tile-index.json`: display labels and the eight accessibility candidates,
  from Swift-Graphics-Design.

Do not edit the catalog in place; a changed geometry gets a new file and new ids.
