# Native `terraform test` (Terraform >= 1.7) using a mocked AWS provider so this suite
# runs in CI with no AWS credentials and no real resources — plan-time correctness only.
# See README.md#testing for why this is preferred over a full Terratest apply/destroy cycle
# at this module's current scope.

mock_provider "aws" {
  mock_data "aws_region" {
    defaults = {
      name = "us-east-1"
    }
  }

  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }
}

variables {
  service_name    = "checkout-api"
  team            = "payments"
  environment     = "production"
  container_image = "123456789012.dkr.ecr.us-east-1.amazonaws.com/checkout-api:1.4.2"

  listener_rule_priority = 100
  vpc_id                 = "vpc-0123456789abcdef0"
  private_subnet_ids     = ["subnet-aaaaaaaaaaaaaaaaa", "subnet-bbbbbbbbbbbbbbbbb"]
  alb_security_group_id  = "sg-0alb000000000000"
  alb_https_listener_arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:listener/app/shared-production/abc123/def456"
  ecs_cluster_arn        = "arn:aws:ecs:us-east-1:123456789012:cluster/production-shared"
}

run "defaults_produce_a_valid_plan" {
  command = plan

  assert {
    condition     = aws_ecs_task_definition.this.cpu == "512"
    error_message = "default cpu should be 512"
  }

  assert {
    condition     = aws_ecs_task_definition.this.memory == "1024"
    error_message = "default memory should be 1024"
  }

  assert {
    condition     = aws_lb_target_group.this.health_check[0].path == "/health"
    error_message = "default health check path should be /health"
  }

  assert {
    condition     = aws_security_group.service.tags["Team"] == "payments"
    error_message = "service security group must be tagged with the owning team"
  }

  assert {
    condition     = aws_ecs_service.this.desired_count == 2
    error_message = "default desired_count should be 2"
  }

  assert {
    condition     = local.host_header == "checkout-api.production.internal.example.com"
    error_message = "host_header should default to {service}.{environment}.{dns_zone}"
  }
}

run "task_role_has_no_permissions_by_default" {
  command = plan

  assert {
    condition     = length(aws_iam_role_policy.task_app) == 0
    error_message = "task role must have zero inline policies unless task_role_policy_json is explicitly set"
  }
}

run "invalid_service_name_is_rejected" {
  command = plan

  variables {
    service_name = "Checkout_API!"
  }

  expect_failures = [
    var.service_name,
  ]
}

run "invalid_environment_is_rejected" {
  command = plan

  variables {
    environment = "prod"
  }

  expect_failures = [
    var.environment,
  ]
}

run "image_without_tag_is_rejected" {
  command = plan

  variables {
    container_image = "123456789012.dkr.ecr.us-east-1.amazonaws.com/checkout-api"
  }

  expect_failures = [
    var.container_image,
  ]
}

run "invalid_cpu_memory_combination_is_rejected" {
  command = plan

  variables {
    cpu    = 256
    memory = 4096
  }

  expect_failures = [
    aws_ecs_task_definition.this,
  ]
}

run "secret_with_bad_arn_prefix_is_rejected" {
  command = plan

  variables {
    secrets = {
      DATABASE_PASSWORD = "not-an-arn"
    }
  }

  expect_failures = [
    var.secrets,
  ]
}
