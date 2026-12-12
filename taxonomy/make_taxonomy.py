"""Build the garment taxonomy from 3d-character-poseswap's garment index (garments/data/garment.json: 1,407 outfits,
each a description in a closed vocabulary of 86 words), so every garment we make is defined on a person.

How the taxonomy is made, level by level:
1. Facets: every word of the index's vocabulary is put in one facet (item, material, colour, length, detail) by the
   table FACET below; a word in no facet stops the build, so the vocabulary is covered exactly.
2. Item -> Fashionpedia class (the 46-class set poseswap's AUX route labels with) and its supercategory, the body
   region the item is worn on. Items Fashionpedia has no class for (underwear, swimwear, jewellery, robe, apron)
   are marked "outside" and placed by a stated choice.
3. Fashionpedia class -> AUX class and motion prior, exactly as repository-aux-part-rigging relabel_coco.py maps
   them (Skirt, Sleeve, Collar, Cape, Accessory, Fitted, Detail; soft, rigid, parent, measure).
4. Body region -> the fields of sinew-mocap/measure's 26-field schema a garment there is sized from; a field the
   guest does not yet settle is listed as a gap. A garment can be put on a person when its fields are settled.
5. Counts from the index: how often each item, length, material and detail occurs, and which items are worn together.

Run: python3 taxonomy/make_taxonomy.py <poseswap checkout> [measure_guest]   -> taxonomy/taxonomy.json
"""
import collections, itertools, json, os, re, subprocess, sys

POSESWAP = sys.argv[1] if len(sys.argv) > 1 else os.path.expanduser("~/src/poseswap")
GUEST = sys.argv[2] if len(sys.argv) > 2 else os.environ.get("MEASURE_GUEST")
HERE = os.path.dirname(os.path.abspath(__file__))

FACET = {
    "item": "skirt dress boots socks sandals stockings camisole tights cardigan pants jacket heels shorts shirt coat bra "
            "briefs sneakers blouse loafers belt hat jeans headband corset pumps gloves turtleneck sunglasses scarf robe "
            "swimsuit sweater beret vest hoodie apron beanie muffler bag tote necklace choker",
    "material": "knit lace leather satin denim fur suede wool velvet corduroy chiffon tulle mesh",
    "colour": "black white brown ivory beige grey red gold blue navy silver pink green mint cream yellow khaki burgundy "
              "orange olive lavender purple",
    "length": "mini midi maxi",
    "detail": "ribbon frill pleated floral polka-dot",
}
FACET = {w: f for f, ws in FACET.items() for w in ws.split()}

# Item -> Fashionpedia class; None: Fashionpedia has no class (then OUTSIDE gives the stated choice).
FP = {"skirt": "skirt", "dress": "dress", "boots": "shoe", "sandals": "shoe", "heels": "shoe", "sneakers": "shoe",
      "loafers": "shoe", "pumps": "shoe", "socks": "sock", "stockings": "tights, stockings", "tights": "tights, stockings",
      "camisole": "top, t-shirt, sweatshirt", "hoodie": "top, t-shirt, sweatshirt", "cardigan": "cardigan",
      "pants": "pants", "jeans": "pants", "jacket": "jacket", "shorts": "shorts", "shirt": "shirt, blouse",
      "blouse": "shirt, blouse", "coat": "coat", "belt": "belt", "hat": "hat", "beret": "hat", "beanie": "hat",
      "headband": "headband, head covering, hair accessory", "gloves": "glove", "turtleneck": "sweater",
      "sweater": "sweater", "sunglasses": "glasses", "scarf": "scarf", "muffler": "scarf", "vest": "vest",
      "bag": "bag, wallet", "tote": "bag, wallet",
      "bra": None, "briefs": None, "corset": None, "swimsuit": None, "robe": None, "apron": None, "necklace": None, "choker": None}
# Outside Fashionpedia: the region and AUX class chosen (a choice, not a measurement).
OUTSIDE = {"bra": ("upperbody", "Fitted"), "briefs": ("lowerbody", "Fitted"), "corset": ("upperbody", "Fitted"),
           "swimsuit": ("wholebody", "Fitted"), "robe": ("wholebody", "Fitted"), "apron": ("wholebody", "Cape"),
           "necklace": ("neck", "Accessory"), "choker": ("neck", "Accessory")}
SUPER = {"shirt, blouse": "upperbody", "top, t-shirt, sweatshirt": "upperbody", "sweater": "upperbody", "cardigan": "upperbody",
         "jacket": "upperbody", "vest": "upperbody", "pants": "lowerbody", "shorts": "lowerbody", "skirt": "lowerbody",
         "coat": "wholebody", "dress": "wholebody", "jumpsuit": "wholebody", "cape": "wholebody", "glasses": "head", "hat": "head",
         "headband, head covering, hair accessory": "head", "tie": "neck", "scarf": "neck", "glove": "arms and hands",
         "watch": "arms and hands", "belt": "waist", "leg warmer": "legs and feet", "tights, stockings": "legs and feet",
         "sock": "legs and feet", "shoe": "legs and feet", "bag, wallet": "others", "umbrella": "others"}

