# Opt-in VPC endpoints: SSM works and packages update without a NAT gateway or internet egress.
locals {
  ssm_endpoint_services = var.create_vpc_endpoints ? toset(["ssm", "ssmmessages", "ec2messages"]) : toset([])
}

resource "aws_security_group" "endpoints_sg" {
  count       = var.create_vpc_endpoints ? 1 : 0
  name        = "assessment_endpoints_sg"
  description = "Security group for the SSM VPC endpoints"
  vpc_id      = var.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "endpoints_from_instance" {
  count                        = var.create_vpc_endpoints ? 1 : 0
  security_group_id            = aws_security_group.endpoints_sg[0].id
  description                  = "HTTPS from the instance only"
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  referenced_security_group_id = aws_security_group.instance_sg.id
}

resource "aws_vpc_endpoint" "ssm" {
  for_each            = local.ssm_endpoint_services
  vpc_id              = var.vpc_id
  service_name        = "com.amazonaws.${data.aws_region.current.name}.${each.key}"
  vpc_endpoint_type   = "Interface"
  subnet_ids          = [var.instance_subnet_id]
  security_group_ids  = [aws_security_group.endpoints_sg[0].id]
  private_dns_enabled = true

  lifecycle {
    precondition {
      condition     = length(var.instance_route_table_ids) > 0
      error_message = "create_vpc_endpoints needs instance_route_table_ids for the S3 gateway endpoint (package updates)."
    }
  }
}

# Amazon Linux package repositories are served from S3.
resource "aws_vpc_endpoint" "s3" {
  count             = var.create_vpc_endpoints ? 1 : 0
  vpc_id            = var.vpc_id
  service_name      = "com.amazonaws.${data.aws_region.current.name}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = var.instance_route_table_ids
}

resource "aws_vpc_security_group_egress_rule" "instance_to_endpoints" {
  count                        = var.create_vpc_endpoints ? 1 : 0
  security_group_id            = aws_security_group.instance_sg.id
  description                  = "HTTPS to the SSM VPC endpoints"
  ip_protocol                  = "tcp"
  from_port                    = 443
  to_port                      = 443
  referenced_security_group_id = aws_security_group.endpoints_sg[0].id
}

resource "aws_vpc_security_group_egress_rule" "instance_to_s3" {
  count             = var.create_vpc_endpoints ? 1 : 0
  security_group_id = aws_security_group.instance_sg.id
  description       = "HTTPS to S3 (package repositories) through the gateway endpoint"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  prefix_list_id    = aws_vpc_endpoint.s3[0].prefix_list_id
}
