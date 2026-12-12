# Spike 6011: a cute dress remade in SolidCraft, with lazy-unwrapped UVs

Goal: rebuild the look of MinionsArt's "Cute Dress" (Sketchfab, 2018-04-06,
3,572 faces, a 64 x 64 texture, "Lazy Unwrapping") as an original Garrison
garment: parts lofted in SolidCraft, UVs set by a rule instead of unwrapping,
one original 64 x 64 texture, baked to glTF. The MinionsArt model is a
reference to study, not an input: its files are not used.

## What the reference shows

Studied from the Sketchfab Model Inspector (a screencast scrubbed with contact
sheets, 2026-12-11):

- Low poly, four-sided faces in regular rows and rings. The overskirt is about
  five rows from waist to hem; its hem ring zigzags in and out, so the pleats
  are geometry.
- Under it, a shorter and wider petticoat whose edge is a jagged polygon of
  about 16 points; over the hip, a short peplum with two points at the front.
- A bodice of about eight rings with a scoop neckline and a button placket
  (four buttons); puffed short sleeves with a cuff band; bows at the collar and
  cuffs (two loops and two tails each).
- UVs: every island is a tall strip almost zero wide, in a few narrow columns
  of the texture. A part's faces sit on one column (its colour) and run down
  it (its gradient); the skirt's hem crosses the column's striped rows, which
  gives the hem bands.

## Method

| Part | SolidCraft |
| --- | --- |
| Overskirt | `surface.loft` from a waist polygon to a pleated hem star |
| Petticoat | `surface.loft` from a ring to a jagged star |
| Peplum | `surface.loft` from a ring to a polygon pointed at the front |
| Bodice | `surface.loft` of elliptical polygon sections |
| Sleeves | `surface.loft` of a puff profile's rings; a torus cuff |
| Buttons | `solid.sphere` |
| Bows | lofted loops and thin tails |

Sections are closed polylines (`sketch.line` with `closed: true`) on offset
planes, so the faces come out flat in rows without tessellation tuning. The
script runs headless: `solidcraft-cli run dress.json --out dress.obj`.

The UV rule, applied by the bake to each part's vertices:

- `u`: the centre of the part's colour column in the texture.
- `v`: the vertex's height along the part's axis, 0 at its top and 1 at its
  bottom; the overskirt's last rows cross the striped rows of its column.

The texture is ours: 64 x 64, one vertical gradient column a colour (navy,
blue, cream, white, gold, light blue), and stripe rows (navy, white, orange)
at the bottom of the skirt column.

Shading is our toon shader, MToon (the Godot-MToon-Shader of the
model-explorer addon, the one the stream avatar uses): the texture as
`_MainTex`, a shade colour a material, one white sun. The spike renders with
it in the desk's Godot as a checking tool; what draws glTF in the browser
client is open in `docs/tech-inventory.md`.

## Gate (written before the run)

Colour is held to the colour checker rule (the `toon-to-pbr-chart` method):
nothing is scored against the reference until the renderer passes the chart.

Level 1, the chart through MToon:

- [ ] Success: the 24 patches of the ColorChecker Classic (Lab D50, the
  Lab-consistent sRGB column of `colorchecker2005.csv`), each a 4 x 4 texture
  used as `_MainTex` and `_ShadeTexture` with `_Color` white and the dress's
  shade colour encoded with `linear_to_srgb()`, rendered lit (sun from the
  front) and shaded (sun from behind), one Godot process a configuration:
  CIEDE2000 mean at most 2 for both, against the patch (lit) and the patch
  times the shade factor in linear light (shade).
- [ ] Planted lane: the shade colour passed raw, not sRGB-encoded, must miss
  (the method measured mean dE00 5 to 10 for that mistake).

Level 2, the dress, only after level 1 passes:

- [ ] Success: rendered with MToon from the reference thumbnail's camera, the
  mean CIEDE2000 of each region (bodice, skirt, hem bands, sleeves, petticoat,
  bow) to the same region of the thumbnail is at most 10, and the dress has at
  most 3,572 triangles.
- [ ] Planted lane: the same mesh with the UV rule off (every vertex of a part
  at its column's middle row) must miss the colour target on the hem bands.

## Work

- [ ] Build `solidcraft-cli` and loft one skirt tier from a script.
- [ ] Script every part; export.
- [ ] Apply the UV rule and draw the texture; bake to glTF.
- [ ] Pass the chart through MToon (level 1).
- [ ] Render the dress with MToon beside the thumbnail and score (level 2).

Not measured: anything above; this is the plan.
