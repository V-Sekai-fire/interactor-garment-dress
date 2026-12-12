#!/bin/sh
# Copy the Chibifire design system (contract-design-chibifire) into this project as res://look and res://fonts.
# Usage: ./setup_design.sh [path to contract-design-chibifire]
set -eu
src=${1:-/mnt/fire/2-contract/contract-design-chibifire}
here=$(dirname "$0")
mkdir -p "$here/look" "$here/fonts"
cp "$src/dist/godot/look.gd" "$src/dist/godot/tokens.gd" "$here/look/"
cp "$src"/fonts/NotoColorEmoji.ttf "$src"/fonts/IBMPlexSans.ttf "$src"/fonts/IBMPlexMono-*.ttf "$src"/fonts/Marcellus-Regular.ttf "$src"/fonts/OFL-*.txt "$here/fonts/"