# relabel_coco.py, as it stands (repository-aux-part-rigging, spike/repro): AUX class and motion prior per class.
AUX = {"skirt": "Skirt", "sleeve": "Sleeve", "collar": "Collar", "hood": "Collar", "cape": "Cape"}
for n in ("glasses", "hat", "headband, head covering, hair accessory", "tie", "watch", "belt", "bag, wallet", "scarf", "umbrella",
          "bow", "ribbon", "tassel", "fringe", "ruffle", "flower"): AUX[n] = "Accessory"
for n in ("shirt, blouse", "top, t-shirt, sweatshirt", "sweater", "cardigan", "jacket", "vest", "pants", "shorts", "coat", "dress", "jumpsuit",
          "glove", "leg warmer", "tights, stockings", "sock", "shoe"): AUX[n] = "Fitted"
SOFT = {"skirt", "cape", "ribbon", "tassel", "fringe", "ruffle", "scarf", "tie", "bow"}
MEASURE = {"sleeve", "collar", "hood", "dress", "coat", "jumpsuit", "cardigan", "jacket", "vest"}
def motion(c): return "soft" if c in SOFT else "measure" if c in MEASURE else "rigid"
DETAIL_FP = {"ribbon": "ribbon", "frill": "ruffle", "pleated": "attribute: pleat", "floral": "attribute: floral pattern",
             "polka-dot": "attribute: dot pattern"}

# Body region -> sinew-mocap/measure schema fields a garment worn there is sized from.
FIELDS = {"upperbody": ["bust", "underbust", "waist", "shoulder_w", "back_width", "armscye_depth", "arm_length", "neck_w",
                        "bust_points", "vert_bust_line", "bust_line", "waist_over_bust_line", "shoulder_incl", "arm_pose_angle"],
          "lowerbody": ["waist", "hips", "hip_back_width", "waist_back_width", "bum_points", "leg_circ", "crotch_hip_diff",
                        "hip_inclination", "waist_line", "hips_line"],
          "neck": ["neck_w"], "waist": ["waist", "waist_line"], "arms and hands": ["wrist", "arm_length"],
          "legs and feet": ["leg_circ", "hips_line", "height"], "head": ["head_l"], "others": []}
FIELDS["wholebody"] = sorted(set(FIELDS["upperbody"] + FIELDS["lowerbody"] + ["height"]))

# The measures are sinew-mocap/measure's: its 26-field schema (GarmentCodeData's body measurements), read from
# core/measure-schema/lean/MeasureSchema/BodyMeasurements.lean (name, unit, kind, settled). MEANS is a one-line reading of
# each field's own definition there, for a person or a model to describe a garment with.
SCHEMA = os.environ.get("MEASURE_SCHEMA", os.path.expanduser("~/src/measure-devshell/core/measure-schema/lean/MeasureSchema/BodyMeasurements.lean"))
MEANS = {
    "height": "top of the head to the floor", "waist": "girth round the waist line", "bust": "girth round the bust line",
    "underbust": "girth just below the bust", "hips": "girth round the hip line",
    "leg_circ": "girth of one thigh, where the legs first separate", "wrist": "girth round the wrist",
    "arm_length": "shoulder to wrist along the arm", "shoulder_w": "across the back of the shoulders, shoulder point to shoulder point",
    "neck_w": "girth round the base of the neck", "back_width": "across the back at the bust line",
    "hip_back_width": "across the back at the hip line", "waist_back_width": "across the back at the waist line",
    "head_l": "base of the neck to the top of the head", "armscye_depth": "down the front from the shoulder to the underarm",
    "bust_line": "the bust line's height (down the front torso)", "waist_line": "the waist line's height",
    "hips_line": "the hip line's height", "vert_bust_line": "base of the neck down to the bust line",
    "waist_over_bust_line": "bust line to waist line, over the bust", "bust_points": "nipple to nipple across the chest",
    "bum_points": "across the seat at the hip line", "shoulder_incl": "slope of the shoulder (degrees)",
    "hip_inclination": "slope from waist to hips (degrees)", "arm_pose_angle": "angle of the arm from the horizontal (degrees)",
    "crotch_hip_diff": "from the hip line down to the crotch",
}
def schema():
    text = open(SCHEMA).read()
    out = []
    for m in re.finditer(r'⟨"([a-z_]+)",\s*"([a-z]+)",\s*\.([a-zA-Z]+),\s*(true|false),', text):
        out.append({"name": m.group(1), "unit": m.group(2), "kind": m.group(3), "settled_in_schema": m.group(4) == "true",
                    "means": MEANS[m.group(1)]})
    assert len(out) == 26, f"expected measure's 26 fields, read {len(out)}"
    return out
