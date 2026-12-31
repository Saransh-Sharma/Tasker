#!/bin/bash
# runs the static checks CI runs (except membership, swiftlint, full tests); prints PASS/FAIL per script and failure tails
cd /Users/saransh1337/Developer/Projects/Tasker/.claude/worktrees/lifeboard-next
export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 PATH="$PATH:/Applications/Visual Studio Code.app/Contents/Resources/app/node_modules/@vscode/ripgrep/bin"
export TOKEN_LAW_BASE_SHA=${TOKEN_LAW_BASE_SHA:-0069d4b0}
O=${LB_WORK:-/tmp/lifeboard-work}/checks; mkdir -p $O
for s in validate_app_intent_descriptions.sh phase1-foundation-guardrails.sh token-law-guardrails.sh check-keyboard-exits.sh check-platform-parity.sh launch-contract-guardrails.sh check-module-boundaries.sh check-file-size-guardrails.sh check-directory-shrapnel.sh check-accessibility-identifiers.sh check-localization-keys.sh check-frozen-contracts.sh check-flowctl-policy.sh premium-ui-guardrails.sh check-no-print-logs.sh; do
  bash scripts/$s > $O/$s.out 2>&1 </dev/null; rc=$?
  if [ $rc -eq 0 ]; then echo "PASS $s"; else echo "FAIL $s"; tail -25 $O/$s.out | cut -c1-260; fi
done
ruby scripts/check_copy_voice.rb > $O/copy.out 2>&1; [ $? -eq 0 ] && echo "PASS copy_voice" || { echo "FAIL copy_voice"; tail -30 $O/copy.out | cut -c1-260; }
