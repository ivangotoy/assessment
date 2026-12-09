#!/bin/bash
# Static security checks for this Terraform tree.
# Usage: tests/security-check.sh [repo dir]   (needs trivy for the misconfig check)
set -u
R=${1:-$(cd "$(dirname "$0")/.." && pwd)}
HS=$R/hardened-server
fail=0
ok() { printf 'PASS %s\n' "$1"; }
ko() { printf 'FAIL %s\n' "$1"; fail=1; }

# 1. No account-specific identifiers in the tree: VPC, subnet ids, key pairs, state bucket and lock table.
if grep -rnE '\b(vpc|subnet)-[0-9a-f]{8,17}\b' --include='*.tf' "$R" >/dev/null; then
  ko 'hard-coded vpc-/subnet- ids in *.tf'
else ok 'no hard-coded vpc-/subnet- ids in *.tf'; fi
if grep -nE '^[[:space:]]*key_name[[:space:]]*=' "$HS"/*.tf >/dev/null; then
  ko 'instance still names an SSH key pair'
else ok 'no SSH key pair on the instance'; fi
if grep -nE '^[[:space:]]*(bucket|dynamodb_table)[[:space:]]*=' "$R/backend.tf" >/dev/null; then
  ko 'backend.tf names the state bucket or lock table'
else ok 'backend.tf leaves bucket and lock table to -backend-config'; fi
grep -nE '^[[:space:]]*encrypt[[:space:]]*=[[:space:]]*true' "$R/backend.tf" >/dev/null \
  && ok 'state encryption kept on' || ko 'state encryption not set in backend.tf'

# 2. IAM: StartSession never on "*", instance role does not carry the human-user policy, no user attachments.
# Every line of the Resource list, up to its closing bracket (or the one line of a plain string).
st=$(awk '/"ssm:StartSession"/{f=1}
  f && !r && /Resource/{r=1; print; if ($0 !~ /\[/ || $0 ~ /\]/) exit; next}
  r{print; if ($0 ~ /\]/) exit}' "$HS/iam.tf")
case "$st" in
  *'"*"'*|'') ko "ssm:StartSession resource is not scoped (${st:-none})" ;;
  *) ok 'ssm:StartSession scoped to named resources' ;;
esac
if grep -nE 'policy_arn[[:space:]]*=.*policy/SSMSessionManagerPolicy' "$HS/main.tf" >/dev/null; then
  ko 'instance role carries the human-user SSM policy'
else ok 'instance role does not carry the human-user SSM policy'; fi
grep -q 'policy/AmazonSSMManagedInstanceCore' "$HS/main.tf" \
  && ok 'instance role uses AmazonSSMManagedInstanceCore' || ko 'instance role lacks AmazonSSMManagedInstanceCore'
if grep -q 'aws_iam_user_policy_attachment' "$HS"/*.tf; then
  ko 'policy attached directly to IAM users'
else ok 'policies attached through a group'; fi

# 3. Instance exposure: public IP off unless asked for.
d=$(awk '/variable "associate_public_ip"/{f=1} f&&/default/{print; exit}' "$HS/variables.tf")
case "$d" in
  *false*) ok 'associate_public_ip defaults to false' ;;
  *) ko 'instance gets a public IP by default' ;;
esac

# 4. trivy misconfig: only the accepted findings may remain, with the defaults and with every opt-in on.
#    AWS-0053 internet-facing ALB (by design), AWS-0054 plain HTTP listener while no certificate is set,
#    AWS-0104 once: instance egress tcp/443 to the internet for SSM and package repositories,
#    AWS-0123 no MFA condition on the session group (owner decision, see the repo handoff),
#    AWS-0017 (opt-in WAF logging) log group encrypted by CloudWatch Logs, not with an own KMS key (owner decision).
# trivy_ids <args...>: sorted ids of the failed misconfigurations
trivy_ids() {
  trivy config --quiet --format json "$@" 2>/dev/null | python3 -I -c '
import json,sys
d=json.load(sys.stdin)
ids=[]
for r in d.get("Results") or []:
    for m in r.get("Misconfigurations") or []:
        if m.get("Status")=="FAIL":
            ids.append(m.get("ID") or m.get("AVDID"))
print(" ".join(sorted(ids)))'
}
if ! command -v trivy >/dev/null; then
  ko 'trivy not installed: misconfig check did not run'
else
  got=$(trivy_ids "$R")
  want='AWS-0053 AWS-0054 AWS-0104 AWS-0123'
  [ "$got" = "$want" ] && ok "trivy misconfig only accepted ids ($got)" \
    || ko "trivy misconfig ids: got [$got] want [$want]"
  V=$(mktemp -d) || exit 1
  trap 'rm -rf "$V"' EXIT
  cat >"$V/opt-in.tfvars" <<'EOF'
aws_account_id           = "123456789012"
vpc_id                   = "vpc-0123456789abcdef0"
alb_subnet_ids           = ["subnet-0123456789abcdef0", "subnet-0fedcba9876543210"]
instance_subnet_id       = "subnet-0123456789abcdef0"
acm_certificate_arn      = "arn:aws:acm:us-east-1:123456789012:certificate/00000000-0000-0000-0000-000000000000"
create_vpc_endpoints     = true
instance_route_table_ids = ["rtb-0123456789abcdef0"]
waf_log_retention_days   = 30
alert_email              = "ops@example.com"
EOF
  got=$(trivy_ids --tf-vars "$V/opt-in.tfvars" "$HS")
  want='AWS-0017 AWS-0053 AWS-0123'
  [ "$got" = "$want" ] && ok "trivy misconfig with every opt-in on: only accepted ids ($got)" \
    || ko "trivy misconfig with every opt-in on: got [$got] want [$want]"
fi

exit "$fail"
