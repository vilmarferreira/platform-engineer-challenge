# Example: checkout-service

This is the file an application team actually copies into their own repository (as `infra/`)
to provision a new ECS Fargate service through the self-service workflow described in
[docs/04-usage-guide.md](../../docs/04-usage-guide.md).

## Steps

1. Copy this directory into your repo as `infra/`.
2. `cp terraform.tfvars.example terraform.tfvars` and fill in your values.
3. Rename `service_name`/`team` defaults in `variables.tf` to your own, or override them in `terraform.tfvars`.
4. Open a PR. CI (`.github/workflows/terraform-service.yml`) runs `fmt`, `validate`, `tflint`, and `plan`, posting the plan as a PR comment.
5. Get your own team's approval and merge — CI applies automatically via the environment's OIDC role.

## What you get

- An ECS Fargate service reachable at `https://checkout-api.production.internal.example.com` (see `service_url` output).
- Autoscaling between 2 and 8 tasks, targeting 60% average CPU.
- Structured logs in CloudWatch at `/ecs/production/checkout-api`.
- `DATABASE_PASSWORD` resolved at task start from Secrets Manager — never written to disk as plaintext config.
- `REDIS_ENDPOINT` resolved from the platform's shared cache module output — no manual copy-paste, no drift.

This intentionally does **not** show every module input — see
[`modules/ecs-fargate-service/README.md`](../../modules/ecs-fargate-service/README.md) for the full reference.
