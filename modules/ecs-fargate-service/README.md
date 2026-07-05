# modules/ecs-fargate-service

Provisions a single ECS Fargate service behind a shared, environment-level Application
Load Balancer: task definition, service, dedicated security group, target group +
host-based listener rule, target-tracking autoscaling, a CloudWatch log group, least-privilege
execution/task IAM roles, and the SSM Parameter Store entries other modules need to consume
this service's outputs.

This is the paved road for Problem 1 (self-service provisioning) and Problem 2 (config
without hardcoding) described in [../../docs/02-architecture.md](../../docs/02-architecture.md).

## Prerequisites

This module assumes a **platform-owned network stack already exists** for the target
environment and has published these SSM parameters (all can be overridden with explicit
variables if your setup differs):

| SSM Parameter | Contents |
|---|---|
| `/{environment}/network/vpc_id` | VPC ID |
| `/{environment}/network/private_subnet_ids` | Comma-separated private subnet IDs |
| `/{environment}/network/alb_security_group_id` | Security group ID of the shared ALB |
| `/{environment}/network/alb_https_listener_arn` | ARN of the shared ALB's HTTPS listener |
| `/{environment}/network/ecs_cluster_arn` | ARN of the shared ECS cluster |

An ECR repository for the service's image is also expected to already exist (owned by the
application's own build pipeline, not this module).

## Usage

```hcl
module "checkout_api" {
  source = "git::https://example.com/platform/terraform-modules.git//modules/ecs-fargate-service?ref=v1.2.0"

  service_name    = "checkout-api"
  team            = "payments"
  environment     = "production"
  container_image = "123456789012.dkr.ecr.us-east-1.amazonaws.com/checkout-api:1.4.2"
  container_port  = 8080

  cpu           = 512
  memory        = 1024
  desired_count = 3

  listener_rule_priority = 120

  environment_variables = {
    LOG_LEVEL = "info"
  }

  dependency_ssm_lookups = {
    REDIS_ENDPOINT = "/production/platform/shared-redis/endpoint"
  }

  secrets = {
    DATABASE_PASSWORD = "arn:aws:secretsmanager:us-east-1:123456789012:secret:checkout-db-password-Ab12Cd"
  }
}
```

See [`examples/checkout-service`](../../examples/checkout-service) for a complete, copy-pasteable example including the CI-driven PR workflow.

## CPU/memory combinations

Fargate only accepts specific `cpu`/`memory` pairs. Invalid combinations fail at `terraform plan`
time via a `lifecycle.precondition`, with the valid options listed in the error message, e.g.:

| cpu | valid memory (MiB) |
|---|---|
| 256 | 512, 1024, 2048 |
| 512 | 1024, 2048, 3072, 4096 |
| 1024 | 2048 – 8192 (1024 steps) |
| 2048 | 4096 – 16384 (1024 steps) |
| 4096 | 8192 – 30720 (1024 steps) |

## Inputs

See [`variables.tf`](variables.tf) for the authoritative, fully-documented list — every
variable has a `description` and, where correctness matters, a `validation` block that fails
fast at plan time with an actionable message. Highlights:

| Variable | Required | Notes |
|---|---|---|
| `service_name`, `team`, `environment` | yes | drive naming, tagging, SSM prefix |
| `container_image` | yes | must be a full ECR URI with an explicit tag — no `:latest` |
| `listener_rule_priority` | yes | must be unique per environment listener |
| `cpu`, `memory` | no (defaults 512/1024) | validated pair |
| `secrets` | no | map of env var → Secrets Manager/SSM ARN, injected via `valueFrom` |
| `dependency_ssm_lookups` | no | map of env var → SSM parameter name published by another module |
| `task_role_policy_json` | no | opt-in least-privilege permissions for your own app code |

## Outputs

See [`outputs.tf`](outputs.tf). Notably `ssm_parameter_prefix` — every resolved output this
module produces is also mirrored into SSM under that prefix, so other modules/teams can
consume it via `dependency_ssm_lookups` instead of Terraform remote-state coupling.

## Known limitations (deliberate scope cuts for this exercise)

- **Listener rule priority is a manual input**, not auto-assigned. Auto-incrementing safely
  across concurrent `terraform apply` runs from different repos needs a locking mechanism
  (e.g. a tiny DynamoDB-backed priority allocator) that's out of scope here; documented as a
  Phase 1 follow-up rather than solved with a race-condition-prone shortcut.
- **Target group names are truncated to 32 characters**; two services differing only after
  character 26 of `{environment}-{service_name}-tg` would collide. Acceptable for the exercise's
  scope; a real rollout would hash the suffix instead.
- **No blue/green (CodeDeploy) deployment controller** — uses the ECS rolling deployment
  controller. Blue/green is a reasonable Phase 2 addition once the module has more real
  traffic and teams need safer production rollouts.

## Testing

```bash
terraform fmt -check
terraform validate
tflint --config=../../.tflint.hcl --init && tflint --config=../../.tflint.hcl
terraform test
```

The explicit `--config` path is required: `.tflint.hcl` lives at the repo root (shared across
all modules), and tflint does not walk up parent directories to find it — running `tflint`
here with no `--config` silently falls back to zero custom rules instead of erroring, which is
easy to miss. `make check` from the repo root runs all of the above correctly.

`terraform test` (native, since Terraform 1.6) runs [`tests/basic.tftest.hcl`](tests/basic.tftest.hcl)
against `plan`-only assertions — no AWS credentials or real resources required. This is
deliberately lighter than Terratest: enough to catch naming/tagging/variable-validation
regressions before they reach a tagged release, without the added Go toolchain and apply/destroy
cycle time that full integration tests would require for this scope.
