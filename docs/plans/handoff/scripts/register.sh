#!/bin/bash
# registers every untracked .swift under LifeBoard/ and LifeBoardTests/ that is not in the project yet (skips Swift-package folders)
cd /Users/saransh1337/Developer/Projects/Tasker/.claude/worktrees/lifeboard-next
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 PATH="$PATH:/Applications/Visual Studio Code.app/Contents/Resources/app/node_modules/@vscode/ripgrep/bin"
n=0
for f in $(git status -s -uall | grep '^??' | awk '{print $2}' | grep '\.swift$'); do
  case $f in LifeBoard/Features/Knowledge/*|Packages/*|Services/*) continue;; LifeBoardTests/*) s=scripts/add-test-target-source.sh;; LifeBoardUITests/*) echo "UI TEST FILE (register by hand): $f"; continue;; LifeBoard/*) s=scripts/add-app-target-source.sh;; LifeBoardWidgets/*|LifeBoardWatch*) echo "OTHER TARGET (register by hand): $f"; continue;; *) echo "skip $f"; continue;; esac
  b=$(basename $f); [ "$(grep -c "/\* $b \*/" LifeBoard.xcodeproj/project.pbxproj)" -ge 1 ] && continue
  case $b in *+*) echo "PLUS IN NAME (rename): $f"; continue;; esac
  bash $s $f >/dev/null 2>/tmp/reg.err && n=$((n+1)) || echo "FAIL $f: $(head -1 /tmp/reg.err)"
done
echo "registered $n"
