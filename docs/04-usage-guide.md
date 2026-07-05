# 4. Documentation — How Teams Use This

This is the operational guide for the slice implemented in this exercise: `modules/ecs-fargate-service`. It doubles as the answer to "how would you ensure documentation is discoverable and adopted" — this guide, plus the module's own `README.md`, are the *only* places this information lives.

## Prerequisites (owned by the platform team, done once per environment)

- `modules/network` stack applied for the target environment (VPC, subnets, one shared ALB) — outputs published to SSM under `/{environment}/network/*` so application modules can look them up without hardcoding IDs.
- An ECR repository per application (outside this module's scope — owned by the app's own CI pipeline).
- GitHub OIDC role for the environment already trusts the repo running the workflow (see `.github/workflows/terraform-service.yml`).

## Onboarding a new service (self-service path, Problem 1)

1. Copy `examples/checkout-service/` into your application repo as `infra/`.
2. Edit `terraform.tfvars`: set `service_name`, `team`, `environment`, `container_image`, `container_port`, `cpu`/`memory`, and `desired_count`. That's the entire required surface — everything else has a sane default.
3. Open a PR. CI runs `terraform fmt -check`, `terraform validate`, `tflint`, and `terraform plan`, and posts the plan as a PR comment.
4. Get the PR reviewed by your own team lead — no platform-team approval required for standard-shaped services (guardrails are enforced by variable validation + policy checks, not manual review).
5. Merge. CI runs `terraform apply` using the environment's OIDC role. The workflow comments back on the commit with the ECS service ARN once apply succeeds.
6. Your service is live behind the shared ALB at `https://{service_name}.{environment}.internal.example.com`. Logs are in CloudWatch under `/ecs/{environment}/{service_name}`.

## Where your config actually lives (Problem 2)

You do not put infrastructure-derived values in `application.properties`. The module writes them to SSM Parameter Store at apply time and wires them into your task definition automatically:

- `/{environment}/{team}/{service_name}/log_group`
- Any `dependency_ssm_lookups` you declared (e.g., a shared Redis endpoint) are injected as plain environment variables.
- Any `secrets` you declared (e.g., a DB password ARN) are injected via ECS `secrets` (`valueFrom`), never as plaintext.

If you need a new backing resource, that's a variable on the module (see `modules/ecs-fargate-service/README.md#inputs`) — not a manual SSM edit.

## Requesting access to another team's resource (Problem 3, conceptual — not built in this exercise)

Add a `resource_share` block in your own `infra/` referencing the target resource's tag (`Team = "payments"`, `Name = "orders-queue"`). This shows up in your PR diff and is reviewed by your own team — the owning team is notified via the tag-based policy's generated summary comment. Revoke by deleting the block.

## Running it locally (Problem 4, conceptual — not built in this exercise)

`docker-compose up` in the application repo boots LocalStack (S3/SQS/DynamoDB) plus real Redis/Postgres containers, using the exact same environment variable names your ECS task definition expects — so there is no "local mode" branch in application code.

## Versioning and maintenance (platform team responsibilities)

- The module is tagged with semver (`v1.2.0`); consuming repos pin an exact version in their `source` argument and bump deliberately.
- Breaking changes ship as a new major version with a migration note in the module's `CHANGELOG.md` (not shown in this exercise, but expected in the real repo) — old major versions keep working until teams migrate on their own schedule.
- `terraform test` runs in the module's own CI on every change, before a new tag is cut — a broken module never reaches a version teams can pull.

## Getting help

1. Read the module `README.md` first — inputs/outputs/examples are kept exhaustive on purpose.
2. If the answer isn't there, the PR template links to a `#platform-support` channel — but if the question is something the docs *should* have answered, the fix is a README update or a stricter variable validation, not just an answer in chat. That's how support load stays flat as the number of teams grows.
