# Dedicated security group per service (not a shared one) so that revoking one service's
# access never affects another — the blast radius of a compromised task is exactly this SG.
resource "aws_security_group" "service" {
  name        = "${local.name_prefix}-svc"
  description = "Traffic allowed to/from the ${var.service_name} Fargate tasks (${var.environment})"
  vpc_id      = local.vpc_id

  tags = merge(local.common_tags, { Name = "${local.name_prefix}-svc" })

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_vpc_security_group_ingress_rule" "from_alb" {
  security_group_id            = aws_security_group.service.id
  referenced_security_group_id = local.alb_security_group_id
  from_port                    = var.container_port
  to_port                      = var.container_port
  ip_protocol                  = "tcp"
  description                  = "Shared ALB to ${var.service_name} on the container port"
  tags                         = local.common_tags
}

resource "aws_vpc_security_group_egress_rule" "all_outbound" {
  security_group_id = aws_security_group.service.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
  description       = "Tasks need to reach AWS APIs, dependency endpoints, etc."
  tags              = local.common_tags
}

resource "aws_lb_target_group" "this" {
  # ALB target group names are capped at 32 chars; truncating name_prefix keeps this
  # deterministic, but two services differing only after char 26 would collide — flagged
  # in the module README as a known limitation rather than silently allowed to happen.
  name        = substr("${local.name_prefix}-tg", 0, 32)
  port        = var.container_port
  protocol    = "HTTP"
  vpc_id      = local.vpc_id
  target_type = "ip"

  health_check {
    path                = var.health_check_path
    healthy_threshold   = 3
    unhealthy_threshold = 3
    interval            = 30
    timeout             = 5
    matcher             = "200-399"
  }

  deregistration_delay = 30

  tags = local.common_tags

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_lb_listener_rule" "this" {
  listener_arn = local.alb_https_listener_arn
  priority     = var.listener_rule_priority

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.this.arn
  }

  condition {
    host_header {
      values = [local.host_header]
    }
  }

  tags = local.common_tags
}
