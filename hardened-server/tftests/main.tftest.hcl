# Offline tests: every AWS call is mocked (no credentials, nothing is created).
# Run them with tests/tf-test.sh, which also asserts over the plans and states (tests/tf_checks.py).
mock_provider "aws" {
  mock_resource "aws_lb" {
    defaults = {
      arn        = "arn:aws:elasticloadbalancing:us-east-1:123456789012:loadbalancer/app/assessment-alb/0123456789abcdef"
      arn_suffix = "app/assessment-alb/0123456789abcdef"
      dns_name   = "assessment-alb-123456789.us-east-1.elb.amazonaws.com"
    }
  }
  mock_resource "aws_lb_target_group" {
    defaults = {
      arn        = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/assessment-tg/0123456789abcdef"
      arn_suffix = "targetgroup/assessment-tg/0123456789abcdef"
    }
  }
  mock_resource "aws_wafv2_web_acl" {
    defaults = {
      arn = "arn:aws:wafv2:us-east-1:123456789012:regional/webacl/nginx-waf-acl/00000000-0000-0000-0000-000000000000"
    }
  }
  mock_resource "aws_iam_policy" {
    defaults = {
      arn = "arn:aws:iam::123456789012:policy/SSMSessionManagerPolicy"
    }
  }
  mock_resource "aws_instance" {
    defaults = {
      id  = "i-0123456789abcdef0"
      arn = "arn:aws:ec2:us-east-1:123456789012:instance/i-0123456789abcdef0"
    }
  }
  mock_data "aws_ssm_parameter" {
    defaults = {
      insecure_value = "ami-0aaaaaaaaaaaaaaa1"
    }
  }
  mock_resource "aws_vpc_endpoint" {
    defaults = {
      prefix_list_id = "pl-0123456789abcdef0"
    }
  }
  mock_resource "aws_cloudwatch_log_group" {
    defaults = {
      arn = "arn:aws:logs:us-east-1:123456789012:log-group:aws-waf-logs-assessment"
    }
  }
  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:us-east-1:123456789012:key/0123456789abcdef"
    }
  }
  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:123456789012:assessment-alerts"
    }
  }
  mock_data "aws_region" {
    defaults = {
      name = "us-east-1"
    }
  }
}

variables {
  aws_account_id     = "123456789012"
  vpc_id             = "vpc-0123456789abcdef0"
  alb_subnet_ids     = ["subnet-0123456789abcdef0", "subnet-0fedcba9876543210"]
  instance_subnet_id = "subnet-0123456789abcdef0"
}

run "outputs" {
  command = apply
}

run "ami_current" {
  command = plan
}

run "ami_pinned" {
  command = plan
  variables {
    ami_id = "ami-0bbbbbbbbbbbbbbb2"
  }
  assert {
    condition     = length(data.aws_ssm_parameter.al2023_ami) == 0
    error_message = "ami_id pins the image, so the SSM parameter must not be read."
  }
}

run "ami_empty" {
  command = plan
  variables {
    ami_id = ""
  }
}

run "waf_rate_default" {
  command = plan
}

run "waf_rate_off" {
  command = plan
  variables {
    waf_rate_limit = 0
  }
}

run "waf_rate_invalid" {
  command = plan
  variables {
    waf_rate_limit = 5
  }
  expect_failures = [var.waf_rate_limit]
}

run "instance_type" {
  command = plan
  variables {
    instance_type = "t3.small"
  }
}

run "endpoints_off" {
  command = plan
}

run "endpoints_on" {
  command = plan
  variables {
    create_vpc_endpoints     = true
    instance_route_table_ids = ["rtb-0123456789abcdef0"]
  }
}

run "endpoints_no_route_tables" {
  command = plan
  variables {
    create_vpc_endpoints = true
  }
  expect_failures = [aws_vpc_endpoint.ssm]
}

run "waf_logging_on" {
  command = apply
  variables {
    waf_log_retention_days = 30
  }
}

run "waf_logging_invalid" {
  command = plan
  variables {
    waf_log_retention_days = 2
  }
  expect_failures = [var.waf_log_retention_days]
}

run "alerts_on" {
  command = apply
  variables {
    alert_email = "ops@example.com"
  }
}

run "egress_before" {
  state_key = "egress_upgrade"
  module {
    source = "./tftests/fixtures/before-egress-count"
  }
}

run "egress_upgrade" {
  state_key = "egress_upgrade"
  command   = plan
}

run "users_before" {
  state_key = "users_upgrade"
  module {
    source = "./tftests/fixtures/before-session-users"
  }
}

run "users_upgrade" {
  state_key = "users_upgrade"
  command   = plan
}

run "users_custom" {
  command = apply
  variables {
    session_users = ["alice"]
  }
}

run "region_from_provider" {
  command = apply
  variables {
    aws_region = "eu-west-1"
  }
}
