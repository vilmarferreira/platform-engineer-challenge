# 2. Solution Architecture

## Guiding principle

Turn every one of the five problems into **a workflow that lives in git**, not in a ticket queue, a wiki page, or someone's memory. If it's not in version control with a review step, it isn't real.

## Target-state overview

```
                         ┌─────────────────────────────────────────────┐
                         │              Service Catalog                │
                         │  (git repo per app; service.yaml + infra/)   │
                         └───────────────────┬───────────────────────--┘
                                              │ PR (self-service, Problem 1)
                                              ▼
                         ┌───────────────────────────────────────────┐
                         │        CI/CD (GitHub Actions + OIDC)       │
                         │  plan on PR → human review → apply on     │
                         │  merge, per environment                    │
                         └───────────────────┬───────────────────────┘
                                              │ consumes
                                              ▼
        ┌──────────────────────────────────────────────────────────────────┐
        │                Terraform Module Registry (platform-owned)         │
        │  modules/ecs-fargate-service, modules/network (VPC/ALB), ...      │
        │  versioned (semver tags), tested (terraform test), documented     │
        └───────────────────────────────┬────────────────────────────────--┘
                                         │ writes
                                         ▼
        ┌───────────────────────────────────────────────────────────────┐
        │   Config Layer: SSM Parameter Store / Secrets Manager          │
        │   /{env}/{team}/{service}/{key} — single writer = Terraform    │
        │   ECS task definition reads via `valueFrom` (Problem 2)        │
        └───────────────────────────────┬───────────────────────────────┘
                                         │ scoped by
                                         ▼
        ┌───────────────────────────────────────────────────────────────┐
        │   Access Layer: tag-based IAM (ABAC)                            │
        │   Resources tagged {Team, Environment}; policies grant access   │
        │   by tag match, not by naming individual ARNs (Problem 3)       │
        └───────────────────────────────────────────────────────────────┘

  Parallel, decoupled concerns:

  ┌───────────────────────────────┐   ┌─────────────────────────────────────┐
  │  Local Dev: docker-compose +   │   │  Docs & Adoption:                    │
  │  LocalStack / redis / minio     │   │  module README = only source of      │
  │  (Problem 4)                    │   │  truth, PR template checklist,       │
  │                                  │   │  CI errors link to fix (Problem 5)   │
  └───────────────────────────────┘   └─────────────────────────────────────┘
```

## Layer by layer

### A. Self-service layer (Problem 1)

- Each application repo gets a small `infra/` directory containing a call to a **platform-owned Terraform module** (e.g. `modules/ecs-fargate-service`), pinned to a version tag, with ~15-20 lines of `tfvars`.
- A developer wanting a new service: copies an example, fills in `service_name`, `cpu`, `memory`, `team`, opens a PR.
- CI runs `terraform plan` and posts the diff as a PR comment. A human (their own team lead, not the platform team) approves. Merge triggers `terraform apply` via a scoped GitHub OIDC role — **no long-lived AWS credentials anywhere**.
- Guardrails live in the module itself (validated variables, mandatory tags, capped instance sizes) and in `tflint`/`checkov` policy checks in CI — this is how "creative" or unsafe configurations are prevented without a human gatekeeper on every PR.
- This is the deliverable implemented in code (see [Implementation Plan](03-implementation-plan.md) and `modules/ecs-fargate-service/`).

### B. Config layer (Problem 2)

- Terraform is the only writer to SSM Parameter Store, under a strict path convention: `/{environment}/{team}/{service}/{key}`.
- The ECS task definition references these directly via `valueFrom` (SSM ARN) or `secrets` (Secrets Manager ARN) — resolved by the ECS agent at task start, not by application code or a sync script.
- Consequence: if a resource (say, the Redis endpoint) is recreated, the SSM parameter is updated by the same `terraform apply` that recreated it, and the next task deployment picks it up automatically. There is no window where config and infra can silently disagree, because there's only one path for that value to reach the container.
- No hardcoded values in `application.properties`/`.env` for anything infra-derived — those files only contain non-infra config (feature flags, business logic toggles).

### C. Access layer (Problem 3)

- Every resource created by a platform module carries mandatory tags: `Team`, `Environment`, `CostCenter`, `ManagedBy=terraform`.
- Cross-team access is granted via a small `modules/resource-share` pattern (not implemented in code for this exercise, but designed): an IAM policy statement templated with `Condition { StringEquals { "aws:ResourceTag/Team" = "team-b" } }`, attached to team A's task role when team A explicitly declares a dependency on a team-B-owned resource in their `infra/` tfvars.
- The declaration is visible in team A's own PR diff — reviewable, revocable by deleting the block, and attributable (git blame) instead of a manual IAM console edit.
- Ownership is discoverable because `Team` tag + a lightweight `service.yaml` catalog entry (name, owner, on-call, repo link) answer "who owns this" without asking a person.

### D. Local development (Problem 4)

- `docker-compose.yml` per application repo, using LocalStack for S3/SQS/SNS/DynamoDB and real `redis`/`postgres` images for stateful deps — same client SDK, same endpoints-via-env-var pattern the real ECS task uses (just pointed at `localhost` instead of AWS), so there's no branch-in-code for "local vs cloud."
- A `make dev` (or equivalent) target boots the whole stack, seeds it, and starts the app — the same ergonomics the CI/production golden path already has for infra provisioning (see Makefile pattern in the implemented module).
- Not implemented as code in this exercise (out of scope per the chosen slice), but the pattern reuses the same "config comes from environment, resolved at start" contract as production, so there's no special-cased local code path to maintain.

### E. Documentation & adoption (Problem 5)

- Documentation lives **next to the thing it documents**: the Terraform module's own `README.md` is the only source of truth for how to use it (see `modules/ecs-fargate-service/README.md`), not a separate wiki that drifts out of sync.
- The CI pipeline's failure messages link directly to the relevant README section instead of a generic error — the "docs" surface at the exact moment they're needed.
- A PR template checklist (tags set? secrets via Secrets Manager not plaintext? autoscaling bounds set?) turns "read the docs" into "check the box," which is enforceable in review.
- Support-request triage: repeated questions get converted into either (a) a stricter variable validation that fails fast with a clear message, or (b) an addition to the module's example — the fix compounds instead of consuming a person's time again next week.

## Trade-offs considered

| Decision | Alternative considered | Why this one |
|---|---|---|
| Terraform | AWS CDK / Pulumi | Larger hiring pool, mature `terraform test`, less lock-in to one programming language for infra review |
| Shared ALB per environment | ALB per service | Cost and listener-limit efficiency; host-based routing scales to hundreds of services without hitting ALB per-account limits |
| SSM Parameter Store + native ECS `valueFrom` | Custom "config sync" job/sidecar | Zero extra moving parts to operate; AWS-native; no polling lag or sync failure mode to monitor |
| Tag-based ABAC | Per-resource IAM policy edits | Reviewable in git diff; scales without an ever-growing hand-maintained policy document |
| `terraform test` (native) | Terratest (Go) | Enough coverage for plan-time correctness at a fraction of the tooling/maintenance cost for this scope |
