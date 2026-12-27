#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
mkdir -p build/ArtProof
phases=(Morning Night Dawn Twilight GoldenHour Midday)
for phase in "${phases[@]}"; do keys+=("disc$phase"); done
for layout in card header; do
  if [[ "$layout" = card ]]; then
    subjects="lifeSnapshot compactTimeline progressReflection goals movement"
  else
    subjects="insights routines goals movement"
  fi
  for subject in $subjects; do
    for mode in light dark; do keys+=("$subject-$mode-$layout"); done
  done
done
CPU=1 SPP=5 WIDTH=900 blender -b -t 3 --python-exit-code 1 -P scripts/scene_art/valley.py -- "${phases[@]}" "${keys[@]}"
