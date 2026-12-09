#!/bin/bash
# Run every check of this repo: terraform fmt, init -backend=false + validate (root and hardened-server),
# bash -n + shellcheck, offline terraform tests, the terraform version guard, static security checks,
# then every other tests/*-test.sh (docs, userdata, module, harness). tests/check-test.sh checks this script.
# Usage: tests/check.sh [repo dir]
#   Terraform: TERRAFORM=<binary>, else terraform on PATH, else docker image TF_IMAGE
#   (default hashicorp/terraform:1.17.1). No AWS credentials are used; nothing is planned or applied
#   against a real account. Temporary copies go to $TMPDIR (default /tmp).
set -u
R=$(cd "${1:-$(dirname "$0")/..}" && pwd)
IMG=${TF_IMAGE:-hashicorp/terraform:1.17.1}
[ -z "${TERRAFORM:-}" ] && command -v terraform >/dev/null && TERRAFORM=$(command -v terraform)
export TERRAFORM TF_TEST_IMAGE=${TF_TEST_IMAGE:-$IMG}
fail=0
ok() { printf 'PASS %s\n' "$1"; }
ko() { printf 'FAIL %s\n' "$1"; fail=1; }

unset AWS_PROFILE AWS_SESSION_TOKEN AWS_CONFIG_FILE AWS_SHARED_CREDENTIALS_FILE
export AWS_ACCESS_KEY_ID=AKIAIOSFODNN7EXAMPLE AWS_SECRET_ACCESS_KEY=example AWS_EC2_METADATA_DISABLED=true

W=$(mktemp -d) || exit 1
trap 'rm -rf "$W"' EXIT
cp -R "$R"/. "$W"/
rm -rf "$W/.git"
find "$W" -name .terraform -type d -prune -exec rm -rf {} +
# Never read the real tfvars or backend config: the checks use defaults and test values only.
find "$W" \( -name '*.tfvars' -o -name '*.tfvars.json' -o -name backend.hcl \) -delete

# tf <dir relative to the repo> <args...>
tf() {
  local d=$1
  shift
  if [ -n "${TERRAFORM:-}" ]; then
    (cd "$W/$d" && "$TERRAFORM" "$@")
    return
  fi
  if ! command -v docker >/dev/null; then
    echo 'neither terraform nor docker is installed'
    return 127
  fi
  local cache=()
  [ -n "${TF_PLUGIN_CACHE_DIR:-}" ] && cache=(-e TF_PLUGIN_CACHE_DIR=/cache -v "$TF_PLUGIN_CACHE_DIR:/cache")
  docker run --rm -u "$(id -u):$(id -g)" -e HOME=/w -e AWS_ACCESS_KEY_ID -e AWS_SECRET_ACCESS_KEY \
    -e AWS_EC2_METADATA_DISABLED "${cache[@]}" -v "$W:/w" -w "/w/$d" "$IMG" "$@"
}

if out=$(tf . fmt -check -recursive -diff -no-color 2>&1); then
  ok 'terraform fmt'
else
  printf '%s\n' "$out"
  ko 'terraform fmt (run: terraform fmt -recursive)'
fi
for d in . hardened-server; do
  if ! out=$(tf "$d" init -backend=false -input=false -no-color -lockfile=readonly 2>&1); then
    printf '%s\n' "$out"
    ko "terraform init in $d"
    continue
  fi
  if out=$(tf "$d" validate -no-color 2>&1); then
    ok "terraform validate in $d"
  else
    printf '%s\n' "$out"
    ko "terraform validate in $d"
  fi
done

scripts=("$R"/hardened-server/*.sh "$R"/tests/*.sh)
for f in "${scripts[@]}"; do
  bash -n "$f" || ko "bash -n $f"
done
if command -v shellcheck >/dev/null; then
  if shellcheck -S warning "${scripts[@]}"; then ok 'shellcheck'; else ko 'shellcheck'; fi
else
  ko 'shellcheck not installed'
fi

for t in tf-test.sh versions-test.sh security-check.sh; do
  if bash "$R/tests/$t" "$R"; then ok "tests/$t"; else ko "tests/$t"; fi
done
for t in "$R"/tests/*-test.sh; do
  case ${t##*/} in tf-test.sh | versions-test.sh | check-test.sh) continue ;; esac
  if bash "$t" "$R"; then ok "tests/${t##*/}"; else ko "tests/${t##*/}"; fi
done

[ "$fail" -eq 0 ] && echo 'check: all passed' || echo 'check: FAILED'
exit "$fail"
