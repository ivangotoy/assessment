#!/bin/bash
# Behaviour test for tests/check.sh: a tree with a badly formatted .tf file must fail the fmt step.
# Usage: tests/check-test.sh [repo dir]
set -u
R=$(cd "${1:-$(dirname "$0")/..}" && pwd)
W=$(mktemp -d) || exit 1
trap 'rm -rf "$W"' EXIT
cp -R "$R"/. "$W"/
printf 'variable "check_test_bad_format" {\ntype=string\n}\n' >"$W/hardened-server/zz-check-test.tf"
out=$(bash "$W/tests/check.sh" "$W" 2>&1)
rc=$?
# The fmt diff must name the bad file: a fmt step that fails for another reason (no terraform) is no proof.
if [ "$rc" -ne 0 ] && grep -q '^FAIL terraform fmt' <<<"$out" && grep -q 'zz-check-test.tf' <<<"$out" &&
  grep -q '^check: FAILED' <<<"$out"; then
  echo 'PASS check-test: check.sh fails a badly formatted tree'
  exit 0
fi
printf '%s\n' "$out" | tail -20
echo "FAIL check-test: check.sh rc=$rc on a badly formatted tree"
exit 1
