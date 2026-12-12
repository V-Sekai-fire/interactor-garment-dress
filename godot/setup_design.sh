#!/bin/sh
# Copy the Chibifire design system (contract-design-chibifire) into this project as res://look and res://fonts,
# and the transport-godot-mcp runtime as res://addons/vsekai_godot_mcp.
# Usage: ./setup_design.sh [contract-design-chibifire] [transport-godot-mcp]
set -eu
src=${1:-/mnt/fire/2-contract/contract-design-chibifire}
here=$(dirname "$0")
mkdir -p "$here/look" "$here/fonts"
cp "$src/dist/godot/look.gd" "$src/dist/godot/tokens.gd" "$here/look/"
cp "$src"/fonts/NotoColorEmoji.ttf "$src"/fonts/CormorantGaramond*.ttf "$src"/fonts/IBMPlexSans.ttf "$src"/fonts/IBMPlexMono-*.ttf "$src"/fonts/Marcellus-Regular.ttf "$src"/fonts/OFL-*.txt "$here/fonts/"
# The MCP runtime (V-Sekai-fire/transport-godot-mcp), so the warm viewer answers MCP on 127.0.0.1:8789/mcp.
# Usage of a second argument: the path to a transport-godot-mcp checkout (default ~/src/transport-godot-mcp).
mcp=${2:-$HOME/src/transport-godot-mcp}
mkdir -p "$here/addons"
rm -rf "$here/addons/vsekai_godot_mcp"
cp -r "$mcp/addons/vsekai_godot_mcp" "$here/addons/"
