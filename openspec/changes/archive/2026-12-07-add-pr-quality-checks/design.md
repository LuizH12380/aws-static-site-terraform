# Design: pr-quality-checks

## Fluxo

```
pull_request --> pr-checks.yml
  fmt -check --+
  validate  ---+   (cada passo com continue-on-error e id próprio)
  tflint    ---+--> outcomes --+
  test      ---+               +--> scripts/pr_report.py --> pr-comment.md
  checkov ---> results_json ---+                               |
                                       job summary <-----------+
                                       comentário no PR (cria ou edita) <--+
  passo final: falha se algum outcome != success
```

## Decisões

1. **Sem credencial AWS.** Os testes usam `mock_provider`; não há `plan` no PR.
   O job de integração do `ci.yml` já faz `apply` real na LocalStack em todo PR,
   e um `plan` na LocalStack mostraria um plano parcial (sem CloudFront), o que
   confundiria o revisor. Detalhes no ADR 0003.
2. **Checkov 3.4.14 via `uv tool run`** (PyPI, versão fixada), sem action de
   terceiros. Flags `--skip-download` e `BC_SKIP_MAPPING=TRUE` evitam chamadas à
   plataforma comercial: a varredura leva segundos e não depende de rede além do
   download do pacote. Frameworks: `terraform` e `github_actions`.
3. **Cada check vira um passo com `id` e `continue-on-error: true`**; os
   `steps.<id>.outcome` são passados ao script como `--check "nome=outcome"`.
   Assim todos os checks rodam mesmo que um falhe, e o comentário mostra tudo.
4. **Script de relatório em Python puro** (`scripts/pr_report.py`, só stdlib),
   testado com pytest. Ele lê o JSON do Checkov (lista ou objeto único), conta
   aprovados/falhos/suprimidos, lista os achados falhos e as supressões com a
   justificativa (supressão sem justificativa aparece destacada).
5. **Comentário único e idempotente:** o corpo começa com
   `<!-- pr-checks:aws-static-site-terraform -->`. O workflow procura, via
   `gh api`, um comentário do `github-actions[bot]` com esse marcador e faz
   `PATCH`; se não achar, cria. Permissão mínima: `pull-requests: write`.
6. **Forks:** o passo de comentário só roda quando o PR vem do próprio
   repositório; o resumo continua no *job summary*.
7. **Gate:** o último passo falha o job se qualquer outcome for diferente de
   `success`. O comentário é publicado antes (`if: always()`).
8. **Correção de achado:** `aws_s3_bucket_lifecycle_configuration` expira
   versões não atuais após `noncurrent_version_expiration_days` (padrão 30) e
   aborta multipart incompleto após 7 dias. Com versionamento ligado, cada
   deploy criaria versões antigas para sempre; isso corrige custo, não só o
   alerta.

## Riscos

- O Checkov ganha regras novas a cada versão: fixar a versão evita PR quebrado
  do nada; o Dependabot não atualiza essa variável, então a atualização é manual.
- Supressões podem esconder problema real: cada uma exige motivo no código e
  está listada no ADR 0004 e no comentário do PR.
