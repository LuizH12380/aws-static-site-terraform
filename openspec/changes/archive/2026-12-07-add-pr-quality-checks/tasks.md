# Tarefas

## 1. Relatório do PR
- [x] 1.1 Escrever testes (pytest) de `scripts/pr_report.py`: parse dos checks, leitura do JSON do Checkov, renderização com marcador, falhas e supressões
- [x] 1.2 Implementar `scripts/pr_report.py` até os testes passarem

## 2. Achados do scanner
- [x] 2.1 Rodar o Checkov fixado e classificar os achados
- [x] 2.2 Escrever `terraform test` para a regra de ciclo de vida do bucket
- [x] 2.3 Implementar `aws_s3_bucket_lifecycle_configuration` no módulo
- [x] 2.4 Suprimir os demais achados no recurso, com justificativa

## 3. Workflow e documentação
- [x] 3.1 Criar `.checkov.yaml` e `.github/workflows/pr-checks.yml` (fmt, validate, tflint, test, Checkov, comentário, gate)
- [x] 3.2 ADR 0003 (checks de PR sem credencial) e ADR 0004 (achados aceitos) + índice
- [x] 3.3 Abrir PR de demonstração, conferir o comentário e fazer merge (squash)
