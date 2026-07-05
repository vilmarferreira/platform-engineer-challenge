# Senior Platform Engineer Challenge

This repository is my response to the challenge: an analysis of the platform's current
problems, a proposed solution architecture, a phased implementation plan, and one slice
implemented as I would actually ship it — a self-service ECS Fargate provisioning module.

## Why this slice

Of the five problems in the challenge, **manual infrastructure provisioning** is the one
everything else is downstream of: config sync only matters once there's a reproducible way
to provision the resources that config describes; cross-team access only has something to
share once resources exist with consistent ownership tags; even local dev benefits from the
same input/output contract a provisioning module establishes. It's also the highest-toil,
highest-lead-time problem as stated in the prompt. See
[docs/03-implementation-plan.md](docs/03-implementation-plan.md#answers-to-the-challenges-questions-to-consider)
for the full reasoning.

## Deliverables map

| # | Deliverable | Where |
|---|---|---|
| 1 | Analysis Document | [docs/01-analysis.md](docs/01-analysis.md) |
| 2 | Solution Architecture | [docs/02-architecture.md](docs/02-architecture.md) |
| 3 | Implementation Plan | [docs/03-implementation-plan.md](docs/03-implementation-plan.md) |
| 4 | Code (production-grade slice) | [modules/ecs-fargate-service/](modules/ecs-fargate-service/) + [examples/checkout-service/](examples/checkout-service/) + [.github/workflows/terraform-service.yml](.github/workflows/terraform-service.yml) |
| 5 | Documentation (how teams use it) | [docs/04-usage-guide.md](docs/04-usage-guide.md) + each module/example's own `README.md` |

## Repository layout

```
docs/                          Analysis, architecture, implementation plan, usage guide
modules/ecs-fargate-service/   The reusable Terraform module (the code deliverable)
examples/checkout-service/     What an application team actually copies into their own repo
.github/workflows/             Plan-on-PR / apply-on-merge CI, OIDC-based (no static AWS keys)
.tflint.hcl                    Policy-as-code lint rules (mandatory tags, naming, docs)
Makefile                       `make check` — everything CI runs, runnable locally first
```

## Quickstart (verifying the code deliverable)

No AWS account or credentials are needed to verify correctness — the test suite uses
Terraform's native mocked provider:

```bash
make check
# equivalent to:
#   terraform fmt -check -recursive
#   terraform validate   (modules/ecs-fargate-service)
#   tflint --recursive   (modules/ecs-fargate-service)
#   terraform test       (modules/ecs-fargate-service)
```

## Try it against a real AWS account

The `make check` flow above needs no AWS access. This section is for actually applying the
module into a live account. In the designed workflow a developer never does this by hand —
CI does it via OIDC on merge (see [.github/workflows/terraform-service.yml](.github/workflows/terraform-service.yml)) —
but running it manually is the fastest way to see the module end-to-end.

### Prerequisites

1. **AWS credentials** for the target account (`aws sts get-caller-identity` should succeed),
   with permission to manage ECS, IAM, ELBv2, CloudWatch Logs, SSM, and Application Auto Scaling.

2. **The platform network stack must already exist for the environment**, because the module
   looks these up from SSM Parameter Store instead of creating them (see
   [modules/ecs-fargate-service/main.tf](modules/ecs-fargate-service/main.tf)). For a throwaway
   test in environment `dev`, create them once — pointing at an existing VPC/ALB/cluster:

   ```bash
   ENV=dev
   aws ssm put-parameter --name "/$ENV/network/vpc_id"                 --type String --value "vpc-0123456789abcdef0"
   aws ssm put-parameter --name "/$ENV/network/private_subnet_ids"     --type String --value "subnet-aaa,subnet-bbb"
   aws ssm put-parameter --name "/$ENV/network/alb_security_group_id"  --type String --value "sg-0123456789abcdef0"
   aws ssm put-parameter --name "/$ENV/network/alb_https_listener_arn" --type String --value "arn:aws:elasticloadbalancing:us-east-1:ACCOUNT:listener/app/shared-alb/xxxx/yyyy"
   aws ssm put-parameter --name "/$ENV/network/ecs_cluster_arn"        --type String --value "arn:aws:ecs:us-east-1:ACCOUNT:cluster/shared-dev"
   ```

   (In production these five parameters are written by the platform-owned network stack, not by hand.)

3. **A container image in ECR** with an explicit tag (the module rejects `:latest`), and a
   **Secrets Manager secret** for the DB password referenced by the example. Both already exist
   in a real setup; for a test you can point at any existing secret ARN.

4. **An S3 backend** for state. The example's `backend "s3"` block is intentionally empty and
   filled at init time, so the same code serves every environment with isolated state.

### Apply

```bash
cd examples/checkout-service
cp terraform.tfvars.example terraform.tfvars   # then edit the placeholder values

terraform init \
  -backend-config="bucket=my-tf-state-bucket" \
  -backend-config="key=dev/checkout-service/terraform.tfstate" \
  -backend-config="region=us-east-1" \
  -backend-config="dynamodb_table=my-tf-locks"

terraform plan    # review exactly what will be created
terraform apply
```

On success, `terraform output service_url` prints the host the service is reachable at, and
`terraform output ssm_parameter_prefix` shows where the module published this service's own
resolved config in SSM.

### Tear down

```bash
terraform destroy
# then remove the throwaway network params if you created them:
for p in vpc_id private_subnet_ids alb_security_group_id alb_https_listener_arn ecs_cluster_arn; do
  aws ssm delete-parameter --name "/dev/network/$p"
done
```

> No S3 backend handy? Delete the `backend "s3"` block in
> [examples/checkout-service/main.tf](examples/checkout-service/main.tf) to use local state for a
> quick throwaway test — never do this for a real environment.

## Reading order

If you want the short version: [docs/01-analysis.md](docs/01-analysis.md) →
[docs/02-architecture.md](docs/02-architecture.md) → skim
[modules/ecs-fargate-service/README.md](modules/ecs-fargate-service/README.md) → done.
