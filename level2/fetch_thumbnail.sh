#!/bin/sh
# Fetch the reference's public Sketchfab thumbnail (1920 x 1080) for level 2. It is MinionsArt's picture, with no
# licence given, so it is measured here and never committed (.gitignore).
set -eu
cd "$(dirname "$0")"
url=$(python3 -c "import json; print(json.load(open('regions.json'))['thumbnail'])")
curl -fsSL "$url" -o thumbnail.jpeg
echo "thumbnail.jpeg: $(wc -c < thumbnail.jpeg) bytes"
