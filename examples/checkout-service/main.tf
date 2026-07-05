# This is what an application team actually copies into their own repo as `infra/main.tf`.
# It is deliberately short: everything reusable lives in the platform module.

terraform {
  required_version = ">= 1.7.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  backend "s3" {
    # Filled in per environment by the CI workflow via -backend-config,
    # so the same code works for dev/staging/production with separate state.
    # bucket, key, region, dynamodb_table are provided at `terraform init` time.
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Team      = var.team
      ManagedBy = "terraform"
    }
  }
}

module "checkout_api" {
  source = "../../modules/ecs-fargate-service"

  service_name    = var.service_name
  team            = var.team
  environment     = var.environment
  container_image = var.container_image
  container_port  = 8080

  cpu           = 512
  memory        = 1024
  desired_count = 2

  autoscaling_min_capacity = 2
  autoscaling_max_capacity = 8
  autoscaling_target_cpu   = 60

  listener_rule_priority = 120

  environment_variables = {
    LOG_LEVEL = "info"
  }

  # Shared Redis endpoint published by the platform team's cache module — no manual
  # copy-paste into application.properties, and it stays in sync automatically.
  dependency_ssm_lookups = {
    REDIS_ENDPOINT = "/${var.environment}/platform/shared-redis/endpoint"
  }

  secrets = {
    DATABASE_PASSWORD = var.database_password_secret_arn
  }

  tags = {
    Repository = "checkout-service"
  }
}

output "service_url" {
  value = module.checkout_api.service_url
}

output "ssm_parameter_prefix" {
  value = module.checkout_api.ssm_parameter_prefix
}
