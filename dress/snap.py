"""Draw the dress (dress.usdz, SolidCraft's OpenUSD export) with three-vrm's MToon in headless Firefox and save a PNG.

Run from this folder: uvx --with selenium python snap.py [out.png] [query, e.g. yaw=135 or uv=mid]   (needs geckodriver on PATH,
`npm install` in ../chart, and dress.usdz from solidcraft-cli). Serves the spike folder on a free port.
"""
import functools, http.server, sys, threading, time
from selenium import webdriver
from selenium.webdriver.firefox.options import Options

handler = functools.partial(http.server.SimpleHTTPRequestHandler, directory="..")
http.server.SimpleHTTPRequestHandler.log_message = lambda *a: None
srv = http.server.ThreadingHTTPServer(("127.0.0.1", 0), handler)
threading.Thread(target=srv.serve_forever, daemon=True).start()
opts = Options()
opts.add_argument("-headless")
opts.add_argument("--width=800")
opts.add_argument("--height=1000")
d = webdriver.Firefox(options=opts)
try:
    d.get(f"http://127.0.0.1:{srv.server_address[1]}/dress/index.html?{sys.argv[2] if len(sys.argv) > 2 else ""}")
    for _ in range(400):
        if d.title == "done":
            break
        time.sleep(0.05)
    time.sleep(0.5)
    print(d.execute_script("return window.parts"))
    d.save_screenshot(sys.argv[1] if len(sys.argv) > 1 else "dress.png")
finally:
    d.quit()
    srv.shutdown()
