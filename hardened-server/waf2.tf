resource "aws_wafv2_web_acl" "nginx_waf" {
  name  = "nginx-waf-acl"
  scope = "REGIONAL"
  default_action {
    allow {}
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "nginxWaf"
    sampled_requests_enabled   = true
  }

  rule {
    name     = "AWS-AWSManagedRulesCommonRuleSet"
    priority = 0
    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesCommonRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "AWSManagedRulesCommon"
      sampled_requests_enabled   = true
    }
  }

  # Blocks a source IP that sends more than waf_rate_limit requests in 5 minutes.
  dynamic "rule" {
    for_each = var.waf_rate_limit == 0 ? [] : [var.waf_rate_limit]
    content {
      name     = "rate-limit"
      priority = 1
      action {
        block {}
      }

      statement {
        rate_based_statement {
          limit              = rule.value
          aggregate_key_type = "IP"
        }
      }

      visibility_config {
        cloudwatch_metrics_enabled = true
        metric_name                = "rateLimit"
        sampled_requests_enabled   = true
      }
    }
  }
}

resource "aws_wafv2_web_acl_association" "nginx_waf_association" {
  resource_arn = aws_lb.assessment_alb.arn
  web_acl_arn  = aws_wafv2_web_acl.nginx_waf.arn
}

# Opt-in WAF logging; WAF needs the aws-waf-logs- name prefix.
resource "aws_cloudwatch_log_group" "waf" {
  count             = var.waf_log_retention_days == null ? 0 : 1
  name              = "aws-waf-logs-assessment"
  retention_in_days = var.waf_log_retention_days
}

resource "aws_wafv2_web_acl_logging_configuration" "waf" {
  count                   = var.waf_log_retention_days == null ? 0 : 1
  resource_arn            = aws_wafv2_web_acl.nginx_waf.arn
  log_destination_configs = [aws_cloudwatch_log_group.waf[0].arn]
}
