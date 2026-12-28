#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
export REBAKE=1
if [[ "${1:-}" != props ]]; then
    blender -b -t 2 --python-exit-code 1 -P scripts/scene_art/reservoir.py
    CPU=1 WIDTH=768 SPP=8 blender -b -t 3 --python-exit-code 1 -P scripts/scene_art/daylight.py -- Morning Night GoldenHour Midday Dawn Twilight
fi
keys=()
for file in DesignAssets/Blender/*-card.png DesignAssets/Blender/*-header.png; do
    name=$(basename "$file" .png)
    keys+=("$name")
done
CPU="${STUDIO_CPU:-}" blender -b -t 4 --python-exit-code 1 -P scripts/scene_art/responses.py -- "${keys[@]}"
