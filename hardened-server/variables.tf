variable "aws_region" {
  description = "Not used: the region comes from the AWS provider configuration; kept so existing tfvars files still work"
  type        = string
  default     = "us-east-1"
}

variable "aws_account_id" {
  description = "The AWS Account ID"
  type        = string
}

variable "vpc_id" {
  description = "VPC that holds the ALB, the instance and their security groups"
  type        = string
}

variable "alb_subnet_ids" {
  description = "Subnets of the internet-facing ALB (at least two availability zones)"
  type        = list(string)
}

variable "instance_subnet_id" {
  description = "Subnet of the instance; without a public IP it needs a NAT gateway or VPC endpoints (ssm, ssmmessages, ec2messages, S3) for SSM and package updates"
  type        = string
}

variable "associate_public_ip" {
  description = "Give the instance a public IP (only for subnets without NAT or VPC endpoints)"
  type        = bool
  default     = false
}

variable "acm_certificate_arn" {
  description = "ACM certificate for an HTTPS listener; when set, HTTP redirects to HTTPS"
  type        = string
  default     = null
}

variable "ami_id" {
  description = "Pin the instance image; null takes the current image from ami_ssm_parameter (a newer image replaces the instance on the next apply)"
  type        = string
  default     = null
}

variable "ami_ssm_parameter" {
  description = "Public SSM parameter that holds the current image id"
  type        = string
  default     = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

variable "waf_rate_limit" {
  description = "WAF blocks a source IP above this many requests in 5 minutes; 0 turns the rule off"
  type        = number
  default     = 2000

  validation {
    condition     = var.waf_rate_limit == 0 || (var.waf_rate_limit >= 100 && var.waf_rate_limit <= 2000000000)
    error_message = "waf_rate_limit must be 0 (off) or 100 to 2000000000."
  }
}

variable "instance_type" {
  description = "EC2 instance type"
  type        = string
  default     = "t2.micro"
}

variable "create_vpc_endpoints" {
  description = "Create VPC endpoints for SSM (ssm, ssmmessages, ec2messages) and S3; the instance then sends HTTPS only to them, not to the internet"
  type        = bool
  default     = false
}

variable "instance_route_table_ids" {
  description = "Route tables of the instance subnet, for the S3 gateway endpoint (needed with create_vpc_endpoints)"
  type        = list(string)
  default     = []
}

variable "waf_log_retention_days" {
  description = "Log WAF requests to the CloudWatch log group aws-waf-logs-assessment, kept this many days; null turns logging off"
  type        = number
  default     = null

  validation {
    condition     = var.waf_log_retention_days == null || contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], coalesce(var.waf_log_retention_days, 0))
    error_message = "waf_log_retention_days must be null (off) or a CloudWatch Logs retention: 1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288 or 3653."
  }
}

variable "alert_email" {
  description = "Mail address for alerts (SNS) when the ALB target is unhealthy or the instance fails a status check; null turns alerts off. AWS mails a confirmation link first"
  type        = string
  default     = null
}

variable "session_users" {
  description = "IAM users created in the group ssm-session-users, which may open SSM sessions on the instance"
  type        = list(string)
  default     = ["ivan1", "assessment"]
}
