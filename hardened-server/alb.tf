resource "aws_lb" "assessment_alb" {
  name                       = "assessment-alb"
  load_balancer_type         = "application"
  internal                   = false
  subnets                    = var.alb_subnet_ids
  drop_invalid_header_fields = true

  security_groups = [
    aws_security_group.alb_sg.id
  ]
}

resource "aws_lb_target_group" "assessment_tg" {
  name     = "assessment-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = var.vpc_id

  health_check {
    enabled             = true
    interval            = 30
    path                = "/index.html"
    port                = "80"
    protocol            = "HTTP"
    matcher             = "200-299"
    healthy_threshold   = 2
    unhealthy_threshold = 2
    timeout             = 3
  }
}

# Plain HTTP forwards only while no certificate is set; with acm_certificate_arn it redirects to HTTPS.
resource "aws_lb_listener" "assessment_frontend" {
  load_balancer_arn = aws_lb.assessment_alb.arn
  port              = 80
  protocol          = "HTTP"

  dynamic "default_action" {
    for_each = var.acm_certificate_arn == null ? [1] : []
    content {
      type             = "forward"
      target_group_arn = aws_lb_target_group.assessment_tg.arn
    }
  }

  dynamic "default_action" {
    for_each = var.acm_certificate_arn == null ? [] : [1]
    content {
      type = "redirect"
      redirect {
        port        = "443"
        protocol    = "HTTPS"
        status_code = "HTTP_301"
      }
    }
  }
}

resource "aws_lb_listener" "assessment_https" {
  count             = var.acm_certificate_arn == null ? 0 : 1
  load_balancer_arn = aws_lb.assessment_alb.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = var.acm_certificate_arn

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.assessment_tg.arn
  }
}

resource "aws_lb_target_group_attachment" "assessment_instance_attachment" {
  target_group_arn = aws_lb_target_group.assessment_tg.arn
  target_id        = aws_instance.assessment_instance.id
  port             = 80
}
