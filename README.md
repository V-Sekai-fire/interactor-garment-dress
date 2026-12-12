# Spike 6011: a cute dress with lazy-unwrapped UVs (SolidCraft, then Godot CSG)

Goal: rebuild the look of MinionsArt's "Cute Dress" (Sketchfab, 2018-04-06,
3,572 faces, a 64 x 64 texture, "Lazy Unwrapping") as an original Garrison
garment: parts lofted in SolidCraft, UVs set by a rule instead of unwrapping,
one original 64 x 64 texture, all written by SolidCraft to OpenUSD. The
MinionsArt model is a reference to study, not an input: its files are not
used.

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
| Hem bands | four `surface.loft` bands that carry on the pleats |
| Petticoat | `surface.loft` from a ring tucked in the hem to a jagged star |
| Peplum | `surface.loft` from a ring to a polygon pointed at the front |
| Bodice | `surface.loft` of elliptical polygon sections |
| Sleeves | `surface.loft` of a puff profile's rings; a lofted cuff band |
| Buttons | `solid.cylinder`, four on the placket |
| Bows | lofted loops and thin tails (not scripted yet) |

Sections are closed polylines (`sketch.line` with `closed: true`) on offset
planes. A part of more than two sections is lofted one pair of neighbouring
sections at a time and the rows sewn into one body (`surface.stitch`), so each
row is ruled, flat quads in rows like the reference's, where a loft through
all the sections at once is one smooth surface. With `--chord 1000` each ruled
quad exports as two triangles.
The script runs headless:
`solidcraft-cli run dress.json --save dress.sc --chord 1000`.

The UVs and the material are SolidCraft's too (the spike's rule: if
SolidCraft cannot write them, it fails). The script ends with one
`render.surface.import` a part: it embeds our texture in the design, in a
render setup named `Dress`, through a planar frame. A frame maps a point
`p` to `((p - origin)·u / |u|², (p - origin)·v / |v|²)`, and the frames
give the UV rule:

- `u`: the centre of the part's colour column in the texture. The frame's
  `u` is 10⁶ mm long, so across the dress a part's `u` moves under 0.0002
  (a texel is 0.016).
- `v`: the vertex's height along its group's axis (Z, or X for a sleeve), 0
  at the group's top and 1 at its bottom. A hem band's `v` is pinned to the
  middle of its stripe rows.

`file.export` to a `.usdz` with `render_setup: "Dress"` writes each mesh's
`primvars:st` from its frame, a `UsdPreviewSurface` reading the texture, and
the texture itself into the package. No step after SolidCraft touches the
file.

The texture is ours: 64 x 64, one vertical gradient column a colour (navy,
blue, cream, light blue, orange), and stripe rows (navy, cream, orange) at
the bottom of the skirt column.

Shading is our toon shader, MToon, starting with three-vrm: the
`MToonMaterial` of `@pixiv/three-vrm-materials-mtoon` 3.6.1 (MIT, MToon 1.0) on
three.js 0.187.0, drawn in a page. The texture is `map` (sRGB), each part's
shade colour is `shadeColorFactor`, and one white directional light shines.
The libraries are fetched at a pinned version by the spike's harness, not
committed.

## Gate (written before the run)

Colour is held to the colour checker rule (the `toon-to-pbr-chart` method):
nothing is scored against the reference until the renderer passes the chart.

Level 1, the chart through three-vrm's MToon:

- [x] Success: the 24 patches of the ColorChecker Classic (Lab D50, the
  Lab-consistent sRGB column of `colorchecker2005.csv`), each a 4 x 4 sRGB
  texture used as `map` and `shadeMultiplyTexture` with `color` white and the
  dress's shade colour as `shadeColorFactor`, drawn lit (light from the front)
  and shaded (light from behind), one page load a configuration, read back
  from the canvas: CIEDE2000 mean at most 2 for both, against the patch (lit)
  and the patch times the shade colour in linear light (shade). The light's
  intensity for three.js is found on this chart, not copied from Godot.
- [x] Planted lane: the patch textures left in linear colour space (no
  `colorSpace = SRGBColorSpace`) must miss.

Level 2, the dress, only after level 1 passes:

- [ ] Success: rendered with three-vrm's MToon from the reference
  thumbnail's camera, the
  mean CIEDE2000 of each region (bodice, skirt, hem bands, sleeves, petticoat,
  bow) to the same region of the thumbnail is at most 10, and the dress has at
  most 3,572 triangles.
