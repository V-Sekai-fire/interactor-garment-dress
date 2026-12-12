"""Drive level 1 of spike 6011 in headless Firefox and print the record.

Run: uvx --with selenium python run_chart.py   (needs geckodriver on PATH)
Serves this directory on a free 127.0.0.1 port, loads one page per configuration.
"""
import functools, http.server, json, sys, threading, time
from selenium import webdriver
from selenium.webdriver.firefox.options import Options

PORT = 0  # any free port
handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory=".")
http.server.SimpleHTTPRequestHandler.log_message = lambda *a: None
srv = http.server.ThreadingHTTPServer(("127.0.0.1", PORT), handler)
PORT = srv.server_address[1]
threading.Thread(target=srv.serve_forever, daemon=True).start()

opts = Options()
opts.add_argument("-headless")
d = webdriver.Firefox(options=opts)


def run(light, intensity, tex="srgb"):
    d.get(f"http://127.0.0.1:{PORT}/index.html?light={light}&intensity={intensity}&tex={tex}")
    for _ in range(200):
        if d.title == "done":
            break
        time.sleep(0.05)
    r = d.execute_script("return window.result")
    if "error" in r:
        sys.exit(r["error"])
    return r


try:
    scan = [round(0.5 + 0.05 * i, 2) for i in range(31)]  # 0.5 .. 2.0, and PI below
    scan.append(3.1416)
    lit = {i: run("front", i)["mean"] for i in scan}
    best = min(lit, key=lit.get)
    print("intensity scan (lit mean dE00):",
          " ".join(f"{i}:{lit[i]:.2f}" for i in scan))
    out = {"intensity": best}
    for name, light, tex in [("lit", "front", "srgb"), ("shade", "back", "srgb"),
                             ("planted_lit_linear", "front", "linear"),
                             ("planted_shade_linear", "back", "linear")]:
        r = run(light, best, tex)
        out[name] = {"mean": round(r["mean"], 3), "max": round(r["max"], 3)}
        out["three"] = r["three"]
        if name in ("lit", "shade"):
            out[name]["worst"] = sorted(
                ({"no": x["no"], "name": x["name"], "de": round(x["de"], 2)}
                 for x in r["rows"]), key=lambda x: -x["de"])[:3]
    out["pass"] = out["lit"]["mean"] <= 2 and out["shade"]["mean"] <= 2
    out["planted_misses"] = (out["planted_lit_linear"]["mean"] > 2
                             and out["planted_shade_linear"]["mean"] > 2)
    print(json.dumps(out, indent=1))
finally:
    d.quit()
    srv.shutdown()
