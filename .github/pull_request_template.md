## O que muda

<!-- Resumo curto da mudança e do motivo. -->

## Como foi testado

- [ ] `terraform fmt -check -recursive`, `terraform test` no módulo e no exemplo
- [ ] `uv run pytest` e `uv run ruff check .`
- [ ] Checkov sem achados novos (ou supressão com justificativa no recurso)
- [ ] Integração na LocalStack, se mexeu em S3/IAM (`uv run pytest -m integration`)

## Checklist

- [ ] Change OpenSpec criada/atualizada quando muda comportamento
- [ ] ADR novo quando há decisão de arquitetura
- [ ] CHANGELOG atualizado na seção "Não lançado"
- [ ] Nenhum segredo, `*.tfstate` ou `*.tfvars` no commit
