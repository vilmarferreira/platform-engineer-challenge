MODULE_DIR := modules/ecs-fargate-service

.PHONY: fmt validate lint test check

fmt: ## Format all Terraform code
	terraform fmt -recursive

validate: ## Validate the module (no AWS credentials needed)
	cd $(MODULE_DIR) && terraform init -backend=false -input=false >/dev/null && terraform validate

lint: ## Run tflint against the module
	cd $(MODULE_DIR) && tflint --config=../../.tflint.hcl --init && tflint --config=../../.tflint.hcl

test: ## Run the native terraform test suite (mocked provider, no AWS credentials needed)
	cd $(MODULE_DIR) && terraform test

check: fmt validate lint test ## Run everything CI runs, locally, before opening a PR
