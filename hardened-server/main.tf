# Current Amazon Linux 2023 image, published by AWS as a public SSM parameter (insecure_value is not secret).
# Read only when ami_id does not pin the image (null or "" leaves it unpinned, as coalesce did).
locals {
  ami_pinned = var.ami_id != null && var.ami_id != ""
}

data "aws_ssm_parameter" "al2023_ami" {
  count = local.ami_pinned ? 0 : 1
  name  = var.ami_ssm_parameter
}

resource "aws_iam_role" "ssm_role" {
  name = "my-ssm-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Action = "sts:AssumeRole",
        Effect = "Allow",
        Principal = {
          Service = "ec2.amazonaws.com"
        },
      },
    ],
  })
}

# The instance only needs the SSM agent permissions, not the human-user session policy.
resource "aws_iam_role_policy_attachment" "ssm_role_policy_attachment" {
  role       = aws_iam_role.ssm_role.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "ssm_instance_profile" {
  name = "my-ssm-instance-profile"
  role = aws_iam_role.ssm_role.name
}

resource "aws_instance" "assessment_instance" {
  ami                         = local.ami_pinned ? var.ami_id : data.aws_ssm_parameter.al2023_ami[0].insecure_value
  instance_type               = var.instance_type
  subnet_id                   = var.instance_subnet_id
  vpc_security_group_ids      = [aws_security_group.instance_sg.id]
  associate_public_ip_address = var.associate_public_ip
  iam_instance_profile        = aws_iam_instance_profile.ssm_instance_profile.name

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    encrypted = true
  }

  user_data = file("${path.module}/userdata.sh")

  tags = {
    Name   = "Hardened-prod-instance",
    Backup = "true"
  }
}

resource "aws_security_group" "alb_sg" {
  name        = "assessment_alb_sg"
  description = "Security group for ALB"
  vpc_id      = var.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "alb_http_in" {
  security_group_id = aws_security_group.alb_sg.id
  description       = "HTTP from the internet"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_ingress_rule" "alb_https_in" {
  count             = var.acm_certificate_arn == null ? 0 : 1
  security_group_id = aws_security_group.alb_sg.id
  description       = "HTTPS from the internet"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_egress_rule" "alb_to_instance" {
  security_group_id            = aws_security_group.alb_sg.id
  description                  = "HTTP to the instance only"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.instance_sg.id
}

resource "aws_security_group" "instance_sg" {
  name        = "assessment_instance_sg"
  description = "Security group for EC2 instance"
  vpc_id      = var.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "instance_from_alb" {
  security_group_id            = aws_security_group.instance_sg.id
  description                  = "HTTP from the ALB only"
  ip_protocol                  = "tcp"
  from_port                    = 80
  to_port                      = 80
  referenced_security_group_id = aws_security_group.alb_sg.id
}

# Without the VPC endpoints the instance reaches SSM and the package repositories over the internet.
resource "aws_vpc_security_group_egress_rule" "instance_https_out" {
  count             = var.create_vpc_endpoints ? 0 : 1
  security_group_id = aws_security_group.instance_sg.id
  description       = "HTTPS to SSM endpoints and package repositories"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