GIRTHS = ["neck_w", "bust", "underbust", "waist", "hips", "leg_circ", "wrist"]
LINES = ["neck_w", "shoulder_w", "bust_line", "underbust", "waist_line", "hips_line"]
# The index's length words as hem heights (fraction of height above the floor), for checking the labels: the crotch
# sits at 0.55 of height on the reference body (hips line and crotch_hip_diff); mini ends above 0.40, maxi below 0.10.
EASE = [
    ("negative", "smaller than the tape: stretch fabric pulled on (tights, swimwear)"),
    ("close", "the tape plus up to about 5 percent: it follows the body (a fitted bodice)"),
    ("easy", "about 5 to 15 percent over the tape: room to move (a shirt)"),
    ("loose", "about 15 to 40 percent over the tape: hangs away from the body (a cardigan)"),
    ("very loose", "more than 40 percent over the tape: volume (a full skirt at its hem, a puff sleeve, a coat)"),
]
LENGTH_AS_HEM = {"mini": (0.40, 1.0), "midi": (0.10, 0.32), "maxi": (0.0, 0.10)}

def guest_fields():
    """Which schema fields measure_guest settles today: measure the reference body and read which are not pending."""
    if not GUEST:
        return None
    msh = os.path.join(HERE, "../bodies/data/reference.msh")
    out = subprocess.run([GUEST, "measure", msh], capture_output=True, text=True).stdout
    return {c[2]: c[5] != "pending" for c in (l.split("\t") for l in out.splitlines()) if c[0] == "F"}

def main():
    rows = json.load(open(os.path.join(POSESWAP, "garments/data/garment.json")))["records"]
    words = [re.findall(r"[a-z\-]+", r["desc"].lower()) for r in rows]
    unknown = sorted({w for ws in words for w in ws if w not in FACET})
    if unknown:
        sys.exit(f"words in no facet: {unknown}")
    settled = guest_fields()
    count = collections.Counter(w for ws in words for w in ws)
    together = collections.Counter(p for ws in words for p in itertools.combinations(sorted({w for w in ws if FACET[w] == "item"}), 2))
    # A qualifier (length, material, detail) belongs to the next item after it: "mini pleated skirt socks".
    qual = {f: collections.defaultdict(collections.Counter) for f in ("length", "material", "detail")}
    for ws in words:
        pending = []
        for w in ws:
            if FACET[w] == "item":
                for q in pending:
                    if FACET[q] in qual:
                        qual[FACET[q]][w][q] += 1
                pending = []
            else:
                pending.append(w)
    items = {}
    for w in sorted((w for w in FACET if FACET[w] == "item"), key=lambda w: -count[w]):
        fp = FP[w]
        region, aux = (SUPER[fp], AUX[fp]) if fp else OUTSIDE[w]
        fields = FIELDS[region]
        items[w] = {"count": count[w], "fashionpedia": fp or "outside", "region": region, "aux": aux,
                    "motion": motion(fp) if fp else ("soft" if aux in ("Cape",) else "rigid"),
                    "measure_fields": fields,
                    "gaps": [f for f in fields if settled is not None and not settled.get(f, False)],
                    "worn_with": [b if a == w else a for (a, b), n in together.most_common() if w in (a, b)][:5],
                    **{f + "s": dict(qual[f][w].most_common(4)) for f in qual if qual[f][w]}}
    tree = collections.defaultdict(lambda: collections.defaultdict(list))
    for w, v in items.items():
        tree[v["region"]][v["aux"]].append(w)
    out = {"source": "3d-character-poseswap garments/data/garment.json (1,407 outfit descriptions; the images are third-party "
                     "and not used or copied here)",
           "records": len(rows), "vocabulary": len(FACET),
           "facets": {f: sorted(w for w in FACET if FACET[w] == f) for f in sorted(set(FACET.values()))},
           "tree": {r: dict(a) for r, a in sorted(tree.items())}, "items": items,
           "details": {w: {"count": count[w], "fashionpedia": DETAIL_FP[w]} for w in DETAIL_FP},
           "lengths": {w: count[w] for w in ("mini", "midi", "maxi")},
           "measure_settled": settled,
           "measures": schema(), "girths": GIRTHS, "lines": LINES,
           "ease": [{"name": n, "means": m} for n, m in EASE],
           "length_as_hem": LENGTH_AS_HEM,
           "this_repository": {"dress": "wholebody / Fitted (measure): bodice, peplum and buttons (Detail, parent) on it; "
                               "Skirt (soft) with hem bands and petticoat; Sleeve (measure) with cuffs; Collar (measure); "
                               "bow (Accessory, soft)"}}
    json.dump(out, open(os.path.join(HERE, "taxonomy.json"), "w"), indent=1, ensure_ascii=False)
    for r, a in sorted(tree.items()):
        print(f"{r}: " + "; ".join(f"{k} " + ", ".join(f"{w} {items[w]['count']}" for w in v) for k, v in sorted(a.items())))
    gaps = collections.Counter(g for v in items.values() for g in v["gaps"])
    print("fields still pending in measure_guest, by how many item kinds need them:", dict(gaps.most_common()))

main()
