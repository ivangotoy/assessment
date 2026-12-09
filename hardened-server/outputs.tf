data "aws_region" "current" {}

output "alb_dns_name" {
  description = "DNS name of the ALB: open http://<alb_dns_name>/ (https:// when acm_certificate_arn is set)"
  value       = aws_lb.assessment_alb.dns_name
}

output "instance_id" {
  description = "ID of the hardened instance"
  value       = aws_instance.assessment_instance.id
}

output "ssm_start_session" {
  description = "Command that opens a shell on the instance through SSM Session Manager"
  value       = "aws ssm start-session --target ${aws_instance.assessment_instance.id} --region ${data.aws_region.current.name}"
}
