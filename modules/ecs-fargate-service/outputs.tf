output "ecs_service_id" {
  description = "ID of the ECS service."
  value       = aws_ecs_service.this.id
}

output "ecs_service_name" {
  description = "Name of the ECS service."
  value       = aws_ecs_service.this.name
}

output "task_definition_arn" {
  description = "ARN of the active task definition revision."
  value       = aws_ecs_task_definition.this.arn
}

output "execution_role_arn" {
  description = "ARN of the ECS task execution role."
  value       = aws_iam_role.execution.arn
}

output "task_role_arn" {
  description = "ARN of the ECS task role. Attach additional least-privilege policies to this role via task_role_policy_json, or reference its name for a cross-team resource_share grant."
  value       = aws_iam_role.task.arn
}

output "task_role_name" {
  description = "Name of the ECS task role."
  value       = aws_iam_role.task.name
}

output "security_group_id" {
  description = "Security group ID attached to the service's tasks."
  value       = aws_security_group.service.id
}

output "target_group_arn" {
  description = "ARN of the ALB target group registered for this service."
  value       = aws_lb_target_group.this.arn
}

output "log_group_name" {
  description = "CloudWatch Logs group name for this service's containers."
  value       = aws_cloudwatch_log_group.this.name
}

output "ssm_parameter_prefix" {
  description = "SSM Parameter Store prefix under which this module publishes its resolved outputs."
  value       = local.ssm_prefix
}

output "service_url" {
  description = "Public-facing (internal DNS) URL the service is reachable at."
  value       = "https://${local.host_header}"
}
