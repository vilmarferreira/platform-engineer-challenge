# Policies are built with jsonencode() rather than the aws_iam_policy_document data source
# on purpose: that data source is a provider-local computation (no AWS API call), but under
# `terraform test`'s mock_provider it still gets intercepted and returns empty results. Plain
# jsonencode keeps the module fully testable with a mocked provider and no AWS credentials.

locals {
  ecs_tasks_assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "ecs-tasks.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })

  execution_policy_statements = concat(
    [
      {
        Sid      = "PullImage"
        Effect   = "Allow"
        Action   = ["ecr:GetDownloadUrlForLayer", "ecr:BatchGetImage", "ecr:BatchCheckLayerAvailability"]
        Resource = [local.ecr_repository_arn]
      },
      {
        Sid      = "EcrAuth"
        Effect   = "Allow"
        Action   = ["ecr:GetAuthorizationToken"]
        Resource = ["*"] # this ECR action does not support resource-level restriction
      },
      {
        Sid      = "WriteLogs"
        Effect   = "Allow"
        Action   = ["logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = ["${aws_cloudwatch_log_group.this.arn}:*"]
      }
    ],
    length(local.secretsmanager_arns) > 0 ? [
      {
        Sid      = "ReadSecretsManagerSecrets"
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue"]
        Resource = local.secretsmanager_arns
      }
    ] : [],
    length(local.ssm_secret_arns) > 0 || length(local.dependency_param_arns) > 0 ? [
      {
        Sid      = "ReadSsmParameters"
        Effect   = "Allow"
        Action   = ["ssm:GetParameter", "ssm:GetParameters"]
        Resource = concat(local.ssm_secret_arns, local.dependency_param_arns)
      }
    ] : []
  )

  execution_policy = jsonencode({
    Version   = "2012-10-17"
    Statement = local.execution_policy_statements
  })

  execute_command_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowExecuteCommand"
        Effect = "Allow"
        Action = [
          "ssmmessages:CreateControlChannel",
          "ssmmessages:CreateDataChannel",
          "ssmmessages:OpenControlChannel",
          "ssmmessages:OpenDataChannel",
        ]
        Resource = ["*"]
      }
    ]
  })
}

# --- Execution role: what the ECS agent itself needs (pull image, write logs, resolve secrets). ---

resource "aws_iam_role" "execution" {
  name               = "${local.name_prefix}-execution"
  assume_role_policy = local.ecs_tasks_assume_role_policy
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "execution" {
  name   = "${local.name_prefix}-execution"
  role   = aws_iam_role.execution.id
  policy = local.execution_policy
}

# --- Task role: what the application code itself is allowed to do. Empty by default — ---
# --- every permission is an explicit, reviewable opt-in via task_role_policy_json.     ---

resource "aws_iam_role" "task" {
  name               = "${local.name_prefix}-task"
  assume_role_policy = local.ecs_tasks_assume_role_policy
  tags               = local.common_tags
}

resource "aws_iam_role_policy" "task_app" {
  count  = var.task_role_policy_json != null ? 1 : 0
  name   = "${local.name_prefix}-task-app"
  role   = aws_iam_role.task.id
  policy = var.task_role_policy_json
}

# ECS Exec, when enabled, needs its own scoped permissions on the task role — kept separate
# from task_role_policy_json so app teams never have to know this plumbing exists.
resource "aws_iam_role_policy" "execute_command" {
  count  = var.enable_execute_command ? 1 : 0
  name   = "${local.name_prefix}-execute-command"
  role   = aws_iam_role.task.id
  policy = local.execute_command_policy
}
