#!/usr/bin/env bash
# Task tracking is optional per AGENTS.md. Exercise the CI restrictions
# offline even when this repository has no distribution configured.
set -euo pipefail
scripts="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(mktemp -d)"
trap 'rm -rf "$root"' EXIT
mkdir -p "$root/scripts" "$root/.flow/bin"
cp "$scripts/install_flowctl.sh" "$scripts/verify_flowctl.sh" "$root/scripts/"
export CI=true FLOWCTL_ALLOW_SHIM=0

# Never run a checked-in or cached executable instead of the pinned download.
# This fixture must be rejected by the real verifier.
cat > "$root/.flow/bin/flowctl" <<'FIXTURE'
#!/bin/sh
echo 'flowctl shim'
FIXTURE
chmod +x "$root/.flow/bin/flowctl"
if bash "$root/scripts/verify_flowctl.sh" >"$root/result" 2>&1 ||
   ! grep -Fq 'flowctl shim is not allowed in CI' "$root/result"; then
  echo "Expected CI to reject a local flowctl shim" >&2
  exit 1
fi
rm "$root/.flow/bin/flowctl"

if [[ -z "${FLOWCTL_DOWNLOAD_URL:-}" && -z "${FLOWCTL_DOWNLOAD_SHA256:-}" ]]; then
  if bash "$root/scripts/install_flowctl.sh" >"$root/result" 2>&1 ||
     ! grep -Fq 'FLOWCTL_DOWNLOAD_URL must be set in CI' "$root/result"; then
    echo "Expected the CI installer to refuse a fallback without a download" >&2
    exit 1
  fi
  echo "Optional flowctl distribution unconfigured. Verified CI refuses both shim installation and execution."
  exit 0
fi
if [[ -z "${FLOWCTL_DOWNLOAD_URL:-}" || ! "${FLOWCTL_DOWNLOAD_SHA256:-}" =~ ^[a-f0-9]{64}$ ]]; then
  echo "Configured flowctl requires both a download URL and a SHA-256 digest" >&2
  exit 1
fi
bash "$root/scripts/install_flowctl.sh"
bash "$root/scripts/verify_flowctl.sh"
