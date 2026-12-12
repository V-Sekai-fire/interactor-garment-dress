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

## Gate (written before the run)

One level: the dress rendered from the reference thumbnail's camera, beside
the thumbnail.

- [ ] Success: the mean CIEDE2000 colour difference of each region (bodice,
  skirt, hem bands, sleeves, petticoat, bow) to the same region of the
  thumbnail is at most 10, and the dress has at most 3,572 triangles.
- [ ] Planted lane: the same mesh with the UV rule off (every vertex of a part
  at its column's middle row) must miss the colour target on the hem bands.

## Work

- [ ] Build `solidcraft-cli` and loft one skirt tier from a script.
- [ ] Script every part; export.
- [ ] Apply the UV rule and draw the texture; bake to glTF.
- [ ] Render beside the thumbnail and score.

Not measured: anything above; this is the plan.
