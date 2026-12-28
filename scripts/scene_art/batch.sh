#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
mkdir -p build/ArtProof
names=()
for layout in header card; do
  if [[ "$layout" = header ]]; then
    kinds="track plan home care journal capture eva fasting bodyMetric workout sleep nutrition moment"
  else
    kinds="bodyMetric tasks journal setupChecklist focusNow care routines scheduleCapacity quickCapture fasting evaConversation workout sleep lifeMoment nutritionSummary recentMeal logMeal"
  fi
  for kind in $kinds; do
    for mode in light dark; do
      names+=("$kind-$mode-$layout")
    done
  done
done
CPU=1 SPP=8 blender -b -t 5 --python-exit-code 1 -P scripts/scene_art/studio.py -- "${names[@]}"
