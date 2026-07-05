# The module is the single writer of its own resolved outputs. Anything downstream
# (another team's service, a dashboard, a runbook) reads from here — never from a
# hand-maintained doc — so it can never drift from what was actually provisioned.

resource "aws_ssm_parameter" "log_group" {
  name  = "${local.ssm_prefix}/log_group"
  type  = "String"
  value = aws_cloudwatch_log_group.this.name
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "service_arn" {
  name  = "${local.ssm_prefix}/ecs_service_arn"
  type  = "String"
  value = aws_ecs_service.this.id
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "target_group_arn" {
  name  = "${local.ssm_prefix}/target_group_arn"
  type  = "String"
  value = aws_lb_target_group.this.arn
  tags  = local.common_tags
}

resource "aws_ssm_parameter" "security_group_id" {
  name  = "${local.ssm_prefix}/security_group_id"
  type  = "String"
  value = aws_security_group.service.id
  tags  = local.common_tags
}
