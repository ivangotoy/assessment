#!/bin/bash
# Behaviour test: hardened-server/ must init and validate when another configuration calls it as a module
# (README: the root module is meant to call it), so its files must be read relative to path.module.
# Usage: tests/module-test.sh [repo dir]
#   Terraform: TERRAFORM=<binary>, else terraform on PATH, else docker image TF_IMAGE (default hashicorp/terraform:1.17.1)
set -u
R=$(cd "${1:-$(dirname "$0")/..}" && pwd)
IMG=${TF_IMAGE:-hashicorp/terraform:1.17.1}
[ -z "${TERRAFORM:-}" ] && command -v terraform >/dev/null && TERRAFORM=$(command -v terraform)
W=$(mktemp -d) || exit 1
trap 'rm -rf "$W"' EXIT
cp -R "$R/hardened-server" "$W/"
rm -rf "$W/hardened-server/.terraform"
find "$W" \( -name '*.tfvars' -o -name '*.tfvars.json' -o -name backend.hcl \) -delete
mkdir "$W/caller"
# Same provider release as every other check.
cp "$R/hardened-server/.terraform.lock.hcl" "$W/caller/"
cat >"$W/caller/main.tf" <<'EOF'
module "hardened_server" {
  source             = "../hardened-server"
  aws_account_id     = "123456789012"
  vpc_id             = "vpc-0123456789abcdef0"
  alb_subnet_ids     = ["subnet-0123456789abcdef0", "subnet-0fedcba9876543210"]
  instance_subnet_id = "subnet-0123456789abcdef0"
}
EOF
tf() {
  if [ -n "${TERRAFORM:-}" ]; then
    (cd "$W/caller" && "$TERRAFORM" "$@")
    return
  fi
  if ! command -v docker >/dev/null; then
    echo 'neither terraform nor docker is installed'
    return 127
  fi
  local cache=()
  [ -n "${TF_PLUGIN_CACHE_DIR:-}" ] && cache=(-e TF_PLUGIN_CACHE_DIR=/cache -v "$TF_PLUGIN_CACHE_DIR:/cache")
  docker run --rm -u "$(id -u):$(id -g)" -e HOME=/w "${cache[@]}" -v "$W:/w" -w /w/caller "$IMG" "$@"
}
if out=$(tf init -backend=false -input=false -no-color -lockfile=readonly 2>&1) && out=$(tf validate -no-color 2>&1); then
  echo 'PASS module-test: hardened-server inits and validates as a module of another configuration'
  exit 0
fi
printf '%s\n' "$out" | tail -20
echo 'FAIL module-test: hardened-server does not validate as a module'
exit 1
