#!/bin/bash
# Behaviour tests for the test scripts themselves: each must fail on a tree that breaks what it guards.
# Usage: tests/harness-test.sh [repo dir]   (needs what the tested scripts need: docker, python3, trivy)
set -u
R=$(cd "${1:-$(dirname "$0")/..}" && pwd)
W=$(mktemp -d) || exit 1
trap 'rm -rf "$W"' EXIT
fail=0

# copy <name>: copy of the repo without .git, terraform caches, tfvars or backend.hcl
copy() {
  rm -rf "${W:?}/$1"
  mkdir -p "$W/$1"
  cp -R "$R"/. "$W/$1"/
  rm -rf "$W/$1/.git"
  find "$W/$1" -name .terraform -type d -prune -exec rm -rf {} +
  find "$W/$1" \( -name '*.tfvars' -o -name '*.tfvars.json' -o -name backend.hcl \) -delete
}

# expect_fail <what> <output pattern> <command...>: the command must exit non-zero and print the pattern
expect_fail() {
  local what=$1 pat=$2 rc
  shift 2
  "$@" >"$W/out.log" 2>&1
  rc=$?
  if [ "$rc" -ne 0 ] && grep -qE -- "$pat" "$W/out.log"; then
    echo "PASS harness-test: $what"
  else
    tail -5 "$W/out.log"
    echo "FAIL harness-test: $what (rc=$rc)"
    fail=1
  fi
}

# tf-test.sh: a failing run block that tf_checks.py has no check for must still fail it.
copy tf
cat >>"$W/tf/hardened-server/tftests/main.tftest.hcl" <<'EOF'

run "harness_forced_failure" {
  command = plan
  assert {
    condition     = var.instance_type == "harness-never"
    error_message = "forced failure"
  }
}
EOF
expect_fail 'tf-test.sh fails when a run block fails' '^FAIL harness_forced_failure' \
  bash "$R/tests/tf-test.sh" "$W/tf"

# security-check.sh: "*" on any line of the StartSession resource list must fail it.
copy sec
python3 -I - "$W/sec/hardened-server/iam.tf" <<'PY'
import sys
p = sys.argv[1]
s = open(p).read()
old = "          aws_instance.assessment_instance.arn,\n"
assert old in s, "StartSession resource line not found"
open(p, "w").write(s.replace(old, old + '          "*",\n', 1))
PY
expect_fail 'security-check.sh fails on "*" in the StartSession resource list' '^FAIL ssm:StartSession' \
  bash "$R/tests/security-check.sh" "$W/sec"

# docs-test.sh: a required variable whose description says "default" is still required in the example.
copy docs
cat >>"$W/docs/hardened-server/variables.tf" <<'EOF'

variable "harness_required" {
  description = "Required, there is no default"
  type        = string
}
EOF
sed -i 's/^| `aws_account_id` |/| `harness_required` | string | required | test |\n&/' "$W/docs/README.md"
expect_fail 'docs-test.sh finds a required variable missing in terraform.tfvars.example' \
  "^FAIL terraform.tfvars.example sets every required variable \(missing \['harness_required'\]\)" \
  bash "$R/tests/docs-test.sh" "$W/docs"

# versions-test.sh and userdata-test.sh: without docker they cannot check anything and must fail, not pass.
mkdir -p "$W/nodocker"
for t in versions-test.sh userdata-test.sh; do
  expect_fail "$t fails without docker" 'docker not installed' \
    env PATH="$W/nodocker" "$BASH" "$R/tests/$t" "$R"
done

# check-test.sh: a check.sh whose fmt step fails without naming the bad file is no proof.
mkdir -p "$W/ct/hardened-server" "$W/ct/tests"
cp "$R/tests/check-test.sh" "$W/ct/tests/"
printf '#!/bin/bash\necho "FAIL terraform fmt (run: terraform fmt -recursive)"\necho "check: FAILED"\nexit 1\n' >"$W/ct/tests/check.sh"
expect_fail 'check-test.sh fails when the fmt failure does not name the bad file' '^FAIL check-test' \
  bash "$W/ct/tests/check-test.sh" "$W/ct"

exit "$fail"
