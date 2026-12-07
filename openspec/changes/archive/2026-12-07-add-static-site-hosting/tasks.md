# Tarefas

## 1. Módulo Terraform
- [x] 1.1 Escrever `terraform test` (mock_provider) para bucket privado, OAC, política do bucket, HTTPS/headers e trust policy OIDC
- [x] 1.2 Implementar `modules/static-site` até os testes passarem
- [x] 1.3 Criar `examples/basic` com a flag `use_localstack`

## 2. Site e deploy
- [x] 2.1 Criar o site de exemplo em `site/`
- [x] 2.2 Escrever testes unitários (pytest + moto) do `scripts/deploy.py`
- [x] 2.3 Implementar `scripts/deploy.py` (sync + content-type + invalidação)
- [x] 2.4 Escrever teste de integração na LocalStack (apply do exemplo + deploy + conferência)

## 3. CI/CD e documentação
- [x] 3.1 Workflow `ci.yml` (fmt, validate, tflint, terraform test, pytest, openspec, integração)
- [x] 3.2 Workflow `deploy.yml` manual com verificação de `AWS_ROLE_ARN`
- [x] 3.3 README com diagrama mermaid e passo a passo para conta real
