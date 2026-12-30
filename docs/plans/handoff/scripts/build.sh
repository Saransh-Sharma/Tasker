#!/bin/bash
# usage: build.sh <log-name>
cd /Users/saransh1337/Developer/Projects/Tasker/.claude/worktrees/lifeboard-next
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8
U=${LB_SIM:-5E1C390A-A004-46EF-B930-B39DDE2394CB}; W=${LB_WORK:-/tmp/lifeboard-work}; mkdir -p $W
xcodebuild -workspace LifeBoard.xcworkspace -scheme LifeBoard -testPlan Unit -configuration Debug -jobs 8 -skipPackageUpdates -disableAutomaticPackageResolution -destination "platform=iOS Simulator,id=$U" COMPILER_INDEX_STORE_ENABLE=NO build-for-testing > $W/$1.log 2>&1
echo "build $?"
grep -E " error: |^error: " $W/$1.log | sed 's#/Users/.*/lifeboard-next/##' | sort -u | cut -c1-320 | head -${2:-70}
echo "errors: $(grep -E ' error: ' $W/$1.log | sort -u | wc -l)"
