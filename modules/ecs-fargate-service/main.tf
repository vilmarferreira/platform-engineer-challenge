data "aws_region" "current" {}

data "aws_caller_identity" "current" {}

# Platform-owned network stack (VPC, subnets, shared ALB, shared ECS cluster) publishes
# its outputs to SSM so application-level modules can look them up without hardcoding IDs.
# Any of these can be overridden explicitly via variables (e.g. for a non-standard topology).
data "aws_ssm_parameter" "vpc_id" {
  count = var.vpc_id == null ? 1 : 0
  name  = "/${var.environment}/network/vpc_id"
}

data "aws_ssm_parameter" "private_subnet_ids" {
  count = var.private_subnet_ids == null ? 1 : 0
  name  = "/${var.environment}/network/private_subnet_ids"
}

data "aws_ssm_parameter" "alb_security_group_id" {
  count = var.alb_security_group_id == null ? 1 : 0
  name  = "/${var.environment}/network/alb_security_group_id"
}

data "aws_ssm_parameter" "alb_https_listener_arn" {
  count = var.alb_https_listener_arn == null ? 1 : 0
  name  = "/${var.environment}/network/alb_https_listener_arn"
}

data "aws_ssm_parameter" "ecs_cluster_arn" {
  count = var.ecs_cluster_arn == null ? 1 : 0
  name  = "/${var.environment}/network/ecs_cluster_arn"
}

locals {
  name_prefix = "${var.environment}-${var.service_name}"

  common_tags = merge(
    {
      Team        = var.team
      Environment = var.environment
      Service     = var.service_name
      ManagedBy   = "terraform"
    },
    var.tags
  )

  # Valid Fargate cpu -> allowed memory (MiB) combinations.
  # https://docs.aws.amazon.com/AmazonECS/latest/developerguide/task-cpu-memory-error.html
  fargate_cpu_memory = {
    "256"  = [512, 1024, 2048]
    "512"  = [1024, 2048, 3072, 4096]
    "1024" = [2048, 3072, 4096, 5120, 6144, 7168, 8192]
    "2048" = range(4096, 16385, 1024)
    "4096" = range(8192, 30721, 1024)
  }

  image_parts         = regex("^[0-9]+\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com/(?P<repo>[^:]+):(?P<tag>.+)$", var.container_image)
  ecr_repository_name = local.image_parts["repo"]
  ecr_repository_arn  = "arn:aws:ecr:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:repository/${local.ecr_repository_name}"

  ssm_prefix  = "/${var.environment}/${var.team}/${var.service_name}"
  host_header = coalesce(var.host_header, "${var.service_name}.${var.environment}.${var.dns_zone}")

  vpc_id                 = coalesce(var.vpc_id, try(data.aws_ssm_parameter.vpc_id[0].value, null))
  private_subnet_ids     = var.private_subnet_ids != null ? var.private_subnet_ids : split(",", data.aws_ssm_parameter.private_subnet_ids[0].value)
  alb_security_group_id  = coalesce(var.alb_security_group_id, try(data.aws_ssm_parameter.alb_security_group_id[0].value, null))
  alb_https_listener_arn = coalesce(var.alb_https_listener_arn, try(data.aws_ssm_parameter.alb_https_listener_arn[0].value, null))
  ecs_cluster_arn        = coalesce(var.ecs_cluster_arn, try(data.aws_ssm_parameter.ecs_cluster_arn[0].value, null))
  ecs_cluster_name       = regex("cluster/(?P<name>.+)$", local.ecs_cluster_arn)["name"]

  secretsmanager_arns = [for arn in values(var.secrets) : arn if startswith(arn, "arn:aws:secretsmanager")]
  ssm_secret_arns     = [for arn in values(var.secrets) : arn if startswith(arn, "arn:aws:ssm")]
  dependency_param_arns = [
    for name in values(var.dependency_ssm_lookups) :
    "arn:aws:ssm:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:parameter${name}"
  ]
}
