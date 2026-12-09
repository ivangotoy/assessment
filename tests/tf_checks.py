"""Assertions over `terraform test -json -verbose` output (run by tests/tf-test.sh).

Every check names a run block of hardened-server/tftests/*.tftest.hcl. It passes only when that run
passed and the planned (command = plan) or applied (command = apply) values show the behaviour.
"""
import json
import sys

RUNS = {}


def load(path):
    with open(path) as f:
        for line in f:
            try:
                d = json.loads(line)
            except ValueError:
                continue
            name = d.get("@testrun")
            if not name:
                continue
            r = RUNS.setdefault(name, {"errors": []})
            t = d.get("type")
            if t == "test_run" and d["test_run"].get("progress") == "complete":
                r["status"] = d["test_run"].get("status")
            elif t == "test_plan":
                r["plan"] = d["test_plan"]
            elif t == "test_state":
                r["state"] = d["test_state"]
            elif t == "diagnostic" and d["diagnostic"].get("severity") == "error":
                r["errors"].append(d["@message"] + ": " + d["diagnostic"].get("detail", ""))


def change(run, address):
    for rc in RUNS[run]["plan"]["resource_changes"]:
        if rc["address"] == address:
            return rc
    raise KeyError(address)


def after(run, address):
    return change(run, address)["change"]["after"]


def actions(run, address):
    return change(run, address)["change"]["actions"]


def planned_addresses(run):
    return {rc["address"] for rc in RUNS[run]["plan"]["resource_changes"]}


def output(run, name):
    return RUNS[run]["state"]["outputs"][name]["value"]


def state_values(run, address):
    for res in RUNS[run]["state"]["root_module"].get("resources", []):
        if res["address"] == address:
            return res["values"]
    raise KeyError(address)


MOCK_INSTANCE_ID = "i-0123456789abcdef0"
MOCK_ALB_DNS = "assessment-alb-123456789.us-east-1.elb.amazonaws.com"

