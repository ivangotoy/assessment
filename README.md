> 🏠 **Home:** [git.digtvbg.com/ivangotoy/assessment](https://git.digtvbg.com/ivangotoy/assessment)\
> 🔄 **Mirror:** [github.com/ivangotoy/assessment](https://github.com/ivangotoy/assessment) (read-only)

# assessment

Used for educational and assessment purposes only, no liability taken or given.


1. SSHD - disabled

3. Application LB - deployed

4. Latest kernel - deployed

5. AWS WAF v2 - deployed on ALB

6. AWS SSM - operational

7. AIDE - deployed

8. SElinux - enforcing

Usage:

- copy backend.hcl.example to backend.hcl and hardened-server/terraform.tfvars.example to terraform.tfvars, fill in your own values (both files are gitignored)
- terraform init -backend-config=backend.hcl
- the instance gets no public IP by default: its subnet needs a NAT gateway or VPC endpoints (ssm, ssmmessages, ec2messages, S3) for SSM and package updates, or set associate_public_ip = true
- set acm_certificate_arn to serve HTTPS; HTTP then redirects to HTTPS
- tests/security-check.sh runs static checks (needs trivy)

TODO:

- custom AMI / dockerize - musl based for even less attack vectors

- aws shield

- aws guardduty

- aws inspector

- cloudwatch alarms and cloudtrail

- sns on events

- crowdsec https://www.crowdsec.net/blog/protect-your-applications-with-aws-waf-and-crowdsec
