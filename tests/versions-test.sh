#!/bin/bash
# Behaviour test for hardened-server/versions.tf: a terraform older than required_version must refuse the module,
# and the oldest supported release must init and validate it.
# Usage: tests/versions-test.sh [repo dir]   (needs docker; OLD_TF_IMAGE and MIN_TF_IMAGE override the releases)
set -u
R=$(cd "${1:-$(dirname "$0")/..}" && pwd)
OLD=${OLD_TF_IMAGE:-hashicorp/terraform:1.6.6}
MIN=${MIN_TF_IMAGE:-hashicorp/terraform:1.7.5}
command -v docker >/dev/null || { echo 'SKIP versions-test: docker not installed'; exit 0; }
W=$(mktemp -d) || exit 1
trap 'rm -rf "$W"' EXIT
cache=()
[ -n "${TF_PLUGIN_CACHE_DIR:-}" ] && cache=(-e TF_PLUGIN_CACHE_DIR=/cache -v "$TF_PLUGIN_CACHE_DIR:/cache")
tf() {
  local img=$1
  shift
  docker run --rm -u "$(id -u):$(id -g)" -e HOME=/w "${cache[@]}" -v "$W:/w" -w /w/hardened-server "$img" "$@"
}
fresh() {
  rm -rf "$W/hardened-server"
  cp -R "$R/hardened-server" "$W/"
  rm -rf "$W/hardened-server/.terraform"
  find "$W" \( -name '*.tfvars' -o -name '*.tfvars.json' -o -name backend.hcl \) -delete
}
fail=0
fresh
out=$(tf "$OLD" init -backend=false -input=false -no-color 2>&1)
rc=$?
if [ "$rc" -ne 0 ] && grep -q 'Unsupported Terraform Core version' <<<"$out"; then
  echo "PASS versions-test: $OLD refuses the module (required_version)"
else
  echo "FAIL versions-test: $OLD init rc=$rc without the required_version refusal"
  fail=1
fi
fresh
if out=$(tf "$MIN" init -backend=false -input=false -no-color -lockfile=readonly 2>&1) &&
  out=$(tf "$MIN" validate -no-color 2>&1); then
  echo "PASS versions-test: $MIN inits and validates the module"
else
  printf '%s\n' "$out" | tail -20
  echo "FAIL versions-test: $MIN cannot init or validate the module"
  fail=1
fi
exit "$fail"
