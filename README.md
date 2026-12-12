# interactor-garment-dress

A low-poly dress as a garment you can put on a character: wearable (open at
the hem, neck and cuffs), every part sewn on, welded into one skinned mesh,
with UVs set by rule onto one 64 x 64 texture. The parts are generated from
data, joined with Godot's CSG union, and checked by gates that each have a
planted control which must fail.

![The viewer](godot/viewer.png)

## What you need

- Godot built from entities-godot `dev/csg-vertex-attributes`: its CSG keeps
  UVs, UV2, colour and skin weights through the boolean. The `nix develop`
  shell of entities-godot `dev/linux-devshell` builds it (`godot-scons
  target=editor`) and runs it with a window (`godot-host`).
- Node.js, for the generator.
- For the viewer's look: `contract-design-chibifire`, and for its MCP server
  `transport-godot-mcp` (both V-Sekai-fire), copied in by
  `godot/setup_design.sh`.
- `uv`, for the Python checks (`uvx` fetches their packages).

## Quick start

```sh
# the people: ANNY bodies over a phenotype grid, each measured by measure_guest
# (uvx --with anny --with torch --with pyyaml --with roma --with pillow)
python3 bodies/make_bodies.py
python3 bodies/measure_all.py   # MEASURE_GUEST, or measure's flake
# the parts, sized from the body's tapes (DRESS_BODY=name; default: reference)
node dress/gen_dress.mjs > dress/dress.json
cd godot
./setup_design.sh /path/to/contract-design-chibifire /path/to/transport-godot-mcp
# build, run every gate, write dress.glb
godot --headless --path . --script dress.gd
# what the exported GLB carries
python3 check_glb.py
# the warm viewer: rebuilds when dress/dress.json changes
godot --path . --script viewer.gd
```

`dress.gd` exits 1 if a gate fails. The viewer also serves MCP on
`http://127.0.0.1:8789/mcp`, so a script or agent can rebuild, move the
camera and take screenshots in the running window.

## On every body

`bodies/sweep.py` rebuilds the dress for each of the 109 bodies (gender, two
adult ages, weight, height and muscle at three levels each) from that body's
tapes, and runs every gate with the body inside it, so no body is left out of
the fit. `godot/shots.gd` renders a body wearing its dress, and
`level2/judge.py` scores renders against the reference with the local vision
model, EditScore style (semantic consistency and perceptual quality, 0 to 10,
with the defects it sees).

## Garment taxonomy

`taxonomy/make_taxonomy.py` builds `taxonomy/taxonomy.json` from
3d-character-poseswap's garment index (1,407 outfit descriptions in an 86-word
vocabulary): each item gets its facet, Fashionpedia class, body region, AUX
class and motion prior (as repository-aux-part-rigging maps them) and the
sinew-mocap/measure fields a garment there is sized from, with the fields
measure_guest does not yet settle listed as gaps. `taxonomy/label_parts.py` adds
what the text does not say, with the local vision model: each item described in
measure's own fields (the girths it goes round and its ease over each, the line
its top sits at, its hem as a fraction of `height`, its sleeve end as a fraction
of `arm_length`), checked against the index text with a mismatched-text control.
The images are third-party and are read locally only.

## Gates

| Gate | Script | Planted control |
| --- | --- | --- |
| Wearable: lines up the body and along each sleeve cross no cloth | `godot/dress.gd` | `--plant-capped` |
| Sewn: each part shares volume with its parent (CSG intersection) | `godot/dress.gd` | `--plant-loose` |
| No clashes: no other pair of parts shares volume | `godot/dress.gd` | `--plant-clash` |
| Welded into one piece | `godot/dress.gd` | `--plant-loose` |
| Every UV lands on its part's colour | `godot/dress.gd` | `--plant-shift` |
| Simplified mesh within 2.5 mm of the full union, at most 3,572 triangles | `godot/deviation.py` | `--plant-uncapped` |
| Colour checker through the dress's toon material | `godot/chart.gd` | linear texture read |
| UV2 survives the union (a PuzzlePole decodes) | `godot/puzzle.gd`, `puzzle_check.py` | `--drop-uv2` |
| Colour and silhouette against the reference | `godot/level2.gd`, `level2/silhouette.py` | `--uv-off` |
| Silhouette against the reference's turntable | `godot/orbit.gd`, `level2/orbit.py` | the first shape |

