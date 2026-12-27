#!/bin/bash
# Simulator-only. Compare the main catalog independently of the SwiftUI composition.
# Supply two unsigned simulator bundles and a scratch location on the same APFS volume.
set -euo pipefail
device=$1
original=$2
updated=$3
scratch=$4
dest=$5
mkdir -p "$scratch" "$dest"
capture() {
    local installed
    installed=$(xcrun simctl get_app_container "$device" com.saransh1337.To-Do-List app)
    (cd "$installed" && shasum -a 256 Assets.car LifeBoard.debug.dylib default.metallib) >"$dest/$1.sha256"
    .venv/bin/python scripts/scene_art/capture.py "$device" "$dest/$1" home sleep insights:goldenHour --wait 7
}
compare() {
    local code=$1
    local art=$2
    local name=$3
    local product="$scratch/$name.app"
    test ! -e "$product"
    cp -cR "$code" "$product"
    cp "$art/Assets.car" "$product/Assets.car"
    xcrun simctl install "$device" "$product"
    capture "$name"
}
.venv/bin/python scripts/scene_art/capture.py "$device" "$dest/settled" track:twilight:light --wait 11
for attempt in 1 2; do
    .venv/bin/python scripts/scene_art/capture.py "$device" "$dest/repeat-$attempt" home home:night:dark --wait 6
done
trap 'xcrun simctl install "$device" "$updated"' EXIT
compare "$updated" "$original" visibility
compare "$original" "$updated" artwork
