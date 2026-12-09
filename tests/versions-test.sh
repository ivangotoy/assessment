#!/bin/bash
# Behaviour test for hardened-server/versions.tf: a terraform older than required_version must refuse the module.
# Usage: tests/versions-test.sh [repo dir]   (needs docker; OLD_TF_IMAGE overrides the old release)
set -u
R=$(cd "${1:-$(dirname "$0")/..}" && pwd)
IMG=${OLD_TF_IMAGE:-hashicorp/terraform:1.6.6}
command -v docker >/dev/null || { echo 'SKIP versions-test: docker not installed'; exit 0; }
W=$(mktemp -d) || exit 1
trap 'rm -rf "$W"' EXIT
cp -R "$R/hardened-server" "$W/"
rm -rf "$W/hardened-server/.terraform"
out=$(docker run --rm -u "$(id -u):$(id -g)" -e HOME=/w -v "$W:/w" -w /w/hardened-server "$IMG" \
  init -backend=false -input=false -no-color 2>&1)
rc=$?
if [ "$rc" -ne 0 ] && grep -q 'Unsupported Terraform Core version' <<<"$out"; then
  echo "PASS versions-test: $IMG refuses the module (required_version)"
  exit 0
fi
echo "FAIL versions-test: $IMG init rc=$rc without the required_version refusal"
exit 1
