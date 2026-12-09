# Opt-in alerts: mail through SNS when the target is unhealthy or the instance fails its status checks.
# CloudWatch alarms cannot publish to a topic encrypted with the AWS managed alias/aws/sns key: its key
# policy does not admit CloudWatch. This customer managed key does.
resource "aws_kms_key" "alerts" {
  count               = var.alert_email == null ? 0 : 1
  description         = "Encrypts the assessment-alerts SNS topic"
  enable_key_rotation = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AccountAdmin"
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${var.aws_account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "CloudWatchAlarms"
        Effect    = "Allow"
        Principal = { Service = "cloudwatch.amazonaws.com" }
        Action    = ["kms:Decrypt", "kms:GenerateDataKey*"]
        Resource  = "*"
        Condition = { StringEquals = { "aws:SourceAccount" = var.aws_account_id } }
      }
    ]
  })
}

resource "aws_sns_topic" "alerts" {
  count             = var.alert_email == null ? 0 : 1
  name              = "assessment-alerts"
  kms_master_key_id = aws_kms_key.alerts[0].arn
}

resource "aws_sns_topic_subscription" "alerts_email" {
  count     = var.alert_email == null ? 0 : 1
  topic_arn = aws_sns_topic.alerts[0].arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_cloudwatch_metric_alarm" "alb_unhealthy_hosts" {
  count               = var.alert_email == null ? 0 : 1
  alarm_name          = "assessment-alb-unhealthy-hosts"
  alarm_description   = "The ALB target (the instance) failed its health check"
  namespace           = "AWS/ApplicationELB"
  metric_name         = "UnHealthyHostCount"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  dimensions = {
    LoadBalancer = aws_lb.assessment_alb.arn_suffix
    TargetGroup  = aws_lb_target_group.assessment_tg.arn_suffix
  }
  alarm_actions = [aws_sns_topic.alerts[0].arn]
  ok_actions    = [aws_sns_topic.alerts[0].arn]
}

resource "aws_cloudwatch_metric_alarm" "instance_status_check" {
  count               = var.alert_email == null ? 0 : 1
  alarm_name          = "assessment-instance-status-check"
  alarm_description   = "The instance failed an EC2 status check"
  namespace           = "AWS/EC2"
  metric_name         = "StatusCheckFailed"
  statistic           = "Maximum"
  period              = 60
  evaluation_periods  = 2
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  dimensions = {
    InstanceId = aws_instance.assessment_instance.id
  }
  alarm_actions = [aws_sns_topic.alerts[0].arn]
  ok_actions    = [aws_sns_topic.alerts[0].arn]
}
