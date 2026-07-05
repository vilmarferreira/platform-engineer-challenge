variable "service_name" {
  description = "Short, unique name for the service (e.g. \"checkout\"). Used to derive resource names, tags, and the SSM parameter prefix."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,30}[a-z0-9]$", var.service_name))
    error_message = "service_name must be lowercase kebab-case, 3-32 characters, starting with a letter (e.g. \"checkout-api\")."
  }
}

variable "team" {
  description = "Owning team, used for tagging, IAM naming, and the SSM parameter prefix. Must match an existing team identifier in the org's tagging standard."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,30}[a-z0-9]$", var.team))
    error_message = "team must be lowercase kebab-case (e.g. \"payments\")."
  }
}

variable "environment" {
  description = "Deployment environment. Drives which shared network/cluster this service attaches to."
  type        = string

  validation {
    condition     = contains(["dev", "staging", "production"], var.environment)
    error_message = "environment must be one of: dev, staging, production."
  }
}

variable "container_image" {
  description = "Full ECR image URI including tag, e.g. \"123456789012.dkr.ecr.us-east-1.amazonaws.com/checkout-api:1.4.2\". Must not be \":latest\" in production."
  type        = string

  validation {
    condition     = can(regex("^[0-9]+\\.dkr\\.ecr\\.[a-z0-9-]+\\.amazonaws\\.com/[^:]+:.+$", var.container_image))
    error_message = "container_image must be a fully-qualified ECR URI with an explicit tag (account.dkr.ecr.region.amazonaws.com/repo:tag)."
  }
}

variable "container_port" {
  description = "Port the container listens on."
  type        = number
  default     = 8080
}

variable "cpu" {
  description = "Fargate task CPU units. Must be one of the values Fargate supports (256, 512, 1024, 2048, 4096)."
  type        = number
  default     = 512

  validation {
    condition     = contains([256, 512, 1024, 2048, 4096], var.cpu)
    error_message = "cpu must be one of: 256, 512, 1024, 2048, 4096."
  }
}

variable "memory" {
  description = "Fargate task memory (MiB). Must be a valid combination for the chosen cpu — see modules/ecs-fargate-service/README.md#cpu-memory-combinations. Invalid combinations fail at plan time."
  type        = number
  default     = 1024
}

variable "desired_count" {
  description = "Initial desired task count. After the first apply, autoscaling owns this value (the module ignores drift on it)."
  type        = number
  default     = 2

  validation {
    condition     = var.desired_count >= 1
    error_message = "desired_count must be at least 1."
  }
}

variable "autoscaling_min_capacity" {
  description = "Minimum number of tasks autoscaling will scale in to."
  type        = number
  default     = 2
}

variable "autoscaling_max_capacity" {
  description = "Maximum number of tasks autoscaling will scale out to."
  type        = number
  default     = 10
}

variable "autoscaling_target_cpu" {
  description = "Target average CPU utilization (%) for the autoscaling target-tracking policy."
  type        = number
  default     = 60

  validation {
    condition     = var.autoscaling_target_cpu > 0 && var.autoscaling_target_cpu <= 100
    error_message = "autoscaling_target_cpu must be between 1 and 100."
  }
}

variable "health_check_path" {
  description = "HTTP path the ALB target group health check requests."
  type        = string
  default     = "/health"
}

variable "dns_zone" {
  description = "Internal DNS zone the service is exposed under, when host_header is not explicitly set."
  type        = string
  default     = "internal.example.com"
}

variable "host_header" {
  description = "Host header the ALB listener rule matches on. Defaults to \"{service_name}.{environment}.{dns_zone}\" when null."
  type        = string
  default     = null
}

variable "listener_rule_priority" {
  description = "Priority for the ALB listener rule. Must be unique across all services sharing the same listener within an environment (platform team maintains a simple priority registry per environment to prevent collisions)."
  type        = number

  validation {
    condition     = var.listener_rule_priority > 0 && var.listener_rule_priority <= 50000
    error_message = "listener_rule_priority must be between 1 and 50000."
  }
}

variable "vpc_id" {
  description = "VPC ID to deploy into. When null, looked up from /{environment}/network/vpc_id in SSM Parameter Store (written by the platform-owned network stack)."
  type        = string
  default     = null
}

variable "private_subnet_ids" {
  description = "Private subnet IDs for the service's tasks. When null, looked up from /{environment}/network/private_subnet_ids in SSM Parameter Store (comma-separated)."
  type        = list(string)
  default     = null
}

variable "alb_security_group_id" {
  description = "Security group ID of the shared ALB. When null, looked up from /{environment}/network/alb_security_group_id in SSM Parameter Store."
  type        = string
  default     = null
}

variable "alb_https_listener_arn" {
  description = "ARN of the shared ALB's HTTPS listener. When null, looked up from /{environment}/network/alb_https_listener_arn in SSM Parameter Store."
  type        = string
  default     = null
}

variable "ecs_cluster_arn" {
  description = "ARN of the shared ECS cluster for this environment. When null, looked up from /{environment}/network/ecs_cluster_arn in SSM Parameter Store."
  type        = string
  default     = null
}

variable "environment_variables" {
  description = "Plain (non-sensitive) environment variables injected into the container. Never put secrets or infra-derived credentials here — use `secrets` instead."
  type        = map(string)
  default     = {}
}

variable "secrets" {
  description = "Map of environment variable name to a Secrets Manager or SSM SecureString ARN. Injected via ECS `valueFrom`, resolved by the ECS agent at task start — never rendered into plaintext config files."
  type        = map(string)
  default     = {}

  validation {
    condition     = alltrue([for arn in values(var.secrets) : startswith(arn, "arn:aws:secretsmanager") || startswith(arn, "arn:aws:ssm")])
    error_message = "every value in secrets must be a full ARN starting with arn:aws:secretsmanager or arn:aws:ssm (a plain parameter name will silently get no IAM permission)."
  }
}

variable "dependency_ssm_lookups" {
  description = "Map of environment variable name to an SSM parameter name (not ARN) published by another module (e.g. a shared Redis endpoint). Injected via ECS `valueFrom`, kept in sync automatically whenever the owning module re-applies."
  type        = map(string)
  default     = {}
}

variable "task_role_policy_json" {
  description = "Optional inline IAM policy (JSON) granting this service's own application code permissions it needs (e.g. read/write its own S3 bucket or DynamoDB table). The task role has zero permissions by default — least privilege is opt-in per service."
  type        = string
  default     = null
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention period in days."
  type        = number
  default     = 30

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653, 0], var.log_retention_days)
    error_message = "log_retention_days must be a value CloudWatch Logs accepts (e.g. 7, 14, 30, 90, 365) or 0 for never expire."
  }
}

variable "enable_execute_command" {
  description = "Enable ECS Exec for interactive debugging into running tasks. Off by default — turn on deliberately per service, never in production without a documented reason."
  type        = bool
  default     = false
}

variable "tags" {
  description = "Additional tags merged onto every resource this module creates, on top of the mandatory Team/Environment/Service/ManagedBy tags."
  type        = map(string)
  default     = {}
}
