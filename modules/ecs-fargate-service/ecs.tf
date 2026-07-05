resource "aws_ecs_task_definition" "this" {
  family                   = local.name_prefix
  requires_compatibilities = ["FARGATE"]
  network_mode             = "awsvpc"
  cpu                      = var.cpu
  memory                   = var.memory
  execution_role_arn       = aws_iam_role.execution.arn
  task_role_arn            = aws_iam_role.task.arn

  container_definitions = jsonencode([
    {
      name      = var.service_name
      image     = var.container_image
      essential = true

      portMappings = [
        {
          containerPort = var.container_port
          protocol      = "tcp"
        }
      ]

      environment = [
        for key, value in var.environment_variables : { name = key, value = value }
      ]

      secrets = concat(
        [for key, arn in var.secrets : { name = key, valueFrom = arn }],
        [
          for env_var_name, param_name in var.dependency_ssm_lookups : {
            name      = env_var_name
            valueFrom = "arn:aws:ssm:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:parameter${param_name}"
          }
        ]
      )

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-group"         = aws_cloudwatch_log_group.this.name
          "awslogs-region"        = data.aws_region.current.name
          "awslogs-stream-prefix" = var.service_name
        }
      }
    }
  ])

  tags = local.common_tags

  lifecycle {
    precondition {
      condition     = contains(keys(local.fargate_cpu_memory), tostring(var.cpu))
      error_message = "cpu=${var.cpu} has no known valid memory combinations."
    }
    precondition {
      condition     = contains(local.fargate_cpu_memory[tostring(var.cpu)], var.memory)
      error_message = "memory=${var.memory} is not a valid Fargate value for cpu=${var.cpu}. Valid values: ${join(", ", local.fargate_cpu_memory[tostring(var.cpu)])}."
    }
  }
}

resource "aws_ecs_service" "this" {
  name            = var.service_name
  cluster         = local.ecs_cluster_arn
  task_definition = aws_ecs_task_definition.this.arn
  desired_count   = var.desired_count
  launch_type     = "FARGATE"

  network_configuration {
    subnets          = local.private_subnet_ids
    security_groups  = [aws_security_group.service.id]
    assign_public_ip = false
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.this.arn
    container_name   = var.service_name
    container_port   = var.container_port
  }

  deployment_minimum_healthy_percent = 100
  deployment_maximum_percent         = 200
  enable_execute_command             = var.enable_execute_command

  tags = local.common_tags

  lifecycle {
    # Application Auto Scaling owns desired_count after the first apply; without this,
    # every `terraform plan` would show a diff fighting the autoscaler's last decision.
    ignore_changes = [desired_count]
  }

  depends_on = [aws_lb_listener_rule.this]
}