CHECKS = [
    ("outputs", "output alb_dns_name is the ALB DNS name",
     lambda: output("outputs", "alb_dns_name") == MOCK_ALB_DNS),
    ("outputs", "output instance_id is the instance id",
     lambda: output("outputs", "instance_id") == MOCK_INSTANCE_ID),
    ("outputs", "output ssm_start_session is the ready session command",
     lambda: output("outputs", "ssm_start_session")
     == "aws ssm start-session --target %s --region us-east-1" % MOCK_INSTANCE_ID),    ("ami_current", "instance image is the current image from the SSM parameter",
     lambda: after("ami_current", "aws_instance.assessment_instance")["ami"] == "ami-0aaaaaaaaaaaaaaa1"),
    ("ami_pinned", "ami_id pins the instance image",
     lambda: after("ami_pinned", "aws_instance.assessment_instance")["ami"] == "ami-0bbbbbbbbbbbbbbb2"),    ("ami_empty", "ami_id = \"\" takes the current image, as null does",
     lambda: after("ami_empty", "aws_instance.assessment_instance")["ami"] == "ami-0aaaaaaaaaaaaaaa1"),
    ("waf_rate_default", "WAF blocks a source IP above 2000 requests in 5 minutes by default",
     lambda: [(r["name"], r["action"][0]["block"] != [], r["statement"][0]["rate_based_statement"][0]["limit"],
               r["statement"][0]["rate_based_statement"][0]["aggregate_key_type"])
              for r in after("waf_rate_default", "aws_wafv2_web_acl.nginx_waf")["rule"] if r["name"] == "rate-limit"]
     == [("rate-limit", True, 2000, "IP")]),
    ("waf_rate_off", "waf_rate_limit = 0 removes the rate rule",
     lambda: [r["name"] for r in after("waf_rate_off", "aws_wafv2_web_acl.nginx_waf")["rule"]]
     == ["AWS-AWSManagedRulesCommonRuleSet"]),
    ("waf_rate_invalid", "waf_rate_limit below 100 is refused", lambda: True),    ("instance_type", "instance_type sets the instance size",
     lambda: after("instance_type", "aws_instance.assessment_instance")["instance_type"] == "t3.small"),    ("endpoints_off", "by default no endpoints and the instance sends HTTPS to the internet",
     lambda: after("endpoints_off", "aws_vpc_security_group_egress_rule.instance_https_out[0]")["cidr_ipv4"] == "0.0.0.0/0"
     and not [a for a in planned_addresses("endpoints_off") if a.startswith("aws_vpc_endpoint.")]),
    ("endpoints_on", "create_vpc_endpoints adds ssm, ssmmessages and ec2messages interface endpoints in the instance subnet",
     lambda: sorted((a["service_name"], a["vpc_endpoint_type"], a["private_dns_enabled"], tuple(a["subnet_ids"]))
                    for a in (after("endpoints_on", 'aws_vpc_endpoint.ssm["%s"]' % s) for s in ("ssm", "ssmmessages", "ec2messages")))
     == [("com.amazonaws.us-east-1.%s" % s, "Interface", True, ("subnet-0123456789abcdef0",)) for s in ("ec2messages", "ssm", "ssmmessages")]),
    ("endpoints_on", "create_vpc_endpoints adds the S3 gateway endpoint on the given route tables",
     lambda: (after("endpoints_on", "aws_vpc_endpoint.s3[0]")["vpc_endpoint_type"],
              after("endpoints_on", "aws_vpc_endpoint.s3[0]")["route_table_ids"]) == ("Gateway", ["rtb-0123456789abcdef0"])),
    ("endpoints_on", "with endpoints the instance has no internet egress, only HTTPS to the endpoints and S3",
     lambda: ("aws_vpc_security_group_egress_rule.instance_https_out[0]" not in planned_addresses("endpoints_on")
     or actions("endpoints_on", "aws_vpc_security_group_egress_rule.instance_https_out[0]") == ["delete"])
     and actions("endpoints_on", "aws_vpc_security_group_egress_rule.instance_to_endpoints[0]") == ["create"]
     and after("endpoints_on", "aws_vpc_security_group_egress_rule.instance_to_s3[0]")["from_port"] == 443),
    ("endpoints_no_route_tables", "create_vpc_endpoints without route tables is refused", lambda: True),    ("endpoints_off", "WAF logging is off by default",
     lambda: not [a for a in planned_addresses("endpoints_off") if "aws_cloudwatch_log_group" in a or "logging_configuration" in a]),
    ("waf_logging_on", "waf_log_retention_days logs the WAF to aws-waf-logs-assessment with that retention",
     lambda: (state_values("waf_logging_on", "aws_cloudwatch_log_group.waf[0]")["name"],
              state_values("waf_logging_on", "aws_cloudwatch_log_group.waf[0]")["retention_in_days"],
              state_values("waf_logging_on", "aws_wafv2_web_acl_logging_configuration.waf[0]")["log_destination_configs"])
     == ("aws-waf-logs-assessment", 30, ["arn:aws:logs:us-east-1:123456789012:log-group:aws-waf-logs-assessment"])),
    ("waf_logging_invalid", "a retention CloudWatch does not offer is refused", lambda: True),    ("endpoints_off", "alerts are off by default",
     lambda: not [a for a in planned_addresses("endpoints_off") if "aws_sns_" in a or "metric_alarm" in a]),
    ("alerts_on", "alert_email subscribes the address to the alert topic, encrypted with the alerts key",
     lambda: (state_values("alerts_on", "aws_sns_topic_subscription.alerts_email[0]")["protocol"],
              state_values("alerts_on", "aws_sns_topic_subscription.alerts_email[0]")["endpoint"],
              state_values("alerts_on", "aws_sns_topic.alerts[0]")["kms_master_key_id"])
     == ("email", "ops@example.com", "arn:aws:kms:us-east-1:123456789012:key/0123456789abcdef")),
    ("alerts_on", "the alerts key lets CloudWatch alarms of this account encrypt to the topic, rotation on",
     lambda: (lambda k, p: k["enable_key_rotation"] is True and [
         (st["Principal"], sorted(st["Action"]), st.get("Condition")) for st in p["Statement"] if st["Sid"] == "CloudWatchAlarms"]
         == [({"Service": "cloudwatch.amazonaws.com"}, ["kms:Decrypt", "kms:GenerateDataKey*"],
              {"StringEquals": {"aws:SourceAccount": "123456789012"}})])(
         state_values("alerts_on", "aws_kms_key.alerts[0]"),
         json.loads(state_values("alerts_on", "aws_kms_key.alerts[0]")["policy"]))),
    ("alerts_on", "alarm on ALB unhealthy hosts of this target group notifies the topic",
     lambda: (lambda a: (a["metric_name"], a["dimensions"], a["alarm_actions"]))(
         state_values("alerts_on", "aws_cloudwatch_metric_alarm.alb_unhealthy_hosts[0]"))
     == ("UnHealthyHostCount", {"LoadBalancer": "app/assessment-alb/0123456789abcdef", "TargetGroup": "targetgroup/assessment-tg/0123456789abcdef"},
         ["arn:aws:sns:us-east-1:123456789012:assessment-alerts"])),
    ("alerts_on", "alarm on the instance status check notifies the topic",
     lambda: (lambda a: (a["metric_name"], a["dimensions"], a["alarm_actions"]))(
         state_values("alerts_on", "aws_cloudwatch_metric_alarm.instance_status_check[0]"))
     == ("StatusCheckFailed", {"InstanceId": MOCK_INSTANCE_ID}, ["arn:aws:sns:us-east-1:123456789012:assessment-alerts"])),
    ("egress_upgrade", "the existing instance egress rule becomes instance_https_out[0] without being recreated",
     lambda: (change("egress_upgrade", "aws_vpc_security_group_egress_rule.instance_https_out[0]").get("previous_address"),
              "create" in actions("egress_upgrade", "aws_vpc_security_group_egress_rule.instance_https_out[0]")
              or "delete" in actions("egress_upgrade", "aws_vpc_security_group_egress_rule.instance_https_out[0]"))
     == ("aws_vpc_security_group_egress_rule.instance_https_out", False)),
    ("users_upgrade", "existing users ivan1 and assessment move into session_users without being recreated",
     lambda: [(change("users_upgrade", 'aws_iam_user.session["%s"]' % u).get("previous_address"),
               "delete" in actions("users_upgrade", 'aws_iam_user.session["%s"]' % u)
               or "create" in actions("users_upgrade", 'aws_iam_user.session["%s"]' % u)) for u in ("ivan1", "assessment")]
     == [("aws_iam_user.ivan1", False), ("aws_iam_user.assessment", False)]),
    ("users_custom", "session_users sets the users of the session group",
     lambda: state_values("users_custom", "aws_iam_group_membership.ssm_session_users")["users"] == ["alice"]
     and output("users_custom", "session_users") == ["alice"]
     and RUNS["users_custom"]["state"]["outputs"].get("ivan1_user", {}).get("value") is None),
    ("region_from_provider", "session policy ARNs use the provider region, not var.aws_region",
     lambda: (lambda p: (p["Statement"][0]["Resource"][1], p["Statement"][2]["Resource"]))(
         json.loads(state_values("region_from_provider", "aws_iam_policy.ssm_session_manager_policy")["policy"]))
     == ("arn:aws:ssm:us-east-1:123456789012:document/SSM-SessionManagerRunShell",
         "arn:aws:ssm:us-east-1:123456789012:session/${aws:username}-*")),
    ("outputs", "default users ivan1 and assessment, old outputs kept",
     lambda: output("outputs", "session_users") == ["assessment", "ivan1"]
     and output("outputs", "ivan1_user") == "ivan1" and output("outputs", "assessment_user") == "assessment"),
]


def main():
    load(sys.argv[1])
    failed = 0
    for run, what, fn in CHECKS:
        r = RUNS.get(run)
        if r is None:
            ok, why = False, "run block did not run"
        elif r.get("status") != "pass":
            ok, why = False, "run status %s %s" % (r.get("status"), " | ".join(r["errors"])[:400])
        else:
            try:
                ok, why = bool(fn()), ""
            except (KeyError, IndexError, TypeError) as e:
                ok, why = False, "missing %s" % e
        print("%s %s: %s%s" % ("PASS" if ok else "FAIL", run, what, (" (" + why + ")") if why else ""))
        failed += not ok
    # Run blocks without an entry in CHECKS (e.g. the "before" fixtures) must pass too.
    checked = {run for run, _, _ in CHECKS}
    for run in sorted(set(RUNS) - checked):
        if RUNS[run].get("status") != "pass":
            print("FAIL %s: run block failed (status %s %s)"
                  % (run, RUNS[run].get("status"), " | ".join(RUNS[run]["errors"])[:400]))
            failed += 1
    print("tf-test: %d checks, %d run blocks, %d failed" % (len(CHECKS), len(RUNS), failed))
    return 1 if failed or not CHECKS else 0


if __name__ == "__main__":
    sys.exit(main())
