# 1. Analysis Document

## How to read this

For each problem: **root cause** (not just symptom), **concrete impact** (toil, lead time, risk), and where relevant, **what's missing that the challenge doesn't call out explicitly**. Additional problems are listed at the end.

---

## Problem 1 — Manual Infrastructure Provisioning

**Root cause:** infrastructure creation is modeled as a *service request* (ticket → human → console/CLI) instead of a *code change* (PR → CI → apply). There is no shared, versioned definition of "what a standard service looks like," so every request is bespoke.

**Impact:**
- Lead time for a new environment/service is measured in days, gated by whoever on the infra team picks up the ticket.
- Because provisioning is manual, it's non-reproducible: the same "type" of service ends up with different instance sizes, log retention, tagging, or IAM shape depending on who built it and when.
- Infra team becomes a bottleneck and a single point of failure (bus factor, on-call fatigue).
- No audit trail beyond the ticket text — "why does this security group allow 0.0.0.0/0" has no answer six months later.

**What's missing:** a *paved road* — a reusable, versioned module plus a workflow that lets a developer self-serve within guardrails, without needing infra-team hands-on-keyboard for the common case.

---

## Problem 2 — Configuration Drift and Mapping Issues

**Root cause:** there is no single source of truth connecting "infrastructure that exists" to "config the application reads." Values are copy-pasted from a console into `application.properties` (or `.env`) by hand, once, and never touched again — even when the underlying resource is recreated or moved.

**Impact:**
- Config and infra silently diverge: an app still points at a decommissioned Redis endpoint, or a staging DB credential leaks into what was copy-pasted into production config.
- No automated verification that "the config the app has" matches "the infra that actually exists" — drift is discovered in production, not in CI.
- Every environment promotion (dev → staging → prod) is a manual, error-prone find-and-replace exercise.

**What's missing:** the application should never *hold* infra-derived values as static config. It should *resolve* them at deploy/start time from a system that infra provisioning itself writes to (Parameter Store / Secrets Manager), so there is exactly one writer and config can't go stale without the underlying resource also changing.

---

## Problem 3 — Cross-Team Resource Access

**Root cause:** IAM is granted per-request, ad hoc, usually broader than needed ("just add Team B to the bucket policy") because there's no standard pattern for *how* a team is supposed to expose a resource to another team.

**Impact:**
- Access grants are inconsistent and rarely revoked — nobody schedules a review, so permissions only grow ("permission creep").
- Ownership is unclear: when an incident happens, it's not obvious who owns a shared resource or who else has access to it.
- Compliance/audit questions ("list everyone who can read this data") require manually grepping IAM policies across accounts.

**What's missing:** a declarative, tag-based access model (who owns what, who is allowed to consume what) that's reviewable in a PR diff instead of an IAM console click-through, and that's revocable by deleting a line of code.

---

## Problem 4 — Poor Local Development Experience

**Root cause:** the application's only supported "backing services" are the real AWS resources — there's no abstraction layer that lets a local Redis or a local S3-compatible store stand in for them.

**Impact:**
- Every developer needs live AWS credentials and network access just to run the app — this is itself a security and onboarding problem (Problem 3 leaks into Problem 4).
- Shared dev resources get contended/polluted by multiple developers hitting the same Redis/DB, causing flaky, hard-to-reproduce bugs.
- Infra changes (new required env var, new IAM permission, new bucket) can't be validated before they hit a real environment, so risk shifts right into staging/prod.
- No fast inner loop → developers batch changes to avoid the pain of testing, which increases PR size and review risk.

**What's missing:** a local orchestration layer (containers + local-only implementations of AWS services) that's environment-parity by construction, not by developer discipline.

---

## Problem 5 — Documentation Adoption and Platform Support Scalability

**Root cause:** documentation is a passive artifact (a wiki page) disconnected from the workflow it describes. Nothing enforces or nudges correct usage at the moment the developer is actually doing the task.

**Impact:**
- Platform engineers become a human search index, repeatedly answering the same already-documented question — this doesn't scale with headcount growth on either side.
- Developers route around documentation because using the platform correctly is *harder* than asking a person, which is a UX failure of the tooling, not a discipline failure of the developers.
- Support load makes it hard for the platform team to invest in the automation that would reduce support load — a self-reinforcing loop.

**What's missing:** documentation embedded in the golden path itself (module READMEs, PR templates, CI error messages that link straight to the fix) so the "documented way" and the "path of least resistance" are the same path.

---

## Additional problems not named explicitly in the prompt

1. **No tagging / cost-allocation standard.** Without mandatory tags (owner, team, environment, cost-center), there's no way to attribute AWS spend, enforce access boundaries by team, or safely automate cleanup of unused resources.
2. **No drift detection.** Even once Terraform/IaC exists, manual console changes ("hotfix in prod") silently diverge from code unless something (e.g., `terraform plan` in CI on a schedule, or a drift-detection tool) catches it.
3. **No service ownership registry.** "Who owns this ECS service" is tribal knowledge. Without a catalog (even a simple `service.yaml` per repo), on-call routing and cross-team access decisions have no source of truth.
4. **Blast radius of broad IAM roles.** Ad hoc access grants (Problem 3) tend toward one shared role per environment rather than per-service least privilege, so a single compromised task can reach far more than it should.
5. **No environment-parity contract.** Nothing guarantees dev/staging/prod are structurally the same (same module, different variables) versus accidentally-different infrastructure that "usually behaves the same."
