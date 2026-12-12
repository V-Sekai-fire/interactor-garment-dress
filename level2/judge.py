"""Judge renders of the dress on a body against the reference, EditScore style, with the local vision model (NInfer,
OpenAI chat API; NINFER_URL, NINFER_API_KEY). For each render it asks for two 0-10 scores with reasons, as EditScore
does for an edit: semantic consistency (is this the reference's dress, worn: silhouette, parts, colours, how it sits
on the body) and perceptual quality (does it look well made: no clipping, gaps, floating parts, broken shading), and
an overall score, the geometric mean of the two. Writes judge.json beside the renders.

Run: python3 judge.py RENDER.png [RENDER.png ...]   (reference: thumbnail.jpeg, fetched by fetch_thumbnail.sh)
"""
import base64, io, json, math, os, re, sys, urllib.request
from PIL import Image

URL = os.environ.get("NINFER_URL", "http://127.0.0.1:8080/v1") + "/chat/completions"
KEY = os.environ.get("NINFER_API_KEY", "")
HERE = os.path.dirname(os.path.abspath(__file__))

def data_url(path, crop=None, size=768):
    im = Image.open(path).convert("RGB")
    if crop:
        im = im.crop(crop)
    im.thumbnail((size, size))
    b = io.BytesIO(); im.save(b, "JPEG", quality=90)
    return "data:image/jpeg;base64," + base64.b64encode(b.getvalue()).decode()

PROMPT = """You are judging a 3D garment, as an image-edit judge (EditScore) judges an edit.
Image 1 is the reference: a low-poly "cute dress" (navy bodice with buttons, puffed cream sleeves with blue cuffs,
cream sailor collar with a light-blue bow, a blue bell skirt with navy/cream/orange hem stripes, a cream petticoat).
Image 2 is our dress, rebuilt and fitted onto a grey human body.

Score image 2 on two axes, each 0 to 10:
- semantic_consistency: is it recognisably the reference's dress, worn by this person? Silhouette, every part present
  and in the right place, colours and stripes, sleeves around the arms, skirt hanging from the waist.
- perceptual_quality: does it look well made as a 3D garment? Penalise clipping into the body, gaps between dress and
  body or between parts, floating or detached parts, parts sticking out unnaturally, broken or faceted shading.
List the concrete defects you see, most severe first.
Answer with only this JSON: {"semantic_consistency": n, "perceptual_quality": n, "defects": ["...", ...]}"""

def judge(render, crop_render=(480, 0, 1440, 1080)):
    ref = os.path.join(HERE, "thumbnail.jpeg")
    body = {"model": "bonsai2-27b-heretic", "max_tokens": 6000, "temperature": 0.2,
            "messages": [{"role": "user", "content": [
                {"type": "text", "text": PROMPT},
                {"type": "image_url", "image_url": {"url": data_url(ref, crop=(560, 60, 1360, 1060))}},
                {"type": "image_url", "image_url": {"url": data_url(render, crop=crop_render)}}]}]}
    req = urllib.request.Request(URL, json.dumps(body).encode(), {"Content-Type": "application/json", "Authorization": "Bearer " + KEY})
    msg = json.load(urllib.request.urlopen(req, timeout=900))["choices"][0]["message"]
    text = msg.get("content") or ""
    m = re.search(r"\{.*\}", text, re.S)
    r = json.loads(m.group(0)) if m else {"raw": text[-500:]}
    if "semantic_consistency" in r:
        r["overall"] = round(math.sqrt(max(0, r["semantic_consistency"]) * max(0, r["perceptual_quality"])), 2)
    return r

if __name__ == "__main__":
    results = {}
    for path in sys.argv[1:]:
        results[os.path.basename(path)] = r = judge(path)
        print(os.path.basename(path), json.dumps(r)[:600], flush=True)
    out = os.path.join(os.path.dirname(os.path.abspath(sys.argv[1])), "judge.json")
    json.dump(results, open(out, "w"), indent=1)
