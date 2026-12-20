# Property drawing format (schemaVersion 2; version 1 still accepted)

Stored in `property_drawings.data` (jsonb). Validated by `backend/src/drawings/drawing-geometry.ts`; the Flutter editor uses the same format.

```json
{
  "schemaVersion": 1,
  "unit": "FT",                          // FT | M  (unit of all measured lengths)
  "points":   [{ "id": "p1", "x": 0, "y": 0 }],                          // canvas coordinates (layout only)
  "segments": [{ "id": "s1", "a": "p1", "b": "p2", "length": 40, "label": "Front" }],  // length = measured, optional
  "shapes":   [{ "id": "b1", "kind": "boundary", "pointIds": ["p1","p2","p3","p4"], "closed": true,
                 "label": "Plot", "manualArea": null }],                  // kind: boundary | room | section
  "annotations": [{ "id": "n1", "x": 10, "y": 10, "text": "North" }],
  "scale": { "referenceSegmentId": "s1", "pixelsPerUnit": 2.5 }         // optional
}
```

Rules:

- IDs: `[A-Za-z0-9_-]{1,40}`, unique across the document. Limits: 2000 points, 4000 segments, 200 shapes, 500 annotations, 2 MB.
- Segments must join two different existing points; shapes need ≥ 3 existing points.
- **Physical area is never inferred from pixels.** Per shape, in order:
  1. `manualArea` (entered by the engineer) → source `manual`;
  2. closed shape + validated `scale` → shoelace area ÷ pixelsPerUnit² → source `scale`;
  3. triangle whose three edges all have measured lengths → Heron's formula → source `measured_edges`;
  4. otherwise `null` (not computable).
- A scale is accepted only if `pixelsPerUnit` matches the reference segment (canvas length ÷ measured length) within 1%.
- `totalArea` on the row = sum of all `boundary` shapes, and only when every boundary area is known; unit `SQFT` for FT, `SQM` for M.
- PNG exports are uploaded as attachments with `category=DRAWING_EXPORT` and `drawingId`, which sets `previewFileId`.

## Version 2 additions

Version 2 is a superset of version 1. The server and app read both; `migrateDrawing()` upgrades a v1 document losslessly (it adds `schemaVersion: 2` and an empty `symbols` list). New saves from app ≥ 1.2 use v2.

```json
{
  "schemaVersion": 2,
  "segments": [{ "id": "s1", "a": "p1", "b": "p2", "length": 40, "style": "dashed", "labelOffset": { "dx": 0, "dy": -12 } }],
  "shapes": [{ "id": "r1", "kind": "room", "pointIds": ["p1","p2","p3"], "closed": true,
               "material": "tiles", "pattern": "grid", "fillColor": "#E2E8F0", "fillOpacity": 0.5,
               "borderColor": "#0F172A", "borderWidth": 2, "lineStyle": "solid", "labelOffset": null }],
  "annotations": [{ "id": "n1", "x": 10, "y": 10, "text": "Kitchen", "fontSize": 14, "color": "#0F172A" }],
  "symbols": [{ "id": "y1", "type": "door", "x": 120, "y": 40, "rotation": 90, "size": 36, "label": "D1" }],
  "display": { "lengthUnit": "FT_IN", "areaUnit": "CENT" }
}
```

- `material`, `pattern`, `lineStyle` and symbol `type` must be IDs from `backend/src/catalog/catalog.ts` (exported to `mobile/assets/catalog/catalog.json`). Unknown IDs are rejected.
- Colours are `#RRGGBB`; opacity is 0–1; border width is 0–20. Up to 500 symbols, rotation ±3600°, size 0–10000 canvas units, label ≤ 60 characters.
- `display` changes how lengths and areas are **shown** (FT, FT_IN, IN, M; SQFT, SQM, CENT, ACRE). Stored lengths stay in `unit`, so switching the display never changes measured values.
- Label offsets only move labels on screen.
- **Area rules are unchanged:** styling, symbols and display units never contribute to area, and nothing is derived from screen pixels without a validated scale.
- **Versioning:** a save whose `schemaVersion` is lower than the stored drawing's is rejected with `409 DRAWING_SCHEMA_NEWER`, so an older app cannot strip v2 content.
- **SVG export** (`backend/src/reports/drawing-svg.ts`) is generated only from validated values. Text is XML-escaped and there are no scripts, event attributes, external references or `foreignObject`. Patterns are clipped to their shape.
