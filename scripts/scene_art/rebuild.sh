#!/bin/bash
# Offline regeneration. Restore only the application's original artwork as inputs.
set -euo pipefail
cd "$(dirname "$0")/../.."
source_revision=27fd56813c8afd3f6fad3ed91b3eed738b0c4908
export INPUT="$PWD/build/ArtProof/input-$source_revision"
mkdir -p "$INPUT"
git archive "$source_revision" LifeBoard/Assets.xcassets LifeBoard/Features/Eva LifeBoard/Features/Journal/Resources LifeBoard/LifeBoardDesign/Animations HeroWelcomeHighCompressMb.mp4 | tar -xf - -C "$INPUT"
export CPU=1
run() { blender -b -t 3 --python-exit-code 1 -P "scripts/scene_art/$1.py" "${@:2}"; }
bash scripts/scene_art/batch.sh
bash scripts/scene_art/landscapes.sh
run brand
run relief
run animation
run hero -- --movie
bash scripts/scene_art/lighting.sh
if [[ " $* " == *" --install "* ]]; then
    .venv/bin/python scripts/scene_art/install_light.py sky props
else
    echo 'Lighting staged in build/Alive. Run install_light.py sky props before package.py --install.'
fi
.venv/bin/python scripts/scene_art/package.py "$@"
