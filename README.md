> 🏠 **Home:** [git.digtvbg.com/ivangotoy/assessment](https://git.digtvbg.com/ivangotoy/assessment)\
> 🔄 **Mirror:** [github.com/ivangotoy/assessment](https://github.com/ivangotoy/assessment) (read-only)

# assessment

Terraform for a hardened single web server on AWS. Used for educational and assessment purposes only, no liability taken or given.

## What it builds

`hardened-server/` holds the module:

- one EC2 instance (the current Amazon Linux 2023 image from the AWS public SSM parameter, or the image pinned with `ami_id`) with an encrypted root disk, IMDSv2 only and no public IP by default; nginx serves the site
- an internet-facing Application Load Balancer in front of it; plain HTTP forwards to the instance, or redirects to HTTPS when `acm_certificate_arn` is set (TLS 1.2/1.3 policy)
- AWS WAF v2 on the ALB with the AWS managed common rule set and a rate limit per source IP (`waf_rate_limit`); optional request logging to CloudWatch Logs (`waf_log_retention_days`)
- security groups: the ALB takes HTTP/HTTPS from the internet and talks only to the instance on port 80; the instance takes port 80 only from the ALB and sends only HTTPS out
- shell access only through SSM Session Manager: the instance role has `AmazonSSMManagedInstanceCore`; the IAM users in `session_users` (default `ivan1` and `assessment`) are in the group `ssm-session-users`, which may start sessions on this instance only
- no SSH: no key pair, and the first boot removes the SSH server
- optional alerts (`alert_email`): an SNS topic, encrypted with its own KMS key that CloudWatch may use, mails when the ALB target is unhealthy or the instance fails an EC2 status check

`hardened-server/userdata.sh` runs once on the first boot: updates all packages, installs nginx, ansible, git, aide and cronie, sets SELinux to enforcing, sets the DEFAULT crypto policy, enables nginx, removes openssh-server, creates the AIDE baseline, installs a daily AIDE check (`/etc/cron.daily/aide-check`, results in `/var/log/aide-check.log`) and reboots. Its output goes to `/var/log/userdata.log`. When a step fails, the remaining steps still run, then the script logs `userdata-failed:` with the failed steps and exits 1 instead of rebooting, so cloud-init reports the failure. A changed `userdata.sh` makes the next apply stop and start the instance (AWS provider default), but the script does not run again there; it runs only on new instances.

`backend.tf` (repository root) configures the S3 state backend with encryption; the bucket and lock table come from `backend.hcl`.

## Requirements

- Terraform >= 1.7 and the AWS provider ~> 5.38 (`hardened-server/versions.tf`; the lock files pin 5.38.0); the tests in `hardened-server/tftests/` need Terraform >= 1.11
- an AWS account, a VPC with at least two subnets in different availability zones for the ALB, and a subnet for the instance
- a private instance subnet needs a NAT gateway or VPC endpoints (ssm, ssmmessages, ec2messages, S3) for SSM and package updates: set `create_vpc_endpoints = true` and `instance_route_table_ids` to create them (interface endpoints cost money per hour), or set `associate_public_ip = true`; the interface endpoints use private DNS, so the VPC needs DNS resolution and DNS hostnames enabled

## Usage

1. Copy `backend.hcl.example` to `backend.hcl` and `hardened-server/terraform.tfvars.example` to `hardened-server/terraform.tfvars`, and fill in your own values (both files are gitignored).
2. `terraform init -backend-config=backend.hcl`, then plan and apply.
3. Open the site at `http://<alb_dns_name>/` (`https://` with a certificate) and get a shell with the command in the `ssm_start_session` output.

The root module does not call `hardened-server/` yet; until it does, `terraform init`, `plan` and `apply` inside `hardened-server/` keep local state.

## Inputs

| Name | Type | Default | Description |
|---|---|---|---|
| `aws_account_id` | string | required | AWS account id, used in the session policy ARNs |
| `vpc_id` | string | required | VPC of the ALB, the instance and their security groups |
| `alb_subnet_ids` | list(string) | required | subnets of the ALB, at least two availability zones |
| `instance_subnet_id` | string | required | subnet of the instance |
| `aws_region` | string | `"us-east-1"` | not used: the region comes from the AWS provider configuration; kept so existing tfvars files still work |
| `associate_public_ip` | bool | `false` | give the instance a public IP (only for subnets without NAT or VPC endpoints) |
| `acm_certificate_arn` | string | `null` | ACM certificate for an HTTPS listener; when set, HTTP redirects to HTTPS |
| `ami_id` | string | `null` | pin the instance image; null takes the current image (a newer image replaces the instance on the next apply) |
| `ami_ssm_parameter` | string | `"/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"` | public SSM parameter that holds the current image id |
| `waf_rate_limit` | number | `2000` | WAF blocks a source IP above this many requests in 5 minutes; `0` turns the rule off (else 100 to 2000000000) |
| `waf_log_retention_days` | number | `null` | log WAF requests to the CloudWatch log group `aws-waf-logs-assessment`, kept this many days (a CloudWatch Logs retention value); `null` turns logging off |
| `alert_email` | string | `null` | mail address for alerts (SNS) when the ALB target is unhealthy or the instance fails a status check; `null` turns alerts off (AWS mails a confirmation link first) |
| `session_users` | list(string) | `["ivan1", "assessment"]` | IAM users created in the group `ssm-session-users`, which may open SSM sessions on the instance |
| `instance_type` | string | `"t2.micro"` | EC2 instance type |
| `create_vpc_endpoints` | bool | `false` | create VPC endpoints for SSM (ssm, ssmmessages, ec2messages) and S3; the instance then sends HTTPS only to them, not to the internet |
| `instance_route_table_ids` | list(string) | `[]` | route tables of the instance subnet, for the S3 gateway endpoint (needed with `create_vpc_endpoints`) |

## Outputs

| Name | Description |
|---|---|
| `alb_dns_name` | DNS name of the ALB |
| `instance_id` | ID of the instance |
| `ssm_start_session` | `aws ssm start-session` command for a shell on the instance |
| `session_users` | IAM users that may open SSM sessions |
| `ivan1_user` | name of the IAM user ivan1 (null when not in `session_users`) |
| `assessment_user` | name of the IAM user assessment (null when not in `session_users`) |

## Checks

`tests/check.sh` runs every check with one command and never uses AWS credentials:

- `terraform fmt -check`, `init -backend=false` and `validate` in the root and in `hardened-server/`
- `tests/tf-test.sh`: `terraform test` with a mocked AWS provider (`hardened-server/tftests/*.tftest.hcl`), then `tests/tf_checks.py` checks the plans and states (needs Terraform >= 1.11 or docker)
- `tests/versions-test.sh`: Terraform 1.6 must refuse the module and Terraform 1.7 must init and validate it (needs docker)
- `tests/userdata-test.sh`: runs `userdata.sh` in a throwaway container with stubbed package and service commands, once as it should run and once with a failing package update (needs docker)
- `tests/module-test.sh`: another configuration can call `hardened-server/` as a module (init and validate)
- `tests/harness-test.sh`: the test scripts fail on trees that break what they guard
- `tests/docs-test.sh`: the Inputs and Outputs tables and `terraform.tfvars.example` match the module
- `bash -n` and `shellcheck` on the scripts
- `tests/security-check.sh`: static security checks, including `trivy config` with only the accepted findings, with the defaults and with every opt-in on (AWS-0017: the WAF log group uses CloudWatch Logs encryption, not an own KMS key)

It uses `terraform` from `PATH` (or `TERRAFORM=<binary>`), else docker with `hashicorp/terraform:1.17.1` (`TF_IMAGE`). Needs python3, shellcheck, trivy and docker (`versions-test.sh` and `userdata-test.sh` always run in containers).

## TODO

- custom AMI / dockerize - musl based for even less attack vectors
- aws shield
- aws guardduty
- aws inspector
- cloudtrail
- crowdsec https://www.crowdsec.net/blog/protect-your-applications-with-aws-waf-and-crowdsec
