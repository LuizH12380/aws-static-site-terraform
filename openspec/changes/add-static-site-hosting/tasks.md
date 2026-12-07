# Tarefas

## 1. Módulo Terraform
- [ ] 1.1 Escrever `terraform test` (mock_provider) para bucket privado, OAC, política do bucket, HTTPS/headers e trust policy OIDC
- [ ] 1.2 Implementar `modules/static-site` até os testes passarem
- [ ] 1.3 Criar `examples/basic` com a flag `use_localstack`

## 2. Site e deploy
- [ ] 2.1 Criar o site de exemplo em `site/`
- [ ] 2.2 Escrever testes unitários (pytest + moto) do `scripts/deploy.py`
- [ ] 2.3 Implementar `scripts/deploy.py` (sync + content-type + invalidação)
- [ ] 2.4 Escrever teste de integração na LocalStack (apply do exemplo + deploy + conferência)

## 3. CI/CD e documentação
- [ ] 3.1 Workflow `ci.yml` (fmt, validate, tflint, terraform test, pytest, openspec, integração)
- [ ] 3.2 Workflow `deploy.yml` manual com verificação de `AWS_ROLE_ARN`
- [ ] 3.3 README com diagrama mermaid e passo a passo para conta real
