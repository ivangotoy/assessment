# Changelog

## Unreleased

- `hardened-server/versions.tf`: Terraform >= 1.7 and AWS provider ~> 5.38 are required.
- New outputs `alb_dns_name`, `instance_id` and `ssm_start_session`.
- `tests/check.sh` runs every check with one command; offline `terraform test` with a mocked AWS provider (`tests/tf-test.sh`).
- README: what the module builds, requirements, inputs and outputs tables, checks; `tests/docs-test.sh` keeps the tables in line with the module.