The reference is MinionsArt's "Cute Dress" on Sketchfab, studied, not used:
its thumbnail is fetched at run time (`level2/fetch_thumbnail.sh`) and never
committed.

## Layout

| Folder | What is in it |
| --- | --- |
| `dress/` | `gen_dress.mjs`, the dress as data (and the SolidCraft script of the first attempt) |
| `godot/` | the CSG build, the gates, the warm viewer, the GLB export |
| `level2/` | comparison with the reference: regions, silhouette, turntable, the shape fit |
| `chart/` | the colour checker in three.js (the first renderer) |
| `docs/` | `spike-6011.md`: how this was built, what failed and why |

## Recreate on another machine

Everything here is rebuilt from these repositories; nothing generated is
committed (bodies, measurements, renders and the reference thumbnail are made or
fetched by the scripts).

- This repository: V-Sekai-fire/interactor-garment-dress, `main`.
- Godot whose CSG keeps UVs, colour and skin weights: V-Sekai-fire/entities-godot,
  `dev/csg-vertex-attributes` (64876581d0).
- Its Nix devshell: V-Sekai-fire/entities-godot, `dev/linux-devshell`
  (84fe4866c4, PR 208).
- The tape measure, measure_guest with all 26 fields: sinew-mocap/measure,
  `dev/measure-devshell` (224a9ae).
- The geodesic rope, flip_geodesics: V-Sekai-fire/interactor-geodesiac-path,
  `main` (8b601c2).
- The viewer's look: V-Sekai-fire/contract-design-chibifire.
- The viewer's MCP server: V-Sekai-fire/transport-godot-mcp, `main` (8d00a22).
- The garment index for the taxonomy: V-Sekai-fire/3d-character-poseswap,
  `main` (ee01bdb7).

Steps:

1. Godot: in an entities-godot checkout of `dev/csg-vertex-attributes`, run
   `nix develop` with the `dev/linux-devshell` flake, then
   `godot-scons target=editor`; run windows with `godot-host`. Set `G` to the
   built `bin/godot.linuxbsd.editor.x86_64`.
2. measure_guest:
   `nix build github:sinew-mocap/measure/224a9ae#measure-guest-native`
   (the generator and `bodies/measure_all.py` do this themselves;
   `MEASURE_GUEST` or `MEASURE_FLAKE` override it).
3. The rope: build interactor-geodesiac-path with CMake and set `ROPE` to its `bin/flip_geodesics`.
4. `godot/setup_design.sh <contract-design-chibifire> <transport-godot-mcp>`.
5. The quick start above, then `python3 bodies/sweep.py`,
   `elixir bodies/flight.exs pre|post ...` and
   `python3 bodies/frontier.py "note"`.
6. Optional: the vision judge and part labels need an OpenAI-compatible vision
   server (`NINFER_URL`, `NINFER_API_KEY`); the taxonomy needs a poseswap
   checkout (`taxonomy/make_taxonomy.py <checkout> <measure_guest>`) and
   `MEASURE_SCHEMA` set to measure's
   `core/measure-schema/lean/MeasureSchema/BodyMeasurements.lean`.

State when parked (2026-12-11): on the reference body the dress is one welded
piece and open at the neck, hem and cuffs, but still shares 3,146 mm^3 with the
body (the sleeves and bodice at the shoulders). Over the 85 training bodies the
frontier record (`CHANGELOG.md`) stands at 0 successes; the open failures are
the sleeves (preflight), the peplum and skirt clash and the body clash. The 24
validation bodies are untouched. Next: size the dress from the taxonomy's item
descriptions (girths with ease, top line, hem and sleeve fractions in measure's
fields) instead of its hand-set style numbers, and continue the frontier loop.

## Licence

MIT; see `LICENSE`.
