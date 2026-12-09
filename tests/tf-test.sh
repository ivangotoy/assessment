#!/bin/bash
# Offline behaviour tests: terraform test with a mocked AWS provider (no credentials, no AWS calls),
# then tests/tf_checks.py asserts over the plans and states that terraform test prints.
# Usage: tests/tf-test.sh [repo dir]
#   needs python3 and docker (image TF_TEST_IMAGE, default hashicorp/terraform:1.17.1),
#   or TERRAFORM=<path of a terraform >= 1.11 binary (state_key in run blocks)>; TF_PLUGIN_CACHE_DIR is reused when set.
set -u
R=$(cd "${1:-$(dirname "$0")/..}" && pwd)
IMG=${TF_TEST_IMAGE:-hashicorp/terraform:1.17.1}
for f in "$R"/hardened-server/tftests/*.tftest.hcl; do
  if ! grep -q '^mock_provider "aws"' "$f"; then
    echo "FAIL tf-test: $f has no mock_provider \"aws\" and would create real AWS resources"
    exit 1
  fi
done
W=$(mktemp -d) || exit 1
trap 'rm -rf "$W"' EXIT
cp -R "$R/hardened-server" "$W/"
rm -rf "$W/hardened-server/.terraform"
# Never read the real tfvars or backend config: the checks use defaults and test values only.
find "$W" \( -name '*.tfvars' -o -name '*.tfvars.json' -o -name backend.hcl \) -delete
# Never reach a real account, even if a mock is missing.
unset AWS_PROFILE AWS_SESSION_TOKEN AWS_CONFIG_FILE AWS_SHARED_CREDENTIALS_FILE
export AWS_ACCESS_KEY_ID=AKIAIOSFODNN7EXAMPLE AWS_SECRET_ACCESS_KEY=example AWS_EC2_METADATA_DISABLED=true

tf() {
  if [ -n "${TERRAFORM:-}" ]; then
    (cd "$W/hardened-server" && "$TERRAFORM" "$@")
    return
  fi
  local cache=()
  [ -n "${TF_PLUGIN_CACHE_DIR:-}" ] && cache=(-e TF_PLUGIN_CACHE_DIR=/cache -v "$TF_PLUGIN_CACHE_DIR:/cache")
  docker run --rm -u "$(id -u):$(id -g)" -e HOME=/w -e AWS_ACCESS_KEY_ID -e AWS_SECRET_ACCESS_KEY \
    -e AWS_EC2_METADATA_DISABLED "${cache[@]}" -v "$W:/w" -w /w/hardened-server "$IMG" "$@"
}

if ! tf init -backend=false -input=false -no-color -lockfile=readonly -test-directory=tftests >"$W/init.log" 2>&1; then
  cat "$W/init.log"
  echo 'FAIL tf-test: terraform init'
  exit 1
fi
tf test -test-directory=tftests -json -verbose >"$W/test.json" 2>"$W/test.err"
trc=$?
python3 -I "$R/tests/tf_checks.py" "$W/test.json"
prc=$?
if [ "$trc" -ne 0 ] || [ "$prc" -ne 0 ]; then
  cat "$W/test.err"
  echo "FAIL tf-test: terraform test rc=$trc, tf_checks.py rc=$prc"
  exit 1
fi