- [ ] Planted lane: the same mesh with the UV rule off (every vertex of a part
  at its column's middle row) must miss the colour target on the hem bands.

## Work

- [x] Build `solidcraft-cli` and loft one skirt tier from a script.
- [x] Script every part but the bows; export.
- [ ] Script the bows.
- [x] Apply the UV rule and the texture in SolidCraft; export OpenUSD.
- [x] Pass the chart through three-vrm's MToon (level 1).
- [ ] Render the dress with three-vrm's MToon beside the thumbnail and score
  (level 2).

## Level 1 record

Measured on the desk (Fedora, headless Firefox through geckodriver, three.js
r187, `@pixiv/three-vrm-materials-mtoon` 3.6.1, shade colour `#C8B4D2`,
`MToonMaterial` defaults otherwise), with `chart/run_chart.py`:

| Lane | Light | Textures | Mean dE00 | Max dE00 |
| --- | --- | --- | --- | --- |
| lit | front | sRGB | 0.31 | 2.89 (18 cyan) |
| shade | behind | sRGB | 0.19 | 0.52 (1 dark skin) |
| planted lit | front | linear | 18.03 | 28.28 |
| planted shade | behind | linear | 14.95 | 20.08 |

- The intensity found on the chart is pi (3.1416): three.js lights are
  physical, and MToon's lit term carries Lambert's 1/pi. On a scan of 0.5 to
  2.0 by 0.05 the lit mean falls from 28.6 to 8.6; pi gives 0.31.
- Cyan's 2.89 is its gamut clip: the patch is outside sRGB and the CSV marks
  it so. Every other patch is under 0.75.
- Both success lanes pass (mean at most 2) and both planted lanes miss.

Run it again: `npm install` in `chart/` (pinned in `chart/package.json`, not
committed), then `uvx --with selenium python run_chart.py` with geckodriver on
`PATH`.

## Result: SolidCraft failed, Godot CSG carries it

The rule (operator, 2026-12-11): unless the modeller itself writes the UVs
and materials, it fails. SolidCraft failed the spike: its UVs and material
come only from a render setup's projection frames, in a `.usdz` package, and
the operator rejected that path. The build record below stays as the record
of that attempt.

The Godot path uses entities-godot `dev/csg-vertex-attributes` (`e0d23b18bc`,
"Carry UV2, colour and skin weights through CSG booleans"). `godot/` builds
the dress from the same data: `gen_dress.mjs` also writes each part's rings
(mm) and its UV rule into `dress.json`, and `godot/dress_build.gd` turns each
part into an `ArrayMesh` with the rule's UVs, UV2 = (part index, 0), the
part's colour and a skin weight to one of five bones, then unions all
sixteen in one `CSGCombiner3D`.

The dress has to be wearable. CSG needs closed solids, and the first build
capped every part to get them: the skirt had a floor, the neck a lid and the
sleeves were closed tubes. Now each garment part is a thin shell, its
outer surface and the same rings 2.5 mm in, joined by a rim at each end, so
it is closed for Manifold but open at the hem, neck and cuffs; only the
buttons are solid. A tube along each arm is subtracted last, so the arm
passes from the body into the sleeve. The gate: a line up the body's axis and
one out along each arm must cross no triangle. Capped parts, the planted
control (`dress.gd -- --plant-capped`), cross 23, 6 and 6 and exit 1; the
shells cross 0, 0 and 0.

A garment must also be welded: a part that does not overlap the cloth it
hangs from comes out of the union as a separate piece and would fall off.
The first build had the petticoat and the four buttons loose (six pieces).
Now the petticoat's top ring is the last hem band's own pleat shape about
2 mm in, inside the band's wall, and each button starts 1.5 mm inside the
bodice's wall at its height. The gate: the union is one connected piece
(vertices joined by position). Buttons moved 5 mm off the bodice, the planted
control (`dress.gd -- --plant-loose`), give five pieces and exit 1; the dress
is one piece holding all sixteen parts.

The union keeps every attribute:

| | Count on the union |
| --- | --- |
| Triangles | 3,064 (reference 3,572 faces) |
| UV, UV2, colour | 9,192 each (one a vertex) |
| Bones, weights | 36,768 each (four a vertex) |
| Parts found again by UV2 | 16 of 16 |
| Bones with weight | 5 of 5 |

`godot/dress.glb` is the union with a `Skeleton3D`, its skin and a material
holding `dress.png`; `godot/check_glb.py` reads it back (standard library
only) and passes: `TEXCOORD_0`, `TEXCOORD_1`, `COLOR_0`, `JOINTS_0`,
`WEIGHTS_0`, a skin on the mesh node and the texture in the file.

![The viewer, paper and ink](godot/viewer.png)

![From below, taken over MCP: open hem, hollow skirt and bodice](godot/viewer-below.png)

`godot/viewer.gd` is the warm viewer: one Godot process, 1280 x 720 in the
Chibifire design system, that rebuilds the union (about 30 to 100 ms) and
rewrites `dress.glb` whenever `dress/dress.json` changes, and says whether it is
one welded piece with the body and arms open. It is also an MCP server: the
transport-godot-mcp runtime (`8d00a22`, an autoload) answers on
`http://127.0.0.1:8789/mcp`, so an agent drives the same warm process
(`run_script` on `get_tree()`, which is `viewer.gd`, and `screenshot`; the view
from below was taken that way). It reads one attribute at a time (texture by UV,
part by UV2, vertex colour, bone), has the planted lane (UV off: the hem stripes
go) and poses the arms down by their bones, which only moves the sleeves if the
skin weights survived; "Below" looks up through the hem.

Build and run, from an entities-godot checkout of the branch, with the Linux
devshell from entities-godot `dev/linux-devshell` (scons through a shared
object cache in `~/.cache/entities-godot/scons`; a full editor build took
12 min 23 s cold):

```sh
F="git+file://$HOME/src/entities-godot-devshell?shallow=1"
nix develop "$F" -c godot-scons target=editor tests=yes scu_build=yes
cd godot && ./setup_design.sh
G=<checkout>/bin/godot.linuxbsd.editor.x86_64
"$G" --headless --path . --script dress.gd && python3 check_glb.py
nix develop "$F" -c godot-host "$G" --path . --script viewer.gd
```

`godot-host` gives the Nix-built binary the host's GPU and Wayland libraries.
`viewer.gd -- --shot out.png` saves the window and checks that no control
leaves it (`FIT ok` in both schemes; `--observatory` for the dark one).

## Build record

Built on the desk (Fedora, `solidcraft-cli` 0.61.0 from SolidCraft `733da033`,
release, built in 29 min 35 s), with the files in `dress/`:

1. `node gen_dress.mjs > dress.json` writes the command script (16 parts,
   one body a part, then 16 `render.surface.import`) and draws the texture,
   `dress.png` (64 x 64, one gradient column a colour, the hem stripes at the
   bottom of the skirt column).
2. `solidcraft-cli run dress.json --save dress.sc --chord 1000
   --param-check strict` runs in about 1 s with no parameter problems. Its
   only warnings are thin triangles on the hem bands' pleat points.
   `dress.sc` is SolidCraft's own format (a `solidcraft-container/1` ZIP:
   the parametric document with its 62 steps, the render setup with the
   texture embedded, and a saved model), to edit the dress in SolidCraft
   again. Two runs differ only in the step timings its saved model records.
