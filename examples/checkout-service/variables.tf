# The entire surface a developer needs to fill in — everything else has a platform default.

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "service_name" {
  type    = string
  default = "checkout-api"
}

variable "team" {
  type    = string
  default = "payments"
}

variable "environment" {
  description = "dev, staging, or production — also selects which tfvars/backend-config file CI uses."
  type        = string
}

variable "container_image" {
  description = "Full ECR image URI with tag, built and pushed by this repo's own build pipeline."
  type        = string
}

variable "database_password_secret_arn" {
  description = "ARN of the Secrets Manager secret holding the DB password (created once, out of band, by the platform team's RDS module)."
  type        = string
}
