# The instance HTTPS egress rule without count, as the module had it before create_vpc_endpoints.
resource "aws_vpc_security_group_egress_rule" "instance_https_out" {
  security_group_id = "sg-0123456789abcdef0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"
}