3. `solidcraft-cli run export.json --in dress.sc` (`export.json`: one
   `file.export` to `dress.usdz` with `render_setup: "Dress"` and
   `chord: 1000`) writes `dress.usdz`, the
   intermediate: OpenUSD, Z up, metres, root prim `dress`, one `Xform` a part
   named as in SolidCraft, each with its mesh, SolidCraft's exact
   `BrepArray`, `primvars:st` and a bound `UsdPreviewSurface`, and
   `dress.png` packaged. Pixar's `usd-core` finds 16 meshes, 1,168 triangles
   (the reference has 3,572 faces), each with a UV a vertex. Two exports
   write the same bytes.
4. `uvx --with selenium python snap.py out.png [query]` draws `dress.usdz`
   through three.js's `USDLoader` with three-vrm's MToon as the chart passed
   it (`index.html`, `view.js`), from the package's own UVs and texture.
   Serve this spike's folder (`python3 -m http.server`) and open
   `dress/index.html`.

| Front | From behind, three quarters |
| --- | --- |
| ![front](dress/render-front.png) | ![back](dress/render-back-quarter.png) |

What it shows: the overskirt's pleats and the petticoat's zigzag are
geometry, and the hem bands' navy, cream and orange stripes come from the
texture's skirt column through SolidCraft's UVs, not from separate
materials. `index.html?uv=mid` is the planted lane: every vertex of a part
at its column's middle row. With SolidCraft's UVs the hem region shows navy,
cream and orange (12,744, 9,771 and 1,944 pixels); with `uv=mid` it shows no
navy or orange (the hem is plain skirt blue, and the 8,795 cream pixels are
the petticoat).

- The first export, one smooth loft a part at the default chord, was a
  9.3 MB OBJ; ruled rows at `--chord 1000` give the triangle count above.
- The petticoat first started above the hem (z 140) and showed through the
  hem's pleat troughs; it now starts inside the last band (z 64).
- SolidCraft writes the UVs and texture only into a `.usdz` package with a
  render setup; a plain `.usda` export has neither.

Not measured: level 2. It needs the reference thumbnail, which is not on the
desk, and masks for its regions.
