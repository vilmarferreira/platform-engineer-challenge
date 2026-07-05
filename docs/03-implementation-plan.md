# 3. Implementation Plan

## Sequencing logic

Everything downstream depends on **a way to provision infrastructure reproducibly**. Config sync (Problem 2) needs Terraform to be the single writer before it means anything; cross-team access (Problem 3) needs consistent tagging that only a module enforces; even local dev (Problem 4) benefits from the same module's variable/output contract. So self-service provisioning is Phase 1, not a parallel track.

## Phased roadmap

### Phase 0 — Foundations (2-3 weeks)

- Stand up remote Terraform state (S3 + DynamoDB lock table) per environment, with restrictive bucket policies.
- Define the mandatory tagging standard (`Team`, `Environment`, `CostCenter`, `ManagedBy`) and enforce it centrally via an `checkov`/OPA policy rather than convention alone.
- Stand up GitHub OIDC trust to AWS (one IAM role per environment, scoped to `terraform:plan`/`apply` on specific resource types) — removes the need for long-lived AWS keys in CI from day one.
- Deliverable: a `modules/network` stack (VPC, subnets, one shared ALB per environment) that everything else will consume via data sources / SSM lookups.

### Phase 1 — Self-service ECS Fargate provisioning (4-5 weeks) — **implemented in this exercise**

- Build `modules/ecs-fargate-service` (task definition, service, IAM roles, security group, autoscaling, log group, SSM outputs) — see `modules/ecs-fargate-service/`.
- Build the plan-on-PR/apply-on-merge GitHub Actions workflow.
- Migrate 1-2 pilot services by hand to validate the module before opening it up broadly.
- Write the module README and a worked example (`examples/checkout-service`) — this is also the first concrete artifact for Phase 5 (docs).
- **Why first:** this is the highest-toil, highest-lead-time problem, and the module's tagging/output conventions are the foundation the config and access layers plug into.

### Phase 2 — Config layer (2-3 weeks, overlaps end of Phase 1)

- Extend the module to write dependent-resource endpoints/credentials to SSM Parameter Store / Secrets Manager (already included in the Phase 1 module — see `ssm.tf`).
- Update onboarded services' task definitions to read config via `valueFrom` instead of static `application.properties` values; write a short migration guide for teams still on hardcoded config.
- Add a CI check that fails a PR if a task definition declares a plaintext environment variable matching a known-sensitive key pattern (`*_PASSWORD`, `*_SECRET`, `*_KEY`).

### Phase 3 — Cross-team resource access (3-4 weeks)

- Design and ship `modules/resource-share` (tag-based ABAC policy generator) plus a `service.yaml` ownership catalog entry per repo.
- Add a quarterly access-review job (scheduled workflow) that lists all tag-based grants and pings resource owners to confirm they're still needed.

### Phase 4 — Local development experience (3-4 weeks)

- Ship a reference `docker-compose.yml` + Makefile template (LocalStack for S3/SQS/DynamoDB, real Redis/Postgres containers) mirroring the env-var contract used in production task definitions.
- Add a `make dev` golden path to the project template/cookiecutter used when scaffolding new services.

### Phase 5 — Documentation adoption & platform scale (ongoing, starts Phase 1 and never "completes")

- Treat module READMEs and PR templates as the primary documentation surface (not a separate wiki).
- Track support-request topics; each repeated question becomes either a variable validation, an example, or a README section — turn support load into permanent guardrails.
- Publish a lightweight internal service catalog (even a static site generated from `service.yaml` files) so ownership/on-call is self-serve information.

## Timeline summary

| Phase | Focus | Duration | Depends on |
|---|---|---|---|
| 0 | Network + state + OIDC foundations | 2-3 wks | — |
| 1 | Self-service ECS Fargate (this exercise) | 4-5 wks | Phase 0 |
| 2 | Config sync via SSM/Secrets Manager | 2-3 wks | Phase 1 |
| 3 | Cross-team tag-based access | 3-4 wks | Phase 1 |
| 4 | Local dev (compose + LocalStack) | 3-4 wks | Phase 1 (contract) |
| 5 | Docs/adoption | ongoing | all phases |

Total to a working, self-serviceable platform for one workload type (ECS Fargate services): **roughly one quarter** with a small platform team (2-3 engineers), assuming no major reorg of existing AWS accounts is required in parallel.

## Answers to the challenge's "Questions to Consider"

- **Self-service provisioning:** git-based service catalog + versioned Terraform modules + CI plan/apply via OIDC (Phase 1, implemented here).
- **Configuration management tools:** Terraform as the only writer to SSM Parameter Store/Secrets Manager; ECS native `valueFrom` as the only reader path — no custom sync tooling.
- **Cross-team resource sharing securely:** tag-based ABAC IAM conditions, declared in the consuming team's own PR, reviewed like code, revoked by deleting a block.
- **Ideal local dev workflow:** `docker-compose` + LocalStack mirroring the same env-var contract as the real task definition, so there's no "local-only" code path.
- **Containerization/local orchestration:** Docker Compose is sufficient at this stage; Kubernetes/Kind would only be justified if the target production runtime were also Kubernetes (it's ECS here, so compose keeps local dev proportionate to the actual production model).
- **Observability/monitoring:** CloudWatch Logs (already wired via `logs.tf`) + Container Insights for ECS-level metrics, plus a `terraform plan` diff itself acting as a change-observability signal in PRs.
- **Compliance/governance:** mandatory tagging enforced by policy-as-code (`checkov`/OPA) in CI, quarterly tag-based access review job, all changes traceable to a PR + approver.
- **CI/CD improvements:** OIDC (no static keys), plan-on-PR with posted diff, apply-on-merge, drift-detection scheduled `terraform plan` against `main` to catch console hotfixes.
- **Docs discoverability/adoption:** colocate docs with code (module README), enforce via PR template + CI error messages that link to the fix, convert repeated support questions into permanent guardrails instead of repeated answers.
- **What to implement first:** self-service ECS Fargate provisioning (Phase 1) — it's the highest-toil bottleneck today and every other phase (config, access, even local dev's contract) builds on the conventions this module establishes.
