# Changelog

## Unreleased

- userdata: a failed step no longer ends in `userdata-end` and a reboot; all remaining steps still run, then the script logs `userdata-failed:` with the failed steps and exits 1. Applies to new instances; a changed `userdata.sh` stops and starts an existing instance on the next apply.
- With `ami_id` set, the image SSM parameter is no longer read.
- `userdata.sh` is read relative to the module (`path.module`), so `hardened-server/` works when another configuration calls it; `tests/module-test.sh` checks that.
- The session policy ARNs take the region of the AWS provider; `aws_region` is no longer used (still accepted, so existing tfvars files keep working).
- Tests: `security-check.sh` also runs `trivy config` with every opt-in on; accepted there: AWS-0017 (the WAF log group uses CloudWatch Logs encryption, not an own KMS key).
- Tests: new `harness-test.sh` proves that `tf-test.sh`, `security-check.sh`, `docs-test.sh`, `check-test.sh` and the docker tests fail on trees that break what they guard.
- Tests: `check-test.sh` also requires the fmt diff to name the badly formatted file.
- Tests: `versions-test.sh` and `userdata-test.sh` fail instead of skipping when docker is missing, so `check.sh` no longer reports all passed without them.
- Tests: `docs-test.sh` counts a variable as optional only for a `default =` attribute, not the word in a description.
- Tests: `security-check.sh` reads the whole StartSession resource list, so `"*"` on any line fails it.
- Tests: `tf-test.sh` fails when any `terraform test` run block fails, also one without a check in `tf_checks.py`.
- New variable `session_users` (default `["ivan1", "assessment"]`) and output `session_users`; the users moved to `aws_iam_user.session[...]` with `moved` blocks, so existing users are kept, not recreated. Outputs `ivan1_user` and `assessment_user` stay (null when the user is not in the list).
- Opt-in alerts (`alert_email`): SNS topic encrypted with a customer managed KMS key (the AWS managed `alias/aws/sns` key does not let CloudWatch alarms publish) with a mail subscription, CloudWatch alarms on ALB unhealthy hosts and the instance status check.
- Opt-in WAF logging to the CloudWatch log group `aws-waf-logs-assessment` (`waf_log_retention_days`).
- Opt-in VPC endpoints (`create_vpc_endpoints`, `instance_route_table_ids`): SSM interface endpoints and an S3 gateway endpoint; the instance then sends HTTPS only to them instead of `0.0.0.0/0`.
- userdata: AIDE now gets its baseline (`aide --init`) and a daily check through cron, crond is enabled, and the first-boot output is kept in `/var/log/userdata.log`. Applies to new instances.
- New variable `instance_type` (default `t2.micro`, as before).
- WAF rate rule: a source IP above `waf_rate_limit` requests in 5 minutes (default 2000, `0` = off) is blocked.
- The instance image comes from the Amazon Linux 2023 public SSM parameter instead of a fixed image id; new variables `ami_id` (pin) and `ami_ssm_parameter`. Without `ami_id`, an apply after AWS publishes a newer image replaces the instance.
- `hardened-server/versions.tf`: Terraform >= 1.7 and AWS provider ~> 5.38 are required; `tests/versions-test.sh` checks that 1.6 is refused and 1.7 inits and validates. The terraform tests live in `hardened-server/tftests/` (need Terraform >= 1.11), so `init` and `validate` of the module on older releases do not parse them.
- New outputs `alb_dns_name`, `instance_id` and `ssm_start_session`.
- `tests/check.sh` runs every check with one command; offline `terraform test` with a mocked AWS provider (`tests/tf-test.sh`).
- README: what the module builds, requirements, inputs and outputs tables, checks; `tests/docs-test.sh` keeps the tables in line with the module.
