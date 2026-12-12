"""The part level of the taxonomy, which the index text does not give: for an outfit image of poseswap's garment
library, the local vision model (NInfer) answers in closed vocabularies (PARTS) which items it sees and, for each,
the body measures it is made to, in sinew-mocap/measure's schema (taxonomy.json "measures"): the girths it goes round
with its ease over each, the measure line its top sits at, its hem as a fraction of height and its sleeve end as a
fraction of arm_length. Checked against the index's own text: the items it
names (precision and recall against the description's items) and the length where the text gives one (mini, midi, maxi as hem heights, taxonomy.json "length_as_hem"). --plant pairs
each image with another outfit's text: the agreement must then fall. The images are third-party: read locally, never
committed; the labels are written to taxonomy/parts-<n>.json.

Run: python3 taxonomy/label_parts.py <poseswap checkout> [--plant]   (NINFER_API_KEY; images under garments/img)
"""
import base64, io, json, os, re, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor
from PIL import Image

POSESWAP = sys.argv[1]
PLANT = "--plant" in sys.argv
HERE = os.path.dirname(os.path.abspath(__file__))
URL = os.environ.get("NINFER_URL", "http://127.0.0.1:8080/v1") + "/chat/completions"
tax = json.load(open(os.path.join(HERE, "taxonomy.json")))
ITEMS = tax["facets"]["item"]
MEAS = {m["name"]: m for m in tax["measures"]}
EASE = [e["name"] for e in tax["ease"]]
PROMPT = ("The image shows one outfit. Describe each item by the body measures it is made to, the way a pattern is\n"
          "drafted from a person's measurements. Use only these measures (sinew-mocap/measure's schema):\n"
          + "\n".join(f"- {m['name']}: {m['means']}" for m in tax["measures"]) +
          "\nEase, how much bigger the item is than the body's measure where it goes round:\n"
          + "\n".join(f"- {e['name']}: {e['means']}" for e in tax["ease"]) +
          "\nItem names you may use: " + ", ".join(ITEMS) + ".\n"
          "For each item you can see give:\n"
          "- item\n"
          "- girths: each girth measure the item goes round (from " + ", ".join(tax["girths"]) + "), with its ease\n"
          "- top: the measure line its top edge sits at (one of " + ", ".join(tax["lines"]) + ", or none)\n"
          "- hem_height: where its lower edge is, as a fraction of height above the floor (0 the floor, 1 the top of "
          "the head), to the nearest 0.05, or null\n"
          "- sleeve_end: where its sleeve ends, as a fraction of arm_length from the shoulder (0 no sleeve, 1 the "
          "wrist), to the nearest 0.1, or null\n"
          "Items not worn round the body (bag, shoes, jewellery, hat, glasses) take empty girths and null heights.\n"
          "Answer with only JSON: {\"items\": [{\"item\": \"...\", \"girths\": {\"bust\": \"close\"}, "
          "\"top\": \"...\", \"hem_height\": 0.5, \"sleeve_end\": null}]}")

def ask(path):
    im = Image.open(path).convert("RGB"); im.thumbnail((768, 768))
    b = io.BytesIO(); im.save(b, "JPEG", quality=90)
    body = {"model": "bonsai2-27b-heretic", "max_tokens": 6000, "temperature": 0.1, "messages": [{"role": "user", "content": [
        {"type": "text", "text": PROMPT}, {"type": "image_url", "image_url": {"url": "data:image/jpeg;base64," + base64.b64encode(b.getvalue()).decode()}}]}]}
    req = urllib.request.Request(URL, json.dumps(body).encode(), {"Content-Type": "application/json", "Authorization": "Bearer " + os.environ["NINFER_API_KEY"]})
    text = json.load(urllib.request.urlopen(req, timeout=900))["choices"][0]["message"].get("content") or ""
    m = re.search(r"\{.*\}", text, re.S)
    try:
        return json.loads(m.group(0))["items"]
    except Exception:
        return []

rows = [r for r in json.load(open(os.path.join(POSESWAP, "garments/data/garment.json")))["records"]
        if os.path.exists(os.path.join(POSESWAP, "garments", r["img"]))]
texts = [r["desc"] for r in rows]
if PLANT:
    texts = texts[1:] + texts[:1]   # every image with the next outfit's text
with ThreadPoolExecutor(max_workers=3) as ex:
    seen = list(ex.map(lambda r: ask(os.path.join(POSESWAP, "garments", r["img"])), rows))
tp = fp = fn = 0; lagree = ltotal = 0; out = []
for r, desc, s in zip(rows, texts, seen):
    words = desc.split()
    want = {w for w in words if w in ITEMS}
    got = {x.get("item") for x in s if x.get("item") in ITEMS}
    tp += len(want & got); fp += len(got - want); fn += len(want - got)
    for i, w in enumerate(words):
        if w in ("mini", "midi", "maxi"):
            nxt = next((v for v in words[i + 1:] if v in ITEMS), None)
            lab = next((x.get("hem_height") for x in s if x.get("item") == nxt), None)
            if nxt and isinstance(lab, (int, float)):
                lo, hi = tax["length_as_hem"][w]
                ltotal += 1; lagree += lo <= lab <= hi
    out.append({"id": r["id"], "text": desc, "parts": s})
prec, rec = tp / max(1, tp + fp), tp / max(1, tp + fn)
summary = {"images": len(rows), "plant": PLANT, "item_precision": round(prec, 3), "item_recall": round(rec, 3),
           "length_agreement": f"{lagree}/{ltotal}"}
k = len([f for f in os.listdir(HERE) if f.startswith("parts-")])
json.dump({"summary": summary, "labels": out}, open(os.path.join(HERE, f"parts-{k}.json"), "w"), indent=1, ensure_ascii=False)
print(summary)
